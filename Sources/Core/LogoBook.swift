import Foundation

/// Finds a channel's real logo by its name in the public tv-logo/tv-logos collection.
/// Only the list of file names ships with the app. The pictures stay with the collection and load when a channel is shown.
final class LogoBook: Sendable {
    static let source = "https://raw.githubusercontent.com/tv-logo/tv-logos/d32e347bb7c4c640dceec23957802ad9182f58a6/countries/"
    static let shared = LogoBook((Bundle.main.url(forResource: "logos", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }) ?? "")

    /// Country folder, then the name's words in alphabetical order, so "Premium 1" and "1 Premium" are the same.
    private let books: [String: [String: String]]
    private let places: [String]

    init(_ list: String) {
        var books: [String: [String: String]] = [:]
        for line in list.split(separator: "\n") {
            let parts = line.split(separator: "/")
            guard let place = parts.first, let file = parts.last, parts.count > 1 else { continue }
            let words = file.split(separator: "-").dropLast().filter { $0 != "icon" }.map(String.init)
            books[String(place), default: [:]][Self.key(Self.tidy(words))] = String(line)
        }
        self.books = books
        places = Self.home + books.keys.filter { !Self.home.contains($0) }.sorted()
    }

    /// Searched first when the name doesn't say which country it is from.
    private static let home = ["world-middle-east", "united-arab-emirates", "lebanon", "international", "united-kingdom", "united-states"]
    private static let tags: [String: String] = [
        "ar": "", "arab": "", "arabic": "", "mena": "", "me": "", "ae": "", "uae": "", "ksa": "", "sa": "", "qa": "", "iq": "", "eg": "", "kw": "", "lb": "lebanon", "vip": "", "live": "", "sport": "", "sports": "",
        "uk": "united-kingdom", "gb": "united-kingdom", "en": "united-kingdom", "us": "united-states", "usa": "united-states", "fr": "france", "de": "germany", "ger": "germany", "tr": "turkey",
        "it": "italy", "ita": "italy", "es": "spain", "esp": "spain", "nl": "netherlands", "pt": "portugal", "in": "india", "ind": "india", "ca": "canada", "au": "australia", "pl": "poland", "ro": "romania",
        "gr": "greece", "al": "albania", "be": "belgium", "ch": "switzerland", "at": "austria", "rs": "serbia", "hr": "croatia", "il": "israel", "ru": "russia", "br": "brazil", "mx": "mexico", "se": "nordic", "dk": "nordic", "no": "nordic", "fi": "nordic",
    ]
    private static let ignored = Quality.names.union(["tv", "channel", "ch", "hdr", "k", "fps", "50", "60", "backup", "vip"])
    private static let same = ["sport": "sports", "masr": "maser", "egypt": "maser", "alarabiya": "arabiya", "yahla": "yahala"]
    private static let arabic = [("بي ان", " bein "), ("بين سبورت", " bein sports "), ("سبورتس", " sports "), ("سبورت", " sports "), ("ام بي سي", " mbc "), ("او اس ان", " osn "), ("سكاي نيوز عربيه", " sky news arabia "), ("سكاي", " sky "),
                                 ("العربيه الحدث", " al arabiya al hadath "), ("العربيه", " al arabiya "), ("ابوظبي", " abu dhabi "), ("ابو ظبي", " abu dhabi "), ("دبي", " dubai "), ("الشارقه", " sharjah "), ("الرياضيه", " sports "),
                                 ("الجزيره", " al jazeera "), ("ياهلا", " yahala "), ("قناه", " "), ("+", " plus "), ("الاولي", " 1 "), ("دراما", " drama "), ("اكشن", " action "), ("العراق", " iraq "), ("الاخباريه", " news ")]

    /// Splits "HD1" into "hd" and "1", then drops what doesn't identify a channel.
    private static func tidy(_ words: [String]) -> [String] {
        var out: [String] = []
        for word in words where !ignored.contains(word) {
            var part = ""
            for c in word {
                if let last = part.last, last.isNumber != c.isNumber { out.append(part); part = "" }
                part.append(c)
            }
            out.append(part)
        }
        return out.filter { !$0.isEmpty && !ignored.contains($0) }.map { same[$0] ?? $0 }
    }
    private static func key(_ words: [String]) -> String { words.sorted().joined(separator: " ") }

    /// Takes "UK: " or "AR | " off the front and says which folder it points to. An empty folder means the usual ones.
    private static func split(_ name: String) -> (folder: String, words: [String]) {
        var text = foldForSearch(name), folder = ""
        for (from, to) in arabic { text = text.replacingOccurrences(of: from, with: to) }
        while let cut = text.firstIndex(where: { ":|]┃│•".contains($0) }) {
            let tag = text[..<cut].filter(\.isLetter)
            guard text.index(after: cut) < text.endIndex, tag.isEmpty || tags[tag] != nil else { break }
            if folder.isEmpty { folder = tags[tag] ?? "" }
            text = String(text[text.index(after: cut)...])
        }
        var words = Network.words(text)
        if words.count > 2, ["ar", "uk", "us", "usa", "fr", "de", "tr"].contains(words[0]) { if folder.isEmpty { folder = tags[words[0]] ?? "" }; words.removeFirst() }
        if words.first == "be", words.count > 1, words[1] == "in" { words.replaceSubrange(0...1, with: ["bein"]) }
        words = tidy(words)
        if let i = words.firstIndex(of: "jazeera"), i > 0, words[i - 1] == "al" { words.replaceSubrange((i - 1)...i, with: ["aljazeera"]) }
        // Lists often leave out the second half of "beIN Movies 1 Premiere".
        if words.count == 3, words.contains("bein"), words.contains("movies"), let n = words.compactMap({ Int($0) }).first, (1...4).contains(n) {
            words.append(["premiere", "action", "drama", "family"][n - 1])
        }
        return (folder, words)
    }

    /// The channel's own logo, or nil when the collection has none under that name.
    func link(for name: String) -> String? {
        var (folder, words) = Self.split(name)
        let branded = Network.allCases.contains { $0.matches(words.joined(separator: " ")) }
        while !words.isEmpty {
            let key = Self.key(words)
            if !folder.isEmpty, let hit = books[folder]?[key] { return Self.address(hit) }
            // A one-word name such as "sports" says too little to look abroad.
            let search = words.count > 1 ? (folder.isEmpty ? places : Self.home) : Self.home
            for place in search { if let hit = books[place]?[key] { return Self.address(hit) } }
            // "Sky Sports Main Event PPV" still is Sky Sports Main Event.
            // A lone "Abu Dhabi Sports 1" is Abu Dhabi Sports.
            guard words.count > 3 && branded || words.count > 2 && words.last == "1" else { return nil }
            words.removeLast()
        }
        return nil
    }
    /// What to try for a channel, best first: its real logo, the subscription's picture, then the network's own logo.
    func links(for name: String, panel: String?) -> [String] {
        // beIN's own mark says "Sports", which would be wrong on its film channels.
        let network = Network.allCases.first { $0.matches(name) && ($0 != .bein || Network.words(name).contains { ["sport", "sports", "سبورت"].contains($0) }) }?.logo
        var seen = Set<String>()
        return [link(for: name), panel, network].compactMap { $0 }.filter { seen.insert($0).inserted }
    }
    static func address(_ file: String) -> String { source + file + ".png" }
}

extension Network {
    /// The network's own logo. The collection has none for OSN alone, so the loader cuts it from a channel's.
    var logo: String {
        switch self {
        case .bein: LogoBook.address("world-middle-east/bein-sports/bein-sports-mea")
        case .sky: LogoBook.address("united-kingdom/sky-sports-icon-uk")
        case .osn: LogoBook.address("united-arab-emirates/osn-tv-news-ae") + "#mark"
        }
    }
}
