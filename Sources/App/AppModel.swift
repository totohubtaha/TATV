import Foundation
import Observation

enum LoadState: Equatable { case idle, loading, ready, failed(String) }

@MainActor @Observable
final class Catalog<T: CatalogItem> {
    /// What the interface shows: everything except hidden sections.
    private(set) var snapshot = CatalogSnapshot<T>()
    private(set) var full = CatalogSnapshot<T>() { didSet { snapshot = full.hiding(hidden) } }
    var hidden: Set<String> { didSet { if hidden != oldValue { snapshot = full.hiding(hidden) } } }
    private(set) var state: LoadState = .idle
    @ObservationIgnored private let categoryAction: String
    @ObservationIgnored private let itemAction: String

    init(categories: String, items: String, hidden: Set<String> = []) {
        self.hidden = hidden
        categoryAction = categories
        itemAction = items
    }

    /// Shows the saved copy at once, then refreshes it when it is older than six hours.
    func load(_ client: XtreamClient, force: Bool = false) async {
        guard state != .loading else { return }
        let folder = AppModel.cacheFolder(client.account.id)
        let catFile = folder.appending(path: categoryAction), itemFile = folder.appending(path: itemAction)
        if full.items.isEmpty {
            state = .loading
            let saved = await Task.detached(priority: .userInitiated) { () -> CatalogSnapshot<T>? in
                guard let c = try? Data(contentsOf: catFile), let i = try? Data(contentsOf: itemFile) else { return nil }
                return CatalogSnapshot<T>(categories: c, items: i)
            }.value
            if Task.isCancelled { state = .idle; return }
            if let saved, !saved.items.isEmpty { full = saved; state = .ready }
        }
        let modified = (try? FileManager.default.attributesOfItem(atPath: itemFile.path)[.modificationDate]) as? Date
        if !force, !full.items.isEmpty, let modified, Date().timeIntervalSince(modified) < 6 * 3600 { return }
        if full.items.isEmpty { state = .loading }
        do {
            async let categories = client.data(categoryAction)
            async let items = client.data(itemAction)
            let (c, i) = try await (categories, items)
            let fresh = await Task.detached(priority: .userInitiated) { () -> CatalogSnapshot<T> in
                let built = CatalogSnapshot<T>(categories: c, items: i)
                if !built.items.isEmpty {
                    try? c.write(to: catFile, options: .atomic)
                    try? i.write(to: itemFile, options: .atomic)
                }
                return built
            }.value
            if Task.isCancelled { return }
            // An empty answer must not wipe a list that was already working.
            if !fresh.items.isEmpty || full.items.isEmpty { full = fresh }
            state = .ready
        } catch {
            state = !full.items.isEmpty ? .ready : error is CancellationError ? .idle : .failed(message(for: error))
        }
    }
}

func message(for error: Error) -> String {
    switch error as? XtreamError {
    case .badAddress: L("عنوان السيرفر غير صحيح.", "The server address isn't valid.")
    case .badLogin: L("اسم المستخدم أو كلمة المرور غير صحيحة.", "The username or password is incorrect.")
    case .inactive(let status): L("الاشتراك غير فعّال (\(status)).", "This subscription isn't active (\(status)).")
    case .server(let code): L("السيرفر أعاد خطأ (\(code)). جرّب بعد قليل.", "The server returned an error (\(code)). Try again shortly.")
    case .notAPanel: L("هذا العنوان ليس سيرفر Xtream Codes.", "This address isn't an Xtream Codes server.")
    default: L("تعذّر الاتصال بالسيرفر. تأكد من العنوان والإنترنت.", "Couldn't reach the server. Check the address and your connection.")
    }
}

struct UserData: Codable {
    var channels: [Int] = []
    var movies: [Int] = []
    var shows: [Int] = []
    var history: [HistoryEntry] = []
    var hiddenChannels = Set<String>()
    var hiddenMovies = Set<String>()
    var hiddenShows = Set<String>()
    var stats = WatchStats()
    var mine: [MyChannel] = []
    var intros: [Int: IntroMark] = [:]
    var teams: [Team] = []
    var leagues: [String] = []

    init() {}
    /// Tolerates files written by older versions, so an update never loses favourites.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        channels = try c.decodeIfPresent([Int].self, forKey: .channels) ?? []
        movies = try c.decodeIfPresent([Int].self, forKey: .movies) ?? []
        shows = try c.decodeIfPresent([Int].self, forKey: .shows) ?? []
        history = try c.decodeIfPresent([HistoryEntry].self, forKey: .history) ?? []
        hiddenChannels = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenChannels) ?? []
        hiddenMovies = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenMovies) ?? []
        hiddenShows = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenShows) ?? []
        stats = try c.decodeIfPresent(WatchStats.self, forKey: .stats) ?? WatchStats()
        mine = try c.decodeIfPresent([MyChannel].self, forKey: .mine) ?? []
        intros = try c.decodeIfPresent([Int: IntroMark].self, forKey: .intros) ?? [:]
        teams = try c.decodeIfPresent([Team].self, forKey: .teams) ?? []
        leagues = try c.decodeIfPresent([String].self, forKey: .leagues) ?? []
    }
}

enum FavoriteKind { case channel, movie, show }

@MainActor @Observable
final class AppModel {
    private(set) var accounts: [Account]
    private(set) var current: Account?
    private(set) var info: AccountInfo?
    private(set) var user = UserData()
    private(set) var profiles: [Profile]
    private(set) var profile: Profile
    /// True while "Who's watching?" is on screen.
    var choosing: Bool
    /// Runs before the account or profile changes, so playback progress is saved where it belongs.
    @ObservationIgnored var beforeSwitch: (() -> Void)?
    private(set) var live = Catalog<Channel>(categories: "get_live_categories", items: "get_live_streams")
    private(set) var movies = Catalog<Movie>(categories: "get_vod_categories", items: "get_vod_streams")
    private(set) var shows = Catalog<Show>(categories: "get_series_categories", items: "get_series")
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var guideCache: [Int: (Date, [EPGEntry])] = [:]

    var client: XtreamClient? { current.map(XtreamClient.init) }

    init() {
        let known = AccountStore.load()
        var people = ProfileStore.load()
        if people.isEmpty {
            // First run with profiles: everything saved so far goes to the first one.
            let first = Profile(name: L("أنا", "Me"))
            people = [first]
            for account in known { try? FileManager.default.moveItem(at: ProfileStore.oldUserFile(account.id), to: ProfileStore.userFile(account.id, first.id)) }
            ProfileStore.save(people)
        }
        accounts = known
        profiles = people
        let used = UserDefaults.standard.string(forKey: "profile")
        profile = people.first { $0.id.uuidString == used } ?? people[0]
        choosing = people.count > 1 || people[0].locked
        applyTheme()
        let last = UserDefaults.standard.string(forKey: "account")
        if let account = accounts.first(where: { $0.id.uuidString == last }) ?? accounts.first { activate(account) }
    }

    nonisolated static func cacheFolder(_ id: UUID) -> URL {
        let url = URL.cachesDirectory.appending(path: "catalog/\(id.uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private func loadUser(_ account: UUID, _ profile: UUID) -> UserData {
        (try? Data(contentsOf: ProfileStore.userFile(account, profile))).flatMap { try? JSONDecoder().decode(UserData.self, from: $0) } ?? UserData()
    }

    // MARK: Profiles

    private func applyTheme() { if let theme = Theme.all.first(where: { $0.id == profile.theme }) { ThemeStore.shared.current = theme } }
    func setTheme(_ theme: Theme) {
        ThemeStore.shared.current = theme
        profile.theme = theme.id
        store(profile)
    }
    /// Opens a profile, asking for Face ID first when it is locked.
    func select(_ target: Profile) async {
        guard choosing || target.id != profile.id else { return }
        if target.locked, AppLock.available, !(await AppLock.confirm(L("افتح بروفايل \(target.name)", "Open \(target.name)'s profile"))) { return }
        use(target)
        choosing = false
    }
    func mayEdit(_ target: Profile) async -> Bool {
        guard target.locked, AppLock.available else { return true }
        return await AppLock.confirm(L("تعديل بروفايل \(target.name)", "Edit \(target.name)'s profile"))
    }
    private func use(_ target: Profile) {
        beforeSwitch?()
        profile = target
        UserDefaults.standard.set(target.id.uuidString, forKey: "profile")
        applyTheme()
        guard let current else { return }
        user = loadUser(current.id, target.id)
        applyHidden()
    }
    /// Adds a new profile or saves changes to an existing one.
    func store(_ changed: Profile) {
        if let i = profiles.firstIndex(where: { $0.id == changed.id }) {
            profiles[i] = changed
            if profile.id == changed.id { profile = changed; applyTheme() }
        } else {
            // A new profile must not be a way around sections that were hidden from children.
            for account in accounts {
                var fresh = UserData()
                for other in profiles {
                    let data = loadUser(account.id, other.id)
                    fresh.hiddenChannels.formUnion(data.hiddenChannels)
                    fresh.hiddenMovies.formUnion(data.hiddenMovies)
                    fresh.hiddenShows.formUnion(data.hiddenShows)
                }
                write(fresh, account.id, changed.id)
            }
            profiles.append(changed)
        }
        ProfileStore.save(profiles)
    }
    func delete(_ target: Profile) {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == target.id }
        ProfileStore.save(profiles)
        if profile.id == target.id { use(profiles[0]); choosing = true }
        for account in accounts { try? FileManager.default.removeItem(at: ProfileStore.userFile(account.id, target.id)) }
        ProfileStore.deletePhoto(target.photo)
    }

    // MARK: Accounts

    func signIn(name: String, address: String, username: String, password: String) async throws {
        guard let parsed = XtreamClient.parse(address: address) else { throw XtreamError.badAddress }
        let userName = username.isEmpty ? parsed.username ?? "" : username
        let pass = password.isEmpty ? parsed.password ?? "" : password
        guard !userName.isEmpty, !pass.isEmpty else { throw XtreamError.badLogin }
        let host = URL(string: parsed.base)?.host() ?? parsed.base
        var account = Account(name: name.isEmpty ? host : name, base: parsed.base, username: userName, password: pass)
        let result = try await XtreamClient(account: account).login()
        if let old = accounts.firstIndex(where: { $0.base == account.base && $0.username == account.username }) {
            account.id = accounts[old].id
            accounts[old] = account
        } else {
            accounts.append(account)
        }
        AccountStore.save(accounts)
        activate(account, info: result)
    }

    func activate(_ account: Account, info known: AccountInfo? = nil) {
        beforeSwitch?()
        loading?.cancel()
        current = account
        info = known
        guideCache = [:]
        UserDefaults.standard.set(account.id.uuidString, forKey: "account")
        user = loadUser(account.id, profile.id)
        live = Catalog(categories: "get_live_categories", items: "get_live_streams", hidden: user.hiddenChannels)
        movies = Catalog(categories: "get_vod_categories", items: "get_vod_streams", hidden: user.hiddenMovies)
        shows = Catalog(categories: "get_series_categories", items: "get_series", hidden: user.hiddenShows)
        loading = Task { await refresh(force: false) }
    }

    func refresh(force: Bool = true) async {
        guard !Task.isCancelled, let client else { return }
        // Read these now: a refresh that outlives an account switch must never touch the new account's lists.
        let (live, movies, shows) = (live, movies, shows)
        async let a: Void = live.load(client, force: force)
        async let b: Void = movies.load(client, force: force)
        async let c: Void = shows.load(client, force: force)
        if info == nil || force, let fresh = try? await client.login(), current?.id == client.account.id { info = fresh }
        _ = await (a, b, c)
    }

    func remove(_ account: Account) {
        if current?.id == account.id { beforeSwitch?() }
        accounts.removeAll { $0.id == account.id }
        AccountStore.save(accounts)
        DownloadStore.shared.removeAll(account: account.id)
        try? FileManager.default.removeItem(at: Self.cacheFolder(account.id))
        // After switching away, so nothing writes these files again.
        defer { for p in profiles { try? FileManager.default.removeItem(at: ProfileStore.userFile(account.id, p.id)) } }
        guard current?.id == account.id else { return }
        if let next = accounts.first { activate(next) } else {
            loading?.cancel()
            current = nil
            info = nil
        }
    }

    // MARK: Favourites and history

    private func path(_ kind: FavoriteKind) -> WritableKeyPath<UserData, [Int]> {
        switch kind { case .channel: \.channels; case .movie: \.movies; case .show: \.shows }
    }
    func isFavorite(_ kind: FavoriteKind, _ id: Int) -> Bool { user[keyPath: path(kind)].contains(id) }
    func toggleFavorite(_ kind: FavoriteKind, _ id: Int) {
        let key = path(kind)
        if let i = user[keyPath: key].firstIndex(of: id) { user[keyPath: key].remove(at: i) } else { user[keyPath: key].insert(id, at: 0) }
        saveUser()
    }
    // MARK: Hidden sections

    private func hiddenPath(_ kind: FavoriteKind) -> WritableKeyPath<UserData, Set<String>> {
        switch kind { case .channel: \.hiddenChannels; case .movie: \.hiddenMovies; case .show: \.hiddenShows }
    }
    func isHidden(_ kind: FavoriteKind, _ category: String) -> Bool { user[keyPath: hiddenPath(kind)].contains(category) }
    func setHidden(_ kind: FavoriteKind, _ category: String, _ hide: Bool) {
        if hide { user[keyPath: hiddenPath(kind)].insert(category) } else { user[keyPath: hiddenPath(kind)].remove(category) }
        applyHidden()
        saveUser()
    }
    private func applyHidden() {
        live.hidden = user.hiddenChannels
        movies.hidden = user.hiddenMovies
        shows.hidden = user.hiddenShows
    }
    /// True for something saved earlier whose section is now hidden.
    func isConcealed(_ item: PlayItem) -> Bool {
        switch item.kind {
        case .live, .catchup: live.full.byID[item.streamID].map { user.hiddenChannels.contains($0.categoryID) } ?? false
        case .movie: movies.full.byID[item.streamID].map { user.hiddenMovies.contains($0.categoryID) } ?? false
        case .episode: item.showID.flatMap { shows.full.byID[$0] }.map { user.hiddenShows.contains($0.categoryID) } ?? false
        }
    }
    var downloads: [DownloadEntry] { DownloadStore.shared.entries.filter { $0.account == current?.id && !isConcealed($0.item) } }

    func history(for id: String) -> HistoryEntry? { user.history.first { $0.id == id } }
    func record(_ item: PlayItem, position: Double, duration: Double) {
        user.history.removeAll { $0.id == item.id }
        user.history.insert(HistoryEntry(item: item, position: position, duration: duration, date: .now), at: 0)
        if user.history.count > 300 { user.history.removeLast(user.history.count - 300) }
        saveUser()
    }
    func forget(_ entry: HistoryEntry) { user.history.removeAll { $0.id == entry.id }; saveUser() }
    func clearHistory() { user.history = []; saveUser() }
    private func saveUser() {
        if let current { write(user, current.id, profile.id) }
    }
    private func write(_ data: UserData, _ account: UUID, _ profile: UUID) {
        try? JSONEncoder().encode(data).write(to: ProfileStore.userFile(account, profile), options: .atomic)
    }

    // MARK: Recap, personal channels and opening titles

    func addWatch(_ seconds: Double, _ item: PlayItem) {
        let sport = item.isLive && [Network.bein, .sky].contains { $0.matches(item.title) }
        user.stats.add(seconds, title: item.title, sport: sport)
        saveUser()
    }
    func markFinished(_ item: PlayItem) { if user.stats.finished.insert(item.id).inserted { saveUser() } }
    func storeMine(_ channel: MyChannel) {
        if let i = user.mine.firstIndex(where: { $0.id == channel.id }) { user.mine[i] = channel } else { user.mine.append(channel) }
        saveUser()
    }
    func removeMine(_ channel: MyChannel) { user.mine.removeAll { $0.id == channel.id }; saveUser() }
    func toggleTeam(_ team: Team) {
        if let i = user.teams.firstIndex(where: { $0.id == team.id }) { user.teams.remove(at: i) } else { user.teams.append(team) }
        saveUser()
    }
    func toggleLeague(_ id: String) {
        if let i = user.leagues.firstIndex(of: id) { user.leagues.remove(at: i) } else { user.leagues.append(id) }
        saveUser()
    }
    func setIntro(_ show: Int, _ mark: IntroMark?) { user.intros[show] = mark; saveUser() }

    /// What a personal channel plays next. Hidden sections stay hidden here too.
    func lineup(_ channel: MyChannel) async -> [PlayItem] {
        guard let client else { return [] }
        var lists: [[PlayItem]] = []
        for show in channel.shows.shuffled().prefix(10).compactMap({ shows.snapshot.byID[$0] }) {
            guard let info = try? await client.showInfo(show.id) else { continue }
            let all = info.seasons.filter { $0.id > 0 || info.seasons.count == 1 }.flatMap(\.episodes).map(show.playItem)
            if channel.shuffled { lists.append(Array(all.shuffled().prefix(12))); continue }
            var from = 0
            if let last = user.history.first(where: { $0.item.showID == show.id }), let i = all.firstIndex(where: { $0.id == last.id }) { from = last.isFinished ? i + 1 : i }
            lists.append(Array(all[min(from, all.count)...].prefix(12)))
        }
        let films = channel.movies.compactMap { movies.snapshot.byID[$0]?.playItem() }.shuffled()
        if !films.isEmpty { lists.append(films) }
        return MyChannel.lineup(channel.shuffled ? lists.shuffled() : lists)
    }

    /// Movies and the latest episode of each show that were started but not finished.
    var continueWatching: [HistoryEntry] {
        var seen = Set<Int>()
        return user.history.filter { entry in
            guard entry.item.kind == .movie || entry.item.kind == .episode else { return false }
            if let show = entry.item.showID, !seen.insert(show).inserted { return false }
            return !entry.isFinished && entry.position > 15 && !isConcealed(entry.item)
        }
    }
    var recentChannels: [Channel] {
        user.history.lazy.filter { $0.item.isLive }.compactMap { self.live.snapshot.byID[$0.item.streamID] }.prefix(15).map { $0 }
    }

    func guide(for channel: Int) async -> [EPGEntry] {
        if let (date, entries) = guideCache[channel], Date().timeIntervalSince(date) < 600 { return entries }
        guard let client, let entries = try? await client.shortEPG(channel) else { return [] }
        if current?.id == client.account.id { guideCache[channel] = (.now, entries) }
        return entries
    }
}

extension Channel {
    var playItem: PlayItem { PlayItem(kind: .live, streamID: id, title: name, artwork: logo) }
}
extension Movie {
    func playItem(ext override: String? = nil) -> PlayItem {
        PlayItem(kind: .movie, streamID: id, title: name, artwork: poster, ext: override ?? ext)
    }
}
extension Show {
    func playItem(_ e: Episode) -> PlayItem {
        PlayItem(kind: .episode, streamID: e.id, title: name,
                 subtitle: L("الموسم \(e.season) · الحلقة \(e.number)", "Season \(e.season) · Episode \(e.number)"),
                 artwork: poster, ext: e.ext, showID: id, season: e.season, number: e.number)
    }
}
