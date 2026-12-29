import Foundation

/// Places outside a tab that widgets, shortcuts and links can open.
enum HomePage: String, CaseIterable, Identifiable, Hashable, Sendable {
    case bein, osn, sky, night, mine, recap, multi
    var id: String { rawValue }
}

/// Links that widgets, Live Activities and icon shortcuts use to open the app.
enum AppLink: Equatable, Sendable {
    /// The identifier of a `PlayItem`. The app only plays it when it knows the item.
    case play(String)
    case page(HomePage)
    case search

    var url: URL {
        var c = URLComponents()
        c.scheme = "tatv"
        switch self {
        case .play(let id): c.host = "play"; c.queryItems = [URLQueryItem(name: "id", value: id)]
        case .page(let page): c.host = "open"; c.path = "/" + page.rawValue
        case .search: c.host = "search"
        }
        return c.url!
    }
    init?(_ url: URL) {
        guard url.scheme?.lowercased() == "tatv", let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        switch c.host {
        case "play":
            guard let id = c.queryItems?.first(where: { $0.name == "id" })?.value, !id.isEmpty else { return nil }
            self = .play(id)
        case "open":
            guard let page = HomePage(rawValue: String(c.path.dropFirst())) else { return nil }
            self = .page(page)
        case "search": self = .search
        default: return nil
        }
    }
}

/// What the widgets show. Titles and small pictures only: never an account, an address or a password.
struct WidgetBoard: Codable, Equatable, Sendable {
    struct Tile: Codable, Equatable, Identifiable, Sendable {
        var id: String
        var title: String
        var subtitle = ""
        var progress: Double?
        var image: Data?
        var url: URL { AppLink.play(id).url }
    }
    var arabic = true
    var accent: [Double] = [0, 0.725, 0.976]
    var watching: [Tile] = []
    var channels: [Tile] = []
    var hours = 0.0
    var streak = 0
    /// Days watched, as `WatchStats` keys, so the widget can redraw the week itself after midnight.
    var days: [String] = []

    /// Small enough for the Keychain, which is the only shared place some re-signed installs have.
    func trimmed(to limit: Int) -> WidgetBoard {
        var out = self
        while let size = try? JSONEncoder().encode(out).count, size > limit {
            if let i = out.channels.lastIndex(where: { $0.image != nil }), out.channels.filter({ $0.image != nil }).count > 4 { out.channels[i].image = nil }
            else if let i = out.watching.lastIndex(where: { $0.image != nil }) { out.watching[i].image = nil }
            else if let i = out.channels.lastIndex(where: { $0.image != nil }) { out.channels[i].image = nil } else { break }
        }
        return out
    }
}
