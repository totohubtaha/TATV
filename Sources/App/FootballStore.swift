import Foundation
import Observation

/// Coming matches of the teams people follow. Kept between launches, so the card shows at once.
@MainActor @Observable
final class FootballStore {
    static let shared = FootballStore()
    private(set) var matches: [String: [Match]] = [:]
    private(set) var clubs: [String: [Team]] = [:]
    /// Teams whose last request didn't get through.
    private(set) var failed = Set<String>()
    private(set) var failedLeagues = Set<String>()
    @ObservationIgnored private var updated: [String: Date] = [:]
    @ObservationIgnored private var busy = Set<String>()
    @ObservationIgnored private let file = URL.cachesDirectory.appending(path: "team-matches.json")
    @ObservationIgnored private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    private init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([String: [Match]].self, from: data) { matches = saved }
    }
    private func save() { try? JSONEncoder().encode(matches).write(to: file, options: .atomic) }
    private func data(_ url: URL) async -> Data? {
        guard let (data, response) = try? await session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    func coming(_ team: Team) -> [Match] { (matches[team.id] ?? []).filter { $0.isOpen() } }
    func next(_ team: Team) -> Match? { coming(team).first }
    /// True once the server has answered for this team, even with nothing.
    func knows(_ team: Team) -> Bool { matches[team.id] != nil }

    func refresh(_ team: Team, force: Bool = false) async {
        guard busy.insert(team.id).inserted else { return }
        defer { busy.remove(team.id) }
        if force || Date().timeIntervalSince(updated[team.id] ?? .distantPast) > 1800 {
            if let data = await data(FootballFeed.schedule(team.id)) {
                var fresh = FootballFeed.matches(data)
                // A match leaves the fixtures when it kicks off, so the one being played is kept.
                let known = Set(fresh.map(\.id))
                fresh += (matches[team.id] ?? []).filter { !known.contains($0.id) && $0.isOn() }
                matches[team.id] = fresh.sorted { $0.date < $1.date }
                updated[team.id] = .now
                failed.remove(team.id)
                save()
            } else { failed.insert(team.id) }
        }
        // The score comes from the day's scoreboard.
        guard let match = next(team), match.isOn(), let data = await data(FootballFeed.scores(match.league, match.date)),
              var now = FootballFeed.matches(data, league: match.league).first(where: { $0.id == match.id }), let i = matches[team.id]?.firstIndex(where: { $0.id == match.id }) else { return }
        now.leagueName = match.leagueName
        if matches[team.id]?[i] != now { matches[team.id]?[i] = now; save() }
    }

    func loadClubs(_ league: String) async {
        guard clubs[league] == nil else { return }
        let list = await data(FootballFeed.teams(league)).map(FootballFeed.teams) ?? []
        if list.isEmpty { failedLeagues.insert(league) } else { failedLeagues.remove(league); clubs[league] = list }
    }
}

/// A channel that shows a match.
struct Carrier: Identifiable, Hashable {
    let entry: ChannelEntry
    /// The channel's own guide, or its name, says so.
    let sure: Bool
    var id: Int { entry.id }
}

@MainActor
enum CarrierFinder {
    /// Channels that say they show the match, then those that usually have the competition.
    static func find(_ match: Match, app: AppModel) async -> [Carrier] {
        await app.prepareBook()
        let all = app.book.merged
        let (named, usual, others) = await Task.detached(priority: .userInitiated) { () -> ([ChannelEntry], [ChannelEntry], [ChannelEntry]) in
            let named = all.filter { e in e.variants.contains { MatchChannels.names(match, in: $0.channel.name) } }
            let usual = MatchChannels.usual(match, in: all).filter { !named.contains($0) }
            let taken = Set((named + usual).map(\.id))
            // Arabic sports channels often name a match no list of rights knows about.
            let others = all.filter { $0.genre == .sport && ($0.tongue == .arabic || $0.tongue == nil) && !taken.contains($0.id) }
            return (named, usual, others)
        }.value
        // Few at a time, because providers block accounts that ask too much.
        let asked = Array(usual.prefix(24)) + others.prefix(max(0, 32 - min(usual.count, 24)))
        var sure = Set<Int>()
        for start in stride(from: 0, to: asked.count, by: 4) {
            if Task.isCancelled { break }
            await withTaskGroup(of: Int?.self) { group in
                for entry in asked[start..<min(start + 4, asked.count)] {
                    group.addTask {
                        // Often only one of the qualities has a guide.
                        for variant in entry.variants.prefix(3) {
                            let guide = await app.wholeGuide(for: variant.id)
                            if !guide.isEmpty { return MatchChannels.programme(match, in: guide) == nil ? nil : entry.id }
                        }
                        return nil
                    }
                }
                for await id in group { if let id { sure.insert(id) } }
            }
        }
        return named.map { Carrier(entry: $0, sure: true) } + asked.filter { sure.contains($0.id) }.map { Carrier(entry: $0, sure: true) }
            + usual.filter { !sure.contains($0.id) }.map { Carrier(entry: $0, sure: false) }
    }
}
