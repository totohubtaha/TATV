import Foundation

/// Well-known broadcasters that get their own section when the subscription carries them.
enum Network: String, CaseIterable, Identifiable, Sendable {
    case bein, osn, sky
    var id: String { rawValue }
    var title: String { switch self { case .bein: "beIN"; case .osn: "OSN"; case .sky: "Sky Sports" } }

    /// Lowercase words only, so "AR|beIN-SPORTS.1" and "AR: beIN SPORTS 1" read the same.
    static func words(_ text: String) -> [String] {
        foldForSearch(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
    /// The position just after the network's name, or nil when it isn't named.
    private func end(in w: [String]) -> Int? {
        for i in w.indices {
            let next = i + 1 < w.count ? w[i + 1] : ""
            switch self {
            case .bein:
                if w[i].hasPrefix("bein"), !w[i].hasPrefix("being") { return i + 1 }
                if w[i] == "be", next == "in", i + 2 < w.count, w[i + 2].hasPrefix("sport") { return i + 2 }
                if w[i] == "بي", next == "ان" { return i + 2 }
                if w[i] == "بين", next.hasPrefix("سبورت") { return i + 1 }
            case .osn:
                if w[i].hasPrefix("osn"), !w[i].hasPrefix("osna") { return i + 1 }
                if w[i] == "او", next == "اس", i + 2 < w.count, w[i + 2] == "ان" { return i + 3 }
            case .sky:
                if w[i].hasPrefix("skysport") { return i + 1 }
                if w[i] == "sky", next.hasPrefix("sport") || next == "sp" { return i + 2 }
                if w[i] == "سكاي", next.hasPrefix("سبورت") { return i + 2 }
            }
        }
        return nil
    }
    func matches(_ text: String) -> Bool { end(in: Self.words(text)) != nil }

    /// Every channel of each network, numbered channels in order and the best quality first.
    static func sections(_ live: CatalogSnapshot<Channel>) -> [Network: [Channel]] {
        // A section named after exactly one network covers channels listed only as "Sports 1".
        var byCategory: [String: Network] = [:]
        for c in live.categories {
            let found = allCases.filter { $0.matches(c.name) }
            if found.count == 1 { byCategory[c.id] = found[0] }
        }
        var out: [Network: [(channel: Channel, tail: String, quality: Quality)]] = [:]
        for channel in live.items where !isDivider(channel.name) {
            let w = words(channel.name)
            var network = byCategory[channel.categoryID], start = 0
            for n in allCases { if let e = n.end(in: w) { network = n; start = e; break } }
            guard let network else { continue }
            let quality = Quality(w)
            let tail = w[start...].filter { !Quality.names.contains($0) }.joined(separator: " ")
            out[network, default: []].append((channel, tail, quality))
        }
        return out.mapValues { list in
            list.sorted { a, b in
                // Sport comes first on networks that also carry films and news.
                let sport = (a.tail.hasPrefix("sport") || a.tail.hasPrefix("سبورت"), b.tail.hasPrefix("sport") || b.tail.hasPrefix("سبورت"))
                if sport.0 != sport.1 { return sport.0 }
                let order = a.tail.compare(b.tail, options: .numeric)
                if order != .orderedSame { return order == .orderedAscending }
                return a.quality == b.quality ? a.channel.number < b.channel.number : a.quality < b.quality
            }.map(\.channel)
        }
    }
    /// Lists often contain title rows such as "##### BEIN SPORTS #####" that can't be played.
    static func isDivider(_ name: String) -> Bool {
        let marks = Set("#*=-_•●★▬►◄~")
        return name.trimmingCharacters(in: .whitespaces).prefix(2).allSatisfy(marks.contains)
    }
    /// Channel logos to try for the network itself, the most used first.
    static func logos(_ channels: [Channel]) -> [String] {
        var count: [String: Int] = [:], order: [String] = []
        for logo in channels.compactMap(\.logo) { if count[logo] == nil { order.append(logo) }; count[logo, default: 0] += 1 }
        return Array(order.enumerated().sorted { (count[$0.element]!, -$0.offset) > (count[$1.element]!, -$1.offset) }.map(\.element).prefix(4))
    }
}

enum Quality: Int, Comparable, CaseIterable, Sendable {
    case uhd, fhd, hd, standard
    static let names: Set<String> = ["8k", "4k", "uhd", "fhd", "1080", "1080p", "hd", "720", "720p", "sd", "hevc", "h265", "raw"]
    init(_ words: [String]) {
        if words.contains(where: ["4k", "8k", "uhd"].contains) { self = .uhd } else if words.contains(where: ["fhd", "1080", "1080p"].contains) { self = .fhd }
        else if words.contains(where: ["hd", "720", "720p"].contains) { self = .hd } else { self = .standard }
    }
    var title: String { switch self { case .uhd: "4K"; case .fhd: "FHD"; case .hd: "HD"; case .standard: "SD" } }
    static func < (a: Quality, b: Quality) -> Bool { a.rawValue < b.rawValue }
}
