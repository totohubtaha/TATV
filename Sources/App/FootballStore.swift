import Foundation
import Observation

/// Fixtures and scores for every league the app knows. Kept between launches, so the cards show at once.
@MainActor @Observable
final class FootballStore {
    static let shared = FootballStore()
    private(set) var matches: [Match] = []
    private(set) var loading = false
    private(set) var failed = false
    private(set) var clubs: [String: [Team]] = [:]
    @ObservationIgnored private var updated = Date.distantPast
    @ObservationIgnored private let file = URL.cachesDirectory.appending(path: "matches.json")
    @ObservationIgnored private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    private init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([Match].self, from: data) { matches = saved }
    }

    var hasLive: Bool { matches.contains { $0.state == .live || $0.state == .before && $0.date < .now && $0.date > .now.addingTimeInterval(-9000) } }

    func refresh(force: Bool = false) async {
        guard !loading, force || hasLive || Date().timeIntervalSince(updated) > 1800 else { return }
        let whole = force || Date().timeIntervalSince(updated) > 1800
        loading = true
        defer { loading = false }
        let from = Date.now.addingTimeInterval(-86400), to = Date.now.addingTimeInterval(10 * 86400), session = session
        // Between full updates only the leagues being played now are read again.
        let playing = Set(matches.filter { $0.state == .live || $0.state == .before && $0.date < .now }.map(\.league))
        let leagues = whole ? League.all : League.all.filter { playing.contains($0.id) }
        // A league that doesn't answer keeps what it had.
        let fresh = await withTaskGroup(of: (String, [Match]?).self) { group in
            for league in leagues {
                group.addTask {
                    var list: [String: Match] = [:]
                    for month in FootballFeed.months(from: from, to: to) {
                        guard let (data, response) = try? await session.data(from: FootballFeed.scoreboard(league.id, month: month)), (response as? HTTPURLResponse)?.statusCode == 200 else { return (league.id, nil) }
                        for match in FootballFeed.matches(data, league: league.id) where match.date > from && match.date < to { list[match.id] = match }
                    }
                    return (league.id, Array(list.values))
                }
            }
            return await group.reduce(into: [String: [Match]]()) { $0[$1.0] = $1.1 }
        }
        if whole { failed = fresh.isEmpty }
        #if DEBUG
        NSLog("TEST football leagues=%d matches=%d logos=%d", fresh.count, fresh.values.joined().count, fresh.values.joined().filter { $0.home.logo != nil && $0.away.logo != nil }.count)
        #endif
        guard !fresh.isEmpty else { return }
        if whole { updated = .now }
        let list = (matches.filter { fresh[$0.league] == nil && $0.date > from } + fresh.values.joined()).sorted { $0.date < $1.date }
        if list != matches { matches = list; try? JSONEncoder().encode(list).write(to: file, options: .atomic) }
    }

    func loadClubs(_ league: String) async {
        guard clubs[league] == nil, let (data, _) = try? await session.data(from: FootballFeed.teams(league)) else { return }
        let list = FootballFeed.teams(data)
        if !list.isEmpty { clubs[league] = list }
    }
}
