import Foundation
import Observation
import UIKit
import Vision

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

    // MARK: Player pictures

    private struct Kept: Codable { var photo: PlayerPhoto?; var date: Date }
    private var kept: [String: Kept] = [:]
    @ObservationIgnored private var asking = Set<String>()
    @ObservationIgnored private let photoFile = URL.cachesDirectory.appending(path: "players.json")

    func photo(_ team: Team) -> PlayerPhoto? { kept[team.id]?.photo }
    /// Looks for a newer picture twice a day.
    func loadPhoto(_ team: Team, league: String) async {
        if let have = kept[team.id], Date().timeIntervalSince(have.date) < 43200 { return }
        guard asking.insert(team.id).inserted else { return }
        defer { asking.remove(team.id) }
        async let a = session.data(from: FootballFeed.news(league, team: team.id))
        async let b = session.data(from: FootballFeed.roster(league, team: team.id))
        guard let news = try? await a.0, let roster = try? await b.0 else { return }
        var best: PlayerPhoto?
        for photo in FootballFeed.photos(news, players: FootballFeed.players(roster)).prefix(4) {
            guard let url = URL(string: photo.url), let image = await ImageLoader.shared.image(url, maxPixel: 1296)?.cgImage else { continue }
            let found = await Task.detached(priority: .utility) { Self.locate(photo, image) }.value
            if let found { best = found; break }
        }
        #if DEBUG
        NSLog("TEST photo team=%@ player=%@ x=%.2f y=%.2f face=%.2f", team.name, best?.player ?? "none", best?.x ?? 0, best?.y ?? 0, best?.face ?? 0)
        #endif
        kept[team.id] = Kept(photo: best, date: .now)
        try? JSONEncoder().encode(kept).write(to: photoFile, options: .atomic)
    }
    /// Finds the player, so the crop never cuts a face. Nil when nobody is large enough.
    nonisolated private static func locate(_ photo: PlayerPhoto, _ image: CGImage) -> PlayerPhoto? {
        var out = photo
        func use(_ box: CGRect) { out.x = box.midX; out.y = 1 - box.midY; out.face = box.height }
        let faces = VNDetectFaceRectanglesRequest(), people = VNDetectHumanRectanglesRequest()
        people.upperBodyOnly = false
        #if targetEnvironment(simulator)
        faces.usesCPUOnly = true; people.usesCPUOnly = true
        #endif
        let handler = VNImageRequestHandler(cgImage: image)
        try? handler.perform([faces])
        if let face = faces.results?.map(\.boundingBox).max(by: { $0.height < $1.height }), face.height > 0.06 { use(face); return out }
        try? handler.perform([people])
        if let body = people.results?.map(\.boundingBox).max(by: { $0.width * $0.height < $1.width * $1.height }), body.height > 0.45 {
            use(CGRect(x: body.minX, y: body.maxY - body.height * 0.17, width: body.width, height: body.height * 0.15)); return out
        }
        let size = CGSize(width: image.width, height: image.height)
        let old = CIDetector(ofType: CIDetectorTypeFace, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])?.features(in: CIImage(cgImage: image)) ?? []
        if let face = old.map(\.bounds).max(by: { $0.height < $1.height }), face.height / size.height > 0.06 {
            use(CGRect(x: face.minX / size.width, y: face.minY / size.height, width: face.width / size.width, height: face.height / size.height)); return out
        }
        return nil
    }

    private init() {
        if let data = try? Data(contentsOf: photoFile), let saved = try? JSONDecoder().decode([String: Kept].self, from: data) { kept = saved }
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
