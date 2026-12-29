import ActivityKit
import Observation
import SwiftUI
import WidgetKit

/// Holds a link from a widget, a Live Activity or an icon shortcut until the app is ready for it.
@MainActor @Observable
final class Router {
    static let shared = Router()
    var pending: AppLink?
    /// The page to push on the home tab.
    var page: HomePage?
    /// The tab to switch to.
    var tab: AppTab?

    private init() {}

    /// Returns quietly while the lists that could contain the item are still loading; it is called again when they are ready.
    func follow(_ app: AppModel, _ player: PlayerSession) {
        guard let link = pending else { return }
        if player.followsHost { pending = nil; return }
        switch link {
        case .search: tab = .search
        case .page(let page):
            tab = .home
            self.page = nil
            Task { self.page = page }
        case .play(let id):
            if let entry = app.user.history.first(where: { $0.id == id }), !entry.item.isLive {
                if !app.isConcealed(entry.item) { player.play(entry.item, app: app) }
            } else if let channel = app.live.snapshot.items.first(where: { $0.playItem.id == id }) {
                player.play(channel.playItem, app: app)
            } else if app.live.state == .idle || app.live.state == .loading { return }
            pending = nil
            return
        }
        if player.presentation == .full { player.presentation = .mini }
        pending = nil
    }
}

/// Shortcuts under the app icon.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { SceneDelegate.open(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
    static func setShortcuts() {
        UIApplication.shared.shortcutItems = [
            (L("بحث", "Search"), "magnifyingglass", AppLink.search), (L("سهرة الليلة", "Tonight"), "moon.stars.fill", .page(.night)),
            (L("4 قنوات معًا", "Four channels"), "rectangle.split.2x2.fill", .page(.multi)), (L("قنوات beIN", "beIN channels"), "sportscourt.fill", .page(.bein)),
        ].map { UIApplicationShortcutItem(type: $0.2.url.absoluteString, localizedTitle: $0.0, localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: $0.1)) }
    }
}
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    static func open(_ item: UIApplicationShortcutItem) { if let link = URL(string: item.type).flatMap(AppLink.init) { Router.shared.pending = link } }
    func windowScene(_ scene: UIWindowScene, performActionFor item: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        Self.open(item)
        completionHandler(true)
    }
}

/// Keeps the widgets up to date.
@MainActor @Observable
final class WidgetSync {
    static let shared = WidgetSync()
    private(set) var board = WidgetBoard()
    @ObservationIgnored private var saved: WidgetBoard?
    @ObservationIgnored private var work: Task<Void, Never>?

    private init() {}

    /// Home and Lock Screens can be read by anyone holding the phone, so a locked app or profile shows nothing there.
    func update(_ app: AppModel, locked: Bool) {
        work?.cancel()
        let background = UIApplication.shared.beginBackgroundTask()
        work = Task {
            defer { UIApplication.shared.endBackgroundTask(background) }
            var next = WidgetBoard(arabic: AppLanguage.current == .arabic)
            var (r, g, b): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
            if UIColor(TA.accent).getRed(&r, green: &g, blue: &b, alpha: nil) { next.accent = [Double(r), Double(g), Double(b)] }
            if app.current != nil, !app.choosing, !locked, !app.profile.locked {
                let watching = Array(app.continueWatching.prefix(8))
                var seen = Set<Int>()
                let channels = Array((app.user.channels.compactMap { app.live.snapshot.byID[$0] } + app.recentChannels).filter { seen.insert($0.id).inserted }.prefix(12))
                // All at once: a slow picture server would otherwise hold up the whole board.
                let pictures = await Self.pictures(watching.map { ([$0.item.artwork].compactMap { $0 }, false) } + channels.map { (LogoBook.shared.links(for: $0.name, panel: $0.logo), true) })
                next.watching = watching.enumerated().map { i, entry in .init(id: entry.id, title: entry.item.title, subtitle: entry.item.subtitle, progress: entry.progress, image: pictures[i]) }
                next.channels = channels.enumerated().map { i, channel in .init(id: channel.playItem.id, title: channel.name, image: pictures[watching.count + i]) }
                next.hours = app.user.stats.total / 3600
                next.streak = app.user.stats.streak()
                next.days = app.user.stats.days.filter { $0.value >= 60 }.keys.sorted().suffix(400)
            }
            guard !Task.isCancelled else { return }
            board = next
            // Lists still loading would briefly empty the widget.
            if app.current != nil, !app.choosing, app.live.state != .ready, next.channels.isEmpty, !locked { return }
            guard next != saved else { return }
            saved = next
            await Task.detached(priority: .utility) { BoardStore.save(next) }.value
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
    nonisolated private static func pictures(_ wanted: [([String], Bool)]) async -> [Int: Data] {
        await withTaskGroup(of: (Int, Data?).self) { group in
            for (i, (links, logo)) in wanted.enumerated() {
                group.addTask {
                    // Logos are transparent, which JPEG can't keep.
                    if logo { return (i, await ImageLoader.shared.logo(links, maxPixel: 120)?.pngData()) }
                    guard let url = links.first.flatMap(URL.init(string:)), let image = await ImageLoader.shared.image(url, maxPixel: 240) else { return (i, nil) }
                    return (i, image.jpegData(compressionQuality: 0.72))
                }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }
}

/// Follows a programme on the Lock Screen and in the Dynamic Island.
@MainActor @Observable
final class ProgramFollow {
    static let shared = ProgramFollow()
    private(set) var following: String?
    var problem = false

    private init() { refresh() }

    static func id(_ entry: EPGEntry, _ channel: Channel) -> String { "\(channel.id)-\(Int(entry.start.timeIntervalSince1970))" }
    private static func id(_ a: Activity<ProgramActivity>) -> String { "\(a.attributes.itemID.split(separator: "-").dropFirst().first ?? "")-\(Int(a.content.state.start.timeIntervalSince1970))" }

    /// Clears programmes that are over. Nothing can do that while the app is closed.
    func refresh() {
        for activity in Activity<ProgramActivity>.activities where activity.content.state.end <= .now || activity.activityState != .active && activity.activityState != .stale {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        following = Activity<ProgramActivity>.activities.first { $0.content.state.end > .now && $0.activityState == .active }.map(Self.id)
    }
    func toggle(_ entry: EPGEntry, _ channel: Channel) async {
        let id = Self.id(entry, channel), stop = following == id
        for activity in Activity<ProgramActivity>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
        following = nil
        problem = false
        guard !stop, entry.end > .now else { return }
        var (r, g, b): (CGFloat, CGFloat, CGFloat) = (0, 0.7, 1)
        UIColor(TA.accent).getRed(&r, green: &g, blue: &b, alpha: nil)
        // The system allows 4 KB in all, so long names are cut.
        let attributes = ProgramActivity(channel: String(channel.name.prefix(60)), itemID: channel.playItem.id, arabic: AppLanguage.current == .arabic, accent: [Double(r), Double(g), Double(b)])
        let state = ProgramActivity.ContentState(title: String(entry.title.prefix(120)), start: entry.start, end: entry.end)
        do {
            _ = try Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: entry.end))
            following = id
        } catch { problem = true }
        #if DEBUG
        NSLog("TEST activity started=%d", following == id ? 1 : 0)
        #endif
    }
}
