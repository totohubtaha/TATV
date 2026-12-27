import SwiftUI

@main
struct TATVApp: App {
    @State private var app = AppModel()
    @State private var player = PlayerSession()
    @AppStorage("language") private var language = AppLanguage.current.rawValue

    var body: some Scene {
        WindowGroup {
            RootView()
                .id(language)
                .environment(app)
                .environment(player)
                .environment(\.locale, AppLanguage.current.locale)
                .environment(\.layoutDirection, AppLanguage.current == .arabic ? .rightToLeft : .leftToRight)
                .preferredColorScheme(.dark)
                .tint(TA.accent)
                #if DEBUG
                .task { await TestHooks.run(app: app, player: player) }
                #endif
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player

    var body: some View {
        ZStack {
            if let account = app.current { MainTabs().id(account.id) } else { LoginView() }
            PlayerOverlay()
        }
        .animation(.smooth(duration: 0.35), value: app.current?.id)
        .onChange(of: app.current?.id) { player.close() }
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
    static func run(app: AppModel, player: PlayerSession) async {
        let d = UserDefaults.standard
        guard let server = d.string(forKey: "testServer") else { return }
        do { try await app.signIn(name: "Demo", address: server, username: "demo", password: "p@ss/1") } catch { print("TEST login failed", error); return }
        for _ in 0..<40 where app.movies.state != .ready || app.live.state != .ready { try? await Task.sleep(for: .milliseconds(250)) }
        NSLog("TEST live=%@ movies=%@ shows=%@", "\(app.live.state)", "\(app.movies.state)", "\(app.shows.state)")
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
