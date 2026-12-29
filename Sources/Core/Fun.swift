import Foundation

// MARK: Tonight

enum Mood: String, CaseIterable, Identifiable, Sendable {
    case laugh, action, scary, drama, family, any
    var id: String { rawValue }
    private var words: [String] {
        switch self {
        case .laugh: ["comedy", "كوميد", "ضحك", "مسرحي"]
        case .action: ["action", "اكشن", "thriller", "اثاره", "crime", "جريمه", "adventure", "مغامر"]
        case .scary: ["horror", "رعب"]
        case .drama: ["drama", "دراما", "romance", "رومانس"]
        case .family: ["family", "عائل", "kids", "اطفال", "animation", "cartoon", "كرتون", "انيميشن", "انمي"]
        case .any: []
        }
    }
    func matches(_ text: String) -> Bool {
        if self == .any { return true }
        let folded = foldForSearch(text)
        return words.contains { folded.contains($0) }
    }
    /// Movies whose section fits the mood, and a sample of the rest whose genre has to be looked up.
    func pool(_ movies: CatalogSnapshot<Movie>, excluding seen: Set<Int>) -> (sure: [Movie], maybe: [Movie]) {
        let sections = Set(movies.categories.filter { matches($0.name) }.map(\.id))
        let fresh = movies.items.filter { !seen.contains($0.id) }
        let sure = self == .any ? fresh : fresh.filter { sections.contains($0.categoryID) }
        let maybe = self == .any ? [] : fresh.filter { !sections.contains($0.categoryID) }
        // Well rated films come up first, in a different order every time.
        func deal(_ list: [Movie]) -> [Movie] {
            let mixed = list.shuffled()
            return Array((mixed.filter { $0.rating >= 6 } + mixed.filter { $0.rating < 6 }).prefix(24))
        }
        return (deal(sure), deal(maybe))
    }
}

enum Evening: String, CaseIterable, Identifiable, Sendable {
    case short, normal, long, any
    var id: String { rawValue }
    /// Nil when the panel doesn't say how long the film is.
    func fits(_ seconds: Double) -> Bool? {
        if self == .any { return true }
        guard seconds > 0 else { return nil }
        let minutes = seconds / 60
        return switch self { case .short: minutes <= 95; case .normal: minutes > 80 && minutes <= 130; case .long: minutes > 120; case .any: true }
    }
}

// MARK: Recap

struct WatchStats: Codable, Sendable {
    var days: [String: Double] = [:]
    var titles: [String: Double] = [:]
    var finished = Set<String>()
    var late = 0.0
    var sport = 0.0

    static func key(_ date: Date, _ calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let c = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    mutating func add(_ seconds: Double, title: String, sport isSport: Bool, at date: Date = .now, calendar: Calendar = .current) {
        guard seconds > 0, seconds < 3600 else { return }
        days[Self.key(date, calendar), default: 0] += seconds
        titles[title, default: 0] += seconds
        if (0..<5).contains(calendar.component(.hour, from: date)) { late += seconds }
        if isSport { sport += seconds }
        if titles.count > 300 { titles = Dictionary(uniqueKeysWithValues: titles.sorted { $0.value > $1.value }.prefix(200).map { ($0.key, $0.value) }) }
    }
    var total: Double { days.values.reduce(0, +) }
    var bestDay: Double { days.values.max() ?? 0 }
    func top(_ count: Int) -> [(title: String, seconds: Double)] {
        titles.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(count).map { ($0.key, $0.value) }
    }
    /// Watching for a minute makes the day count.
    private func watched(_ date: Date, _ calendar: Calendar) -> Bool { days[Self.key(date, calendar)] ?? 0 >= 60 }
    /// The last seven days, oldest first.
    func week(ending now: Date = .now, calendar: Calendar = .current) -> [(date: Date, watched: Bool)] {
        (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: now) }.map { ($0, watched($0, calendar)) }
    }
    /// Days in a row up to today. Today itself may still be to come.
    func streak(now: Date = .now, calendar: Calendar = .current) -> Int {
        var day = now, count = 0
        if !watched(day, calendar) { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        while watched(day, calendar) {
            count += 1
            guard let before = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = before
        }
        return count
    }
}

enum Badge: String, CaseIterable, Identifiable, Sendable {
    case starter, night, marathon, loyal, fan, cinema, explorer, legend
    var id: String { rawValue }
    /// From 0 to 1; the badge is earned at 1.
    func progress(_ s: WatchStats, streak: Int) -> Double {
        let part: Double = switch self {
        case .starter: s.total / 3600
        case .night: s.late / (2 * 3600)
        case .marathon: s.bestDay / (5 * 3600)
        case .loyal: Double(streak) / 7
        case .fan: s.sport / (5 * 3600)
        case .cinema: Double(s.finished.count) / 10
        case .explorer: Double(s.titles.count) / 25
        case .legend: s.total / (100 * 3600)
        }
        return min(max(part, 0), 1)
    }
}

// MARK: Personal channels

struct MyChannel: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var symbol = 0
    var shows: [Int] = []
    var movies: [Int] = []
    var shuffled = true

    /// Takes one item from each list in turn, so the same series never plays all evening.
    static func lineup(_ lists: [[PlayItem]], limit: Int = 40) -> [PlayItem] {
        var out: [PlayItem] = [], seen = Set<String>(), row = 0
        while out.count < limit, lists.contains(where: { $0.count > row }) {
            for list in lists where list.count > row && out.count < limit { if seen.insert(list[row].id).inserted { out.append(list[row]) } }
            row += 1
        }
        return out
    }
}

/// Where a series' opening titles start and end, as marked by the viewer.
struct IntroMark: Codable, Hashable, Sendable {
    var start: Double
    var end: Double
    func contains(_ position: Double) -> Bool { end > start && position >= start && position < end - 2 }
}

// MARK: Stand-ins

/// Finds the same channel in another quality, for when one stream is down.
enum ChannelTwin {
    static func key(_ name: String) -> [String] { Network.words(name).filter { !Quality.names.contains($0) } }
    static func find(_ id: Int, tried: Set<Int>, in live: CatalogSnapshot<Channel>) -> Channel? {
        guard let channel = live.byID[id] else { return nil }
        let wanted = key(channel.name)
        guard !wanted.isEmpty else { return nil }
        return live.items.filter { $0.id != id && !tried.contains($0.id) && key($0.name) == wanted }
            .min { Quality(Network.words($0.name)) < Quality(Network.words($1.name)) }
    }
}
