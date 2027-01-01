import Foundation

/// Panels write names like "AR - Dune: Part Two (2024) [4K]". People want "Dune: Part Two".
enum Titles {
    static func clean(_ name: String) -> String {
        var text = name.replacingOccurrences(of: #"(?i)\s*\bdolby[ .-]?vision\b"#, with: "", options: .regularExpression)
        if let code = ChannelNames.code(text, loose: false), code.length < text.count { text = String(text.dropFirst(code.length)) }
        // Brackets that hold only a year, a quality or a language.
        text = text.replacingOccurrences(of: #"\s*[\(\[\{]([^\)\]\}]*)[\)\]\}]"#, with: "⟦$1⟧", options: .regularExpression)
        var out = ""
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "⟦"), let close = rest[open...].firstIndex(of: "⟧") {
            out += rest[..<open]
            let inside = String(rest[rest.index(after: open)..<close])
            if !isNoise(inside) { out += " (\(inside))" }
            rest = rest[rest.index(after: close)...]
        }
        out += rest
        var words = out.split(separator: " ").map(String.init)
        while words.count > 1, let last = words.last, isNoise(last) || ["-", "|", "–", ":"].contains(last) {
            // "Blade Runner 2049" and "1917" keep their numbers: a bare year goes only after a dash.
            if isYear(last), !(words.count > 2 && ["-", "|", "–"].contains(words[words.count - 2])) { break }
            words.removeLast()
        }
        let result = words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return result.isEmpty ? name : result
    }
    private static func isYear(_ s: String) -> Bool { s.count == 4 && (1900...2100).contains(Int(s) ?? 0) }
    private static let extras: Set<String> = ["multi", "sub", "subs", "subbed", "dub", "dubbed", "vip", "hdr", "hdr10", "dv", "bluray", "remux", "dovi", "hlg", "atmos", "10bit", "web", "dl", "webdl", "rip", "cam", "مترجم", "مدبلج", "المترجم", "مترجمه", "مدبلجه"]
    private static func isNoise(_ s: String) -> Bool {
        let words = ChannelNames.words(s)
        return !words.isEmpty && words.allSatisfy { Quality.isMark($0) || extras.contains($0) || isYear($0) || ChannelNames.tongue(code: $0) != nil && $0.count < 4 }
    }

    /// At most three types, in the reader's language when they are known.
    static func genres(_ text: String?, arabic: Bool) -> [String] {
        guard let text else { return [] }
        var out: [String] = []
        for part in text.split(whereSeparator: { ",/|;·•،".contains($0) }) {
            for name in part.replacingOccurrences(of: " and ", with: "&").split(separator: "&") {
                let plain = name.trimmingCharacters(in: .whitespaces)
                guard !plain.isEmpty else { continue }
                let shown = arabic ? table[foldForSearch(plain)] ?? plain : plain
                if !out.contains(shown) { out.append(shown) }
            }
        }
        return Array(out.prefix(3))
    }
    private static let table = ["action": "أكشن", "adventure": "مغامرة", "animation": "رسوم متحركة", "comedy": "كوميديا", "crime": "جريمة", "documentary": "وثائقي", "drama": "دراما", "family": "عائلي",
                                "fantasy": "فانتازيا", "history": "تاريخي", "horror": "رعب", "music": "موسيقي", "musical": "موسيقي", "mystery": "غموض", "romance": "رومانسي", "science fiction": "خيال علمي", "sci-fi": "خيال علمي",
                                "thriller": "إثارة", "war": "حرب", "politics": "سياسة", "western": "ويسترن", "kids": "أطفال", "reality": "واقع", "anime": "أنمي", "biography": "سيرة", "sport": "رياضة", "soap": "دراما", "tv movie": "فيلم تلفزيوني"]

    static func isAnime(_ category: String) -> Bool { ChannelNames.words(category).contains { ["anime", "animes", "انمي", "الانمي", "انيمي", "الانيمي", "manga"].contains($0) } }

    /// A larger version of a picture from the movie database most panels link to. Anything else stays as it is.
    static func sharper(_ link: String?, wide: Bool) -> String? {
        guard let link, link.contains("tmdb.org/t/p/"), let start = link.range(of: "/t/p/")?.upperBound, let end = link[start...].firstIndex(of: "/") else { return link }
        return link.replacingCharacters(in: start..<end, with: wide ? "w1280" : "w780")
    }
}
