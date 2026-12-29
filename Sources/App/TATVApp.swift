import SwiftUI

@main
struct TATVApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app = AppModel()
    @State private var player = PlayerSession()
    @State private var room = WatchRoom()
    @State private var lock = AppLock()
    @AppStorage("language") private var language = AppLanguage.current.rawValue

    init() { Typeface.install() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .id(language)
                .environment(app)
                .environment(player)
                .environment(room)
                .environment(lock)
                .task { room.attach(app: app, player: player) }
                .font(.ta(.body))
                .environment(\.locale, AppLanguage.current.locale)
                .environment(\.layoutDirection, AppLanguage.current == .arabic ? .rightToLeft : .leftToRight)
                .preferredColorScheme(.dark)
                .tint(TA.accent)
                #if DEBUG
                .task { await TestHooks.run(app: app, player: player, room: room) }
                #endif
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @Environment(AppLock.self) private var lock
    @Environment(WatchRoom.self) private var room
    @Environment(\.scenePhase) private var phase
    private var reminders: Reminders { .shared }
    private var router: Router { .shared }

    var body: some View {
        // The content stays in place while locked, so Picture in Picture keeps running. A separate window covers open sheets.
        content
            .accessibilityHidden(lock.locked)
            .overlay { if lock.locked { LockScreen() } }
            .animation(.smooth(duration: 0.25), value: lock.locked)
            .onChange(of: phase, initial: true) {
                if phase == .background { lock.lock(); WidgetSync.shared.update(app, locked: lock.enabled) }
                if phase == .active { LockWindow.show(lock); AppDelegate.setShortcuts(); ProgramFollow.shared.refresh(); Task { await lock.unlock(); await reminders.reload(); openReminder() } }
            }
            .onChange(of: lock.locked, initial: true) { LockWindow.show(lock) }
            .onChange(of: reminders.opened) { openReminder() }
            .onOpenURL { if let link = AppLink($0) { router.pending = link } }
            .onChange(of: router.pending) { openReminder() }
            .onChange(of: app.live.state) {
                openReminder()
                if app.live.state == .ready { WidgetSync.shared.update(app, locked: lock.enabled) }
            }
            .onAppear { app.beforeSwitch = { player.close() } }
            .onChange(of: app.choosing) { openReminder() }
            .onChange(of: app.profile.name, initial: true) { old, new in
                if !room.active, room.name.isEmpty || room.name == old { room.name = new }
            }
    }

    private func openReminder() {
        guard !lock.locked, !app.choosing, app.current != nil else { return }
        router.follow(app, player)
        guard !player.followsHost, let item = reminders.opened else { return }
        reminders.opened = nil
        player.play(item, app: app)
    }

    private var content: some View {
        ZStack {
            #if DEBUG
            if let page = TestHooks.page(app) { page } else { main }
            #else
            main
            #endif
            PlayerOverlay()
        }
        .animation(.smooth(duration: 0.35), value: app.current?.id)
        .animation(.smooth(duration: 0.35), value: app.choosing)
    }
    @ViewBuilder private var main: some View {
        if let account = app.current {
            if app.choosing { ProfilesView() } else { MainTabs().id("\(account.id)|\(app.profile.id)") }
        } else { LoginView() }
    }
}

enum AppTab: String { case home, live, movies, shows, search }

struct MainTabs: View {
    @State private var tab = AppTab(rawValue: UserDefaults.standard.string(forKey: "startTab") ?? "") ?? .home
    private var router: Router { .shared }

    var body: some View {
        tabs.onChange(of: router.tab, initial: true) { if let wanted = router.tab { tab = wanted; router.tab = nil } }
    }
    @ViewBuilder private var tabs: some View {
        if #available(iOS 18.0, *) {
            // On iOS 26 the system draws the search tab as its own glass button.
            TabView(selection: $tab) {
                Tab(L("الرئيسية", "Home"), systemImage: "house.fill", value: AppTab.home) { HomeView(tab: $tab) }
                Tab(L("مباشر", "Live"), systemImage: "tv.fill", value: AppTab.live) { LiveView() }
                Tab(L("أفلام", "Movies"), systemImage: "film.fill", value: AppTab.movies) { MoviesView() }
                Tab(L("مسلسلات", "Series"), systemImage: "play.rectangle.on.rectangle.fill", value: AppTab.shows) { ShowsView() }
                Tab(L("بحث", "Search"), systemImage: "magnifyingglass", value: AppTab.search, role: .search) { SearchView() }
            }
            .minimizingTabBar()
        } else { older }
    }
    private var older: some View {
        TabView(selection: $tab) {
            HomeView(tab: $tab).tabItem { Label(L("الرئيسية", "Home"), systemImage: "house.fill") }.tag(AppTab.home)
            LiveView().tabItem { Label(L("مباشر", "Live"), systemImage: "tv.fill") }.tag(AppTab.live)
            MoviesView().tabItem { Label(L("أفلام", "Movies"), systemImage: "film.fill") }.tag(AppTab.movies)
            ShowsView().tabItem { Label(L("مسلسلات", "Series"), systemImage: "play.rectangle.on.rectangle.fill") }.tag(AppTab.shows)
            SearchView().tabItem { Label(L("بحث", "Search"), systemImage: "magnifyingglass") }.tag(AppTab.search)
        }
        .minimizingTabBar()
    }
}

#if DEBUG
/// Lets the automated run sign in to the mock panel and open a screen. Not part of release builds.
@MainActor
enum TestHooks {
    static func page(_ app: AppModel) -> AnyView? {
        switch UserDefaults.standard.string(forKey: "testOpen") {
        // These start by themselves, so they wait for the lists.
        case "night", "multi": app.current == nil || app.movies.state != .ready || app.live.state != .ready ? AnyView(Color.clear.screenBackground())
            : UserDefaults.standard.string(forKey: "testOpen") == "multi" ? AnyView(NavigationStack { MultiView(demo: true) }) : AnyView(NavigationStack { NightView(demo: true).mediaDestinations() })
        case "recap": AnyView(NavigationStack { RecapView() })
        case "guess": app.movies.state != .ready ? AnyView(Color.clear.screenBackground()) : AnyView(NavigationStack { GuessView(demo: true) })
        case "moments": AnyView(NavigationStack { MomentsView() })
        case "icons": AnyView(NavigationStack { IconPicker() })
        case "mine": AnyView(NavigationStack { MyChannelsView() })
        case "widgets": AnyView(NavigationStack { WidgetsPage() })
        case "bein": AnyView(NavigationStack { NetworkView(network: .bein) })
        case "themes": AnyView(NavigationStack { ThemePicker() })
        case "movie": app.movies.snapshot.items.first.map { m in AnyView(NavigationStack { MovieDetail(movie: m) }) }
        case "settings": AnyView(Color.clear.screenBackground().sheet(isPresented: .constant(true)) { SettingsView() })
        case "editor": AnyView(Color.clear.screenBackground().sheet(isPresented: .constant(true)) { ProfileEditor(profile: app.profile, isNew: false) })
        case "downloads": AnyView(NavigationStack { DownloadsView() })
        case "guide": app.live.snapshot.items.first.map { c in AnyView(NavigationStack { GuideView(channel: c) }) }
        default: nil
        }
    }
    /// Favourites, hidden sections and photos must stay with their own profile.
    private static func profiles(_ app: AppModel) async {
        let one = app.profile
        guard app.profiles.count == 1, let movie = app.movies.snapshot.items.first, let section = app.movies.snapshot.categories.last?.id else { NSLog("TEST profiles setup failed"); return }
        app.toggleFavorite(.movie, movie.id)
        app.setHidden(.movie, section, true)
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512)).image { c in
            for i in 0..<512 { UIColor(hue: 0.02 + CGFloat(i) / 3600, saturation: 0.7, brightness: 0.95 - CGFloat(i) / 900, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: i, width: 512, height: 1)) }
            UIColor.white.withAlphaComponent(0.9).setFill()
            c.cgContext.fillEllipse(in: CGRect(x: 176, y: 110, width: 160, height: 160))
            c.cgContext.fillEllipse(in: CGRect(x: 96, y: 300, width: 320, height: 320))
        }
        let two = Profile(name: "سارة", avatar: 2, photo: ProfileStore.savePhoto(picture), theme: "rose")
        app.store(two)
        app.store(Profile(name: "الأطفال", avatar: 5, theme: "emerald"))
        app.store(Profile(name: "خالد", avatar: 6, locked: true))
        await app.select(two)
        let apart = !app.isFavorite(.movie, movie.id) && app.isHidden(.movie, section) && !app.movies.snapshot.categories.contains { $0.id == section } && ThemeStore.shared.current.id == "rose"
        app.setHidden(.movie, section, false)
        await app.select(one)
        let back = app.isFavorite(.movie, movie.id) && app.isHidden(.movie, section)
        let saved = ProfileStore.load().count == 4 && two.photo.flatMap(ProfileStore.photo) != nil
        NSLog("TEST profiles apart=%d back=%d saved=%d", apart ? 1 : 0, back ? 1 : 0, saved ? 1 : 0)
        app.choosing = true
    }
    /// Links must open the right thing, the widgets' board must be saved and read back, and a programme must reach the Dynamic Island.
    private static func outside(_ app: AppModel, _ player: PlayerSession) async {
        for _ in 0..<40 where app.shows.state != .ready { try? await Task.sleep(for: .milliseconds(250)) }
        for (i, movie) in app.movies.snapshot.items.prefix(6).enumerated() { app.record(movie.playItem(), position: Double(20 + i * 12), duration: 100) }
        for channel in app.live.snapshot.items.prefix(5) where !app.isFavorite(.channel, channel.id) { app.toggleFavorite(.channel, channel.id) }
        app.addWatch(900, PlayItem(kind: .movie, streamID: 1, title: "A"))
        WidgetSync.shared.update(app, locked: false)
        for _ in 0..<40 where BoardStore.load()?.watching.contains(where: { $0.image != nil }) != true { try? await Task.sleep(for: .milliseconds(500)) }
        let board = BoardStore.load()
        NSLog("TEST board store: %@", BoardStore.report)
        WidgetSync.shared.update(app, locked: true)
        try? await Task.sleep(for: .seconds(1))
        let hidden = BoardStore.load().map { $0.watching.isEmpty && $0.channels.isEmpty } ?? false
        WidgetSync.shared.update(app, locked: false)
        NSLog("TEST board watching=%d channels=%d pictures=%d hidden=%d", board?.watching.count ?? 0, board?.channels.count ?? 0, board?.watching.filter { $0.image != nil }.count ?? 0, hidden ? 1 : 0)
        let channel = app.live.snapshot.items[1]
        Router.shared.pending = AppLink(AppLink.play(channel.playItem.id).url)
        try? await Task.sleep(for: .seconds(1))
        let played = player.item?.streamID == channel.id
        player.close()
        Router.shared.pending = AppLink(AppLink.page(.bein).url)
        try? await Task.sleep(for: .seconds(1))
        NSLog("TEST links play=%d page=%d", played ? 1 : 0, Router.shared.page == .bein ? 1 : 0)
        if let entry = EPGEntry(json: ["id": "1", "title": "ديربي العاصمة", "start_timestamp": Date.now.timeIntervalSince1970 - 1500, "stop_timestamp": Date.now.timeIntervalSince1970 + 4200]) {
            await ProgramFollow.shared.toggle(entry, channel)
        }
    }
    /// A personal channel must move on by itself, and watch time must be counted.
    private static func fun(_ app: AppModel, _ player: PlayerSession) async {
        for _ in 0..<40 where app.shows.state != .ready { try? await Task.sleep(for: .milliseconds(250)) }
        app.storeMine(MyChannel(name: "كوميديا الليل", symbol: 7, shows: app.shows.snapshot.items.prefix(3).map(\.id), movies: app.movies.snapshot.items.prefix(4).map(\.id)))
        app.storeMine(MyChannel(name: "أطفال الجمعة", symbol: 5, shows: app.shows.snapshot.items.suffix(2).map(\.id), shuffled: false))
        let queue = await app.lineup(app.user.mine[0])
        guard let first = queue.first else { NSLog("TEST fun empty lineup"); return }
        player.play(first, queue: queue, app: app, continuous: true)
        for _ in 0..<75 where player.index == 0 { try? await Task.sleep(for: .seconds(1)) }
        for _ in 0..<15 where !player.isPlaying { try? await Task.sleep(for: .seconds(1)) }
        NSLog("TEST fun queue=%d moved=%d counted=%d finished=%d", queue.count, player.index == 1 && player.isPlaying ? 1 : 0, app.user.stats.total > 8 ? 1 : 0, app.user.stats.finished.count)
        player.close()
        // Something to look at in the recap screenshot.
        for (title, minutes) in [("ليل الكريستال", 58), ("TA Sports 1 HD", 55), ("حارة القمر", 47), ("Glass Garden", 33)] {
            for _ in 0..<4 { app.addWatch(Double(minutes) * 60, PlayItem(kind: .movie, streamID: 1, title: title)) }
        }
    }
    /// Flipping between channels, saved moments, and falling asleep.
    private static func extras(_ app: AppModel, _ player: PlayerSession) async {
        func wait(_ seconds: Int, _ done: () -> Bool) async { for _ in 0..<(seconds * 4) where !done() { try? await Task.sleep(for: .milliseconds(250)) } }
        let list = app.live.snapshot.items.map(\.playItem)
        player.play(list[0], queue: list, app: app); await wait(12) { player.isPlaying }
        player.play(list[1], queue: list, app: app); await wait(12) { player.isPlaying }
        player.flip(); await wait(12) { player.isPlaying }
        let flipped = player.item?.id == list[0].id && player.lastChannel?.id == list[1].id && player.isPlaying
        for ext in ["mkv", "mp4"] {
            guard let movie = app.movies.snapshot.items.first(where: { $0.ext == ext }) else { continue }
            player.play(movie.playItem(), app: app, fromStart: true); await wait(20) { player.position > 6 }
            player.saveMoment()
        }
        let kept = app.user.moments.count == 2 && app.user.moments.allSatisfy { $0.at > 2 && $0.at < 12 }
        player.setSleep(seconds: 6, fade: 4)
        await wait(12) { player.item == nil }
        NSLog("TEST extras flip=%d moments=%d slept=%d icons=%d", flipped ? 1 : 0, kept ? 1 : 0, player.item == nil ? 1 : 0, UIApplication.shared.supportsAlternateIcons ? 1 : 0)
        if let moment = app.user.moments.first { player.play(moment.item, app: app, startAt: moment.at) }
    }
    static func run(app: AppModel, player: PlayerSession, room: WatchRoom) async {
        let d = UserDefaults.standard
        guard let server = d.string(forKey: "testServer") else { return }
        do { try await app.signIn(name: "Demo", address: server, username: "demo", password: "p@ss/1") } catch { print("TEST login failed", error); return }
        for _ in 0..<40 where app.movies.state != .ready || app.live.state != .ready { try? await Task.sleep(for: .milliseconds(250)) }
        NSLog("TEST live=%@ movies=%@ shows=%@", "\(app.live.state)", "\(app.movies.state)", "\(app.shows.state)")
        if d.bool(forKey: "testOutside") { await outside(app, player); return }
        if d.bool(forKey: "testExtras") { await extras(app, player); return }
        if d.bool(forKey: "testFun") { await fun(app, player); return }
        if d.bool(forKey: "testProfiles") { await profiles(app); return }
        room.attach(app: app, player: player)
        if let code = d.string(forKey: "testRoom") {
            room.name = "TA"
            if d.string(forKey: "testRole") == "host" { room.create(code: code) } else { room.join(code) }
            room.chatOpen = true
            Task {
                for _ in 0..<45 {
                    try? await Task.sleep(for: .seconds(1))
                    NSLog("TEST room connected=%d members=%d chat=%@ item=%@ playing=%d position=%.1f", room.connected ? 1 : 0, room.members.count,
                          room.lines.last { !$0.notice }?.text ?? "none", player.item?.title ?? "none", player.isPlaying ? 1 : 0, player.position)
                    if room.connected, room.members.count > 1, !room.lines.contains(where: { $0.from == room.me }) { room.say("أهلًا! جاهزين؟ 🍿") }
                }
            }
        }
        if d.string(forKey: "testPlay") == "download", let client = app.client, let m = app.movies.snapshot.items.first(where: { $0.ext == "mkv" }) {
            DownloadStore.shared.start(m.playItem(), client: client)
            for _ in 0..<20 where DownloadStore.shared.localFile(for: m.playItem(), account: client.account.id) == nil { try? await Task.sleep(for: .seconds(1)) }
            let file = DownloadStore.shared.localFile(for: m.playItem(), account: client.account.id)
            NSLog("TEST download saved=%d state=%@", file == nil ? 0 : 1, app.downloads.first?.state.rawValue ?? "none")
            if file != nil { player.play(m.playItem(), app: app) }
            for _ in 0..<8 { try? await Task.sleep(for: .seconds(1)); NSLog("TEST offline phase=%@ position=%.1f", "\(player.phase)", player.position) }
            player.close()
            return
        }
        switch d.string(forKey: "testPlay") {
        case "live": if let c = app.live.snapshot.items.first { player.play(c.playItem, queue: app.live.snapshot.items.map(\.playItem), app: app) }
        case "twin": if let c = app.live.snapshot.items.first(where: { $0.name == "Crystal One FHD" }) { player.play(c.playItem, app: app) }
        case "mp4", "mkv":
            if let m = app.movies.snapshot.items.first(where: { $0.ext == d.string(forKey: "testPlay") }) { player.play(m.playItem(), app: app) }
        case "resume":
            // Coming back to a film must start at the saved place, by the clock and on screen.
            if let m = app.movies.snapshot.items.first(where: { $0.ext == "mkv" }) { player.play(m.playItem(), app: app, startAt: 12) }
        case "jump":
            // A jump while paused must leave a picture on screen.
            if let m = app.movies.snapshot.items.first(where: { $0.ext == "mkv" }) { player.play(m.playItem(), app: app, fromStart: true) }
            for _ in 0..<40 where player.position < 4 || !player.hasPicture { try? await Task.sleep(for: .milliseconds(500)) }
            player.pause()
            try? await Task.sleep(for: .seconds(1))
            player.seek(to: 14)
        default: return
        }
        for _ in 0..<30 {
            try? await Task.sleep(for: .seconds(1))
            NSLog("TEST item=%@ engine=%@ phase=%@ position=%.1f pip=%d", player.item?.title ?? "none", player.engineKind.rawValue, "\(player.phase)", player.position, player.engine?.canPictureInPicture == true ? 1 : 0)
        }
    }
}
#endif
