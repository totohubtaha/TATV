import Foundation

/// A place in a film or an episode the viewer wants to come back to.
struct Moment: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var item: PlayItem
    var at: Double
    var date = Date.now
}

/// One question of "Guess the film": a poster and four names.
struct GuessRound: Sendable {
    let answer: Movie
    let options: [Movie]

    /// Nil when the library is too small to offer four different names.
    static func deal(_ movies: [Movie], excluding used: Set<Int>) -> GuessRound? {
        guard movies.count >= 4 else { return nil }
        // Libraries can hold tens of thousands of films, so a few are drawn instead of shuffling all of them.
        func draw(_ fits: (Movie) -> Bool) -> Movie? {
            for _ in 0..<60 { if let m = movies.randomElement(), fits(m) { return m } }
            return movies.first(where: fits)
        }
        guard let answer = draw({ $0.poster != nil && !used.contains($0.id) }) else { return nil }
        var options = [answer], names: Set<String> = [answer.searchKey]
        while options.count < 4 {
            guard let other = draw({ !names.contains($0.searchKey) }) else { return nil }
            names.insert(other.searchKey); options.append(other)
        }
        return GuessRound(answer: answer, options: options.shuffled())
    }
    /// Quicker answers are worth more: from 100 down to 10.
    static func points(left: Double) -> Int { 10 + Int((min(max(left, 0), 1) * 90).rounded()) }
}
