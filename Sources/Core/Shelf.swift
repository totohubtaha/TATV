import Foundation

/// How a list of films or series is ordered and narrowed.
struct ShelfOptions: Codable, Hashable, Sendable {
    enum Order: String, Codable, CaseIterable, Sendable { case provider, newest, rating, year, name }
    enum Era: String, Codable, CaseIterable, Sendable { case any, recent, twenties, tens, older }
    var order = Order.provider
    var era = Era.any
    /// The lowest rating to show. Zero shows everything, rated or not.
    var rating = 0
    var unwatched = false
    var isNarrowed: Bool { era != .any || rating > 0 || unwatched }

    func allows(year: Int?, rating stars: Double, now: Int) -> Bool {
        if rating > 0, stars < Double(rating) { return false }
        guard era != .any else { return true }
        guard let year else { return false }
        return switch era {
        case .any: true
        case .recent: year >= now - 1
        case .twenties: year >= 2020
        case .tens: (2010...2019).contains(year)
        case .older: year < 2010
        }
    }
}

/// What films and series share, so both lists can be sorted and filtered the same way.
protocol Title: CatalogItem {
    var rating: Double { get }
    var added: Double { get }
    var year: Int? { get }
}
extension Movie: Title {}
extension Show: Title {}

enum YearFinder {
    /// The panel's own field, else a year at the end of the name such as "Dune (2021)" or "Dune 2021 4K".
    static func find(_ json: [String: Any], name: String) -> Int? {
        for key in ["year", "releaseDate", "release_date", "releasedate"] {
            if let text = J.opt(json[key]), let year = Int(text.prefix(4)), valid(year) { return year }
        }
        let runs = name.split { !$0.isNumber }
        // A film can be called "2012", so a year that starts the name is its title.
        guard let last = runs.last(where: { $0.count == 4 }), last.startIndex != name.startIndex, let year = Int(last), valid(year) else { return nil }
        return year
    }
    private static func valid(_ year: Int) -> Bool { (1900...2100).contains(year) }
}

extension Array where Element: Title {
    func arranged(_ options: ShelfOptions, watched: Set<Int> = [], now: Int = Calendar(identifier: .gregorian).component(.year, from: .now)) -> [Element] {
        var list = self
        if options.isNarrowed {
            list = list.filter { options.allows(year: $0.year, rating: $0.rating > 10 ? $0.rating / 10 : $0.rating, now: now) && !(options.unwatched && watched.contains($0.id)) }
        }
        switch options.order {
        case .provider: break
        case .newest: list.sort { $0.added > $1.added }
        // Panels fill some ratings with nonsense above ten.
        case .rating: list.sort { ($0.rating <= 10 ? $0.rating : 0, $0.added) > ($1.rating <= 10 ? $1.rating : 0, $1.added) }
        case .year: list.sort { ($0.year ?? 0, $0.added) > ($1.year ?? 0, $1.added) }
        case .name: list.sort { $0.searchKey < $1.searchKey }
        }
        return list
    }
}

/// Finds names despite a typing mistake, for when the exact search finds nothing.
enum CloseMatch {
    /// One mistake in words of four letters or more, two in words of eight or more.
    static func allowed(_ word: String) -> Int { word.count >= 8 ? 2 : word.count >= 4 ? 1 : 0 }

    /// Counts wrong, missing, extra and swapped letters, giving up past the limit.
    static func distance(_ a: [UInt16], _ b: [UInt16], limit: Int) -> Int {
        if abs(a.count - b.count) > limit { return limit + 1 }
        if a.isEmpty || b.isEmpty { return Swift.max(a.count, b.count) }
        var before = [Int](), last = Array(0...b.count)
        for i in 1...a.count {
            var row = [i] + [Int](repeating: 0, count: b.count), best = i
            for j in 1...b.count {
                row[j] = Swift.min(last[j] + 1, row[j - 1] + 1, last[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { row[j] = Swift.min(row[j], before[j - 2] + 1) }
                best = Swift.min(best, row[j])
            }
            if best > limit { return limit + 1 }
            (before, last) = (last, row)
        }
        return last[b.count]
    }
}

extension CatalogSnapshot {
    /// Nearest names first. Every word that was typed must resemble a word of the name.
    func searchClose(_ text: String, limit: Int = 30) -> [T] {
        let words = foldForSearch(text).split { !$0.isLetter && !$0.isNumber }.map { (Array($0.utf16), CloseMatch.allowed(String($0))) }
        guard !words.isEmpty, words.contains(where: { $0.1 > 0 }) else { return [] }
        var hits: [(T, Int)] = []
        for item in items {
            if Task.isCancelled { return [] }
            let parts = item.searchKey.split { !$0.isLetter && !$0.isNumber }.map { Array($0.utf16) }
            var total = 0
            for (word, allowed) in words {
                // The last letters may not be typed yet, so the start of a longer word counts too.
                let best = parts.map { part in
                    Swift.min(CloseMatch.distance(word, part, limit: allowed), part.count > word.count && allowed > 0 ? CloseMatch.distance(word, Array(part.prefix(word.count)), limit: allowed) : allowed + 1)
                }.min() ?? allowed + 1
                if best > allowed { total = -1; break }
                total += best
            }
            if total >= 0 { hits.append((item, total)) }
        }
        return hits.enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.prefix(limit).map(\.element.0)
    }
}
