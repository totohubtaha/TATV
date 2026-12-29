import SwiftUI

@main
struct TATVApp: App {
    @State private var app = AppModel()
    @State private var player = PlayerSession()
    @State private var room = WatchRoom()
    @State private var lock = AppLock()
    @AppStorage("language") private var language = AppLanguage.current.rawValue

    var body: some Scene {
        WindowGroup {
            RootView()
                .id(language)
                .environment(app)
                .environment(player)
                .environment(room)
                .environment(lock)
                .task { room.attach(app: app, player: player) }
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
    @Environment(\.scenePhase) private var phase
    private var reminders: Reminders { .shared }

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
            .onChange(of: app.current?.id) { player.close() }
    }

    private func openReminder() {
        guard !lock.locked, !player.followsHost, let item = reminders.opened, app.current != nil else { return }
        reminders.opened = nil
        player.play(item, app: app)
    }

    private var content: some View {
        ZStack {
            #if DEBUG
            if let page = TestHooks.page(app) { page } else if let account = app.current { MainTabs().id(account.id) } else { LoginView() }
            #else
            if let account = app.current { MainTabs().id(account.id) } else { LoginView() }
            #endif
            PlayerOverlay()
        }
        .animation(.smooth(duration: 0.35), value: app.current?.id)
    }
}

enum AppTab: String { case home, live, movies, shows, search }

struct MainTabs: View {
    @State private var tab = AppTab(rawValue: UserDefaults.standard.string(forKey: "startTab") ?? "") ?? .home

    var body: some View {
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
        case "themes": AnyView(NavigationStack { ThemePicker() })
        case "movie": app.movies.snapshot.items.first.map { m in AnyView(NavigationStack { MovieDetail(movie: m) }) }
        case "downloads": AnyView(NavigationStack { DownloadsView() })
        case "guide": app.live.snapshot.items.first.map { c in AnyView(NavigationStack { GuideView(channel: c) }) }
        default: nil
        }
    }
    static func run(app: AppModel, player: PlayerSession, room: WatchRoom) async {
        let d = UserDefaults.standard
        guard let server = d.string(forKey: "testServer") else { return }
        do { try await app.signIn(name: "Demo", address: server, username: "demo", password: "p@ss/1") } catch { print("TEST login failed", error); return }
        for _ in 0..<40 where app.movies.state != .ready || app.live.state != .ready { try? await Task.sleep(for: .milliseconds(250)) }
        NSLog("TEST live=%@ movies=%@ shows=%@", "\(app.live.state)", "\(app.movies.state)", "\(app.shows.state)")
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
            NSLog("TEST download saved=%d", file == nil ? 0 : 1)
            if file != nil { player.play(m.playItem(), app: app) }
            for _ in 0..<8 { try? await Task.sleep(for: .seconds(1)); NSLog("TEST offline phase=%@ position=%.1f", "\(player.phase)", player.position) }
            player.close()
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
