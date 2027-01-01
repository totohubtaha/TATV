import SwiftUI

@main
struct TATVApp: App {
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
                .task { room.attach(app: app, player: player); Recorder.shared.attach(app: app, player: player) }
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
    private var recorder: Recorder { .shared }

    var body: some View {
        // The content stays in place while locked, so Picture in Picture keeps running. A separate window covers open sheets.
        content
            .accessibilityHidden(lock.locked)
            .overlay { if lock.locked { LockScreen() } }
            .animation(.smooth(duration: 0.25), value: lock.locked)
            .onChange(of: phase, initial: true) {
                if phase == .background { lock.lock() }
                if phase == .active { LockWindow.show(lock); Task { await lock.unlock(); await reminders.reload(); openReminder() } }
            }
            .onChange(of: lock.locked, initial: true) { LockWindow.show(lock) }
            .onChange(of: reminders.opened) { openReminder() }
            .alert(L("التسجيل شغال", "Recording in progress"), isPresented: Binding(get: { recorder.conflict != nil }, set: { if !$0 { recorder.conflict = nil } }), presenting: recorder.conflict) { item in
                Button(L("أوقف التسجيل وشغّل", "Stop recording and play"), role: .destructive) {
                    recorder.stop()
                    // Give the provider a moment to see that the connection has closed.
                    Task { try? await Task.sleep(for: .milliseconds(800)); player.play(item, app: app) }
                }
                Button(L("كمّل التسجيل", "Keep recording"), role: .cancel) {}
            } message: { _ in Text(L("اشتراكك يسمح باتصال واحد. إذا شغّلت شيئًا ثانيًا يتوقف التسجيل، والجزء المسجّل ينحفظ.", "Your subscription allows one connection. Playing something else stops the recording. What's been recorded is kept.")) }
            .onAppear { app.beforeSwitch = { player.close() } }
            .onChange(of: app.choosing) { openReminder() }
            .onChange(of: app.profile.name, initial: true) { old, new in
                if !room.active, room.name.isEmpty || room.name == old { room.name = new }
            }
    }

    private func openReminder() {
        guard !lock.locked, !app.choosing, !player.followsHost, let item = reminders.opened, app.current != nil else { return }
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
    @ViewBuilder private var profiles: some View {
        #if CINEMA
        CinemaProfiles()
        #else
        ProfilesView()
        #endif
    }
    @ViewBuilder private var main: some View {
        if let account = app.current {
            if app.choosing { profiles } else { AppTabs().id("\(account.id)|\(app.profile.id)") }
        } else { LoginView() }
    }
}

#if CINEMA
typealias AppTabs = CinemaTabs
#else
typealias AppTabs = MainTabs
#endif

enum AppTab: String { case home, live, library, search }

struct MainTabs: View {
    @State private var tab = AppTab(rawValue: UserDefaults.standard.string(forKey: "startTab") ?? "") ?? .home

    var body: some View {
        if #available(iOS 18.0, *) {
            // On iOS 26 the system draws the search tab as its own glass button.
            TabView(selection: $tab) {
                Tab(L("الرئيسية", "Home"), systemImage: "house.fill", value: AppTab.home) { HomeView() }
                Tab(L("مباشر", "Live"), systemImage: "tv.fill", value: AppTab.live) { LiveView() }
                Tab(L("المكتبة", "Library"), systemImage: "books.vertical.fill", value: AppTab.library) { LibraryView() }
                Tab(L("بحث", "Search"), systemImage: "magnifyingglass", value: AppTab.search, role: .search) { SearchView() }
            }
            .minimizingTabBar()
        } else { older }
    }
    private var older: some View {
        TabView(selection: $tab) {
            HomeView().tabItem { Label(L("الرئيسية", "Home"), systemImage: "house.fill") }.tag(AppTab.home)
            LiveView().tabItem { Label(L("مباشر", "Live"), systemImage: "tv.fill") }.tag(AppTab.live)
            LibraryView().tabItem { Label(L("المكتبة", "Library"), systemImage: "books.vertical.fill") }.tag(AppTab.library)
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
        case "themes": AnyView(NavigationStack { ThemePicker() })
        case "movie": app.movies.snapshot.items.first.map { m in AnyView(NavigationStack { FilmPage(movie: m) }) }
        case "show": app.shows.snapshot.items.first.map { s in AnyView(NavigationStack { SeriesPage(show: s) }) }
        case "settings": AnyView(Color.clear.screenBackground().sheet(isPresented: .constant(true)) { SettingsView() })
        case "editor": AnyView(Color.clear.screenBackground().sheet(isPresented: .constant(true)) { ProfileEditor(profile: app.profile, isNew: false) })
        case "record": app.live.snapshot.items.first.map { c in AnyView(Color.clear.screenBackground().sheet(isPresented: .constant(true)) { RecordSheet(channel: c.playItem) }) }
        case "team": AnyView(Color.clear.screenBackground().sheet(isPresented: .constant(true)) { TeamPicker() })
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
    /// "watch" records the channel on screen, "one" does the same with a single connection, "library" fills the recordings page.
    private static func record(_ kind: String, _ app: AppModel, _ player: PlayerSession) async {
        let recorder = Recorder.shared
        recorder.attach(app: app, player: player)
        func nap(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func log(_ what: String) {
            NSLog("TEST record %@ seconds=%.1f bytes=%lld active=%d item=%@ phase=%@ position=%.1f phone=%d", what, recorder.seconds, recorder.bytes, recorder.active == nil ? 0 : 1, player.item?.title ?? "none", "\(player.phase)", player.position, player.playsFromPhone ? 1 : 0)
        }
        guard let channel = app.live.snapshot.byID[2]?.playItem else { NSLog("TEST record no channel"); return }
        if kind == "library" {
            for (id, title) in [(2, "مباراة الجمعة"), (4, "ملخص الجولة")] {
                guard let c = app.live.snapshot.byID[id]?.playItem else { continue }
                recorder.start(c, title: title, until: nil)
                await nap(id == 2 ? 16 : 14)
                recorder.stop()
                await nap(3)
            }
            if let c = app.live.snapshot.items.first, let next = (try? await app.client?.fullEPG(c.id))?.first(where: { $0.start > .now }) { await recorder.togglePlan(next, c, remind: false) }
            NSLog("TEST library entries=%d pictures=%d plans=%d", app.recordings.count, app.recordings.filter { FileManager.default.fileExists(atPath: $0.picture.path) }.count, recorder.plans.count)
            return
        }
        if kind == "one" { app.testSingle() }
        player.play(channel, queue: app.live.snapshot.items.map(\.playItem), app: app)
        await nap(8)
        log("before")
        recorder.start(channel, title: "مباراة الجمعة", until: nil)
        for _ in 0..<(kind == "background" ? 60 : 22) { await nap(1); log("during") }
        if kind == "background" { return }
        recorder.mark()
        NSLog("TEST record relayed=%d blocked=%d", recorder.relaySource(for: channel) == nil ? 0 : 1, app.movies.snapshot.items.first.map { recorder.blocks($0.playItem()) } == true ? 1 : 0)
        if kind == "hold" { return }
        player.replay(12)
        for _ in 0..<5 { await nap(1); log("replay") }
        player.returnToLive()
        for _ in 0..<6 { await nap(1); log("live") }
        recorder.stop()
        for _ in 0..<8 { await nap(1); log("after") }
        guard let saved = app.recordings.first else { NSLog("TEST record nothing saved"); return }
        player.play(saved.playItem, app: app, startAt: 10)
        for _ in 0..<7 { await nap(1); log("saved") }
        NSLog("TEST record length=%.1f saved=%.1f marks=%d picture=%d", player.duration, saved.seconds, saved.marks.count, FileManager.default.fileExists(atPath: saved.picture.path) ? 1 : 0)
        player.seek(to: 25)
        for _ in 0..<6 { await nap(1); log("sought") }
    }
    static func run(app: AppModel, player: PlayerSession, room: WatchRoom) async {
        let d = UserDefaults.standard
        guard let server = d.string(forKey: "testServer") else { return }
        do { try await app.signIn(name: "Demo", address: server, username: "demo", password: "p@ss/1") } catch { print("TEST login failed", error); return }
        for _ in 0..<80 where app.movies.state != .ready || app.live.state != .ready || app.shows.state != .ready { try? await Task.sleep(for: .milliseconds(250)) }
        NSLog("TEST live=%@ movies=%@ shows=%@", "\(app.live.state)", "\(app.movies.state)", "\(app.shows.state)")
        if d.bool(forKey: "testTeam") {
            // Follows Real Madrid, as the stand-in panel's guide does, and opens the channel that shows the next match.
            await app.prepareBook()
            await FootballStore.shared.loadClubs("esp.1")
            guard let team = FootballStore.shared.clubs["esp.1"]?.first(where: { $0.id == "86" }) else { NSLog("TEST team missing"); return }
            app.toggleTeam(team)
            await FootballStore.shared.refresh(team)
            guard let match = FootballStore.shared.next(team) else { NSLog("TEST team no match"); return }
            let found = await CarrierFinder.find(match, app: app)
            NSLog("TEST team=%@ match=%@-%@ sure=%@ usual=%d crests=%d", team.name, match.home.name, match.away.name, found.first { $0.sure }?.entry.title ?? "none", found.filter { !$0.sure }.count, match.home.logo != nil && match.away.logo != nil ? 1 : 0)
            if d.bool(forKey: "testPlayTeam"), let first = found.first { player.play(app.preferred(first.entry).playItem, app: app); try? await Task.sleep(for: .seconds(8)); NSLog("TEST team playing=%@ phase=%@", player.item?.title ?? "none", "\(player.phase)") }
            return
        }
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
        if let kind = d.string(forKey: "testRecord") { await record(kind, app, player); return }
        if d.string(forKey: "testPlay") == "next" {
            guard let show = app.shows.snapshot.items.first, let info = try? await app.client?.showInfo(show.id) else { return }
            let items = info.seasons.flatMap(\.episodes).map(show.playItem)
            player.play(items[0], queue: items, app: app, startAt: 12)
            for _ in 0..<32 { try? await Task.sleep(for: .seconds(1)); NSLog("TEST next item=%@ counting=%d phase=%@", player.item?.subtitle ?? "none", player.upNext == nil ? 0 : 1, "\(player.phase)") }
            return
        }
        switch d.string(forKey: "testPlay") {
        case "live": if let c = app.live.snapshot.items.first { player.play(c.playItem, queue: app.live.snapshot.items.map(\.playItem), app: app) }
        case "mp4", "mkv":
            if let m = app.movies.snapshot.items.first(where: { $0.ext == d.string(forKey: "testPlay") }) { player.play(m.playItem(), app: app) }
        default: return
        }
        for _ in 0..<30 {
            try? await Task.sleep(for: .seconds(1))
            NSLog("TEST item=%@ engine=%@ phase=%@ position=%.1f pip=%d", player.item?.title ?? "none", player.engineKind.rawValue, "\(player.phase)", player.position, player.engine?.canPictureInPicture == true ? 1 : 0)
        }
    }
}
#endif
