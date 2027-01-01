import Foundation

/// How sharp a channel says it is. Names without a mark make no claim, so none is shown for them.
enum Quality: Int, Codable, Comparable, CaseIterable, Sendable {
    case uhd, fhd, hd, unmarked, sd
    private static let marks: [String: Quality] = ["4k": .uhd, "8k": .uhd, "2160p": .uhd, "uhd": .uhd, "fhd": .fhd, "1080": .fhd, "1080p": .fhd, "1080i": .fhd,
                                                   "hd": .hd, "720": .hd, "720p": .hd, "sd": .sd, "576p": .sd, "480p": .sd]
    /// Technical words that say nothing about which channel it is.
    private static let noise: Set<String> = ["hevc", "h265", "h264", "x265", "raw", "50fps", "60fps"]
    static func isMark(_ word: String) -> Bool { marks[word] != nil || noise.contains(word) }
    init(_ words: [String]) { self = words.compactMap { Self.marks[$0] }.min() ?? .unmarked }
    var title: String { switch self { case .uhd: "4K"; case .fhd: "FHD"; case .hd: "HD"; case .sd: "SD"; case .unmarked: "" } }
    static func < (a: Quality, b: Quality) -> Bool { a.rawValue < b.rawValue }
}

/// What a channel shows. The order is also the order of the page.
enum Genre: String, Codable, CaseIterable, Identifiable, Sendable {
    case sport, news, kids, films, docs, music, faith
    var id: String { rawValue }
}

/// The language or part of the world a channel is for.
enum Tongue: String, Codable, CaseIterable, Identifiable, Sendable {
    case arabic, kurdish, english, turkish, persian, french, german, spanish, italian, portuguese, indian
    var id: String { rawValue }
}

/// Works out type, language and quality from names, because panels send nothing better.
enum ChannelNames {
    /// Lowercase words only, so "AR|beIN-SPORTS.1ᴴᴰ" and "AR: beIN SPORTS 1 HD" read the same.
    static func words(_ text: String) -> [String] {
        var plain = text
        if text.unicodeScalars.contains(where: { small($0) }) {
            plain = ""
            var inside = false
            for s in text.unicodeScalars {
                if small(s) != inside { inside.toggle(); plain += " " }
                plain.unicodeScalars.append(s)
            }
            plain = plain.precomposedStringWithCompatibilityMapping
        }
        return foldForSearch(plain).split { !$0.isLetter && !$0.isNumber }.flatMap { part -> [String] in
            // "1HD" is a number and a mark.
            let word = String(part), digits = word.prefix { $0.isNumber }
            if !digits.isEmpty, ["hd", "fhd", "uhd", "sd"].contains(String(word.dropFirst(digits.count))) { return [String(digits), String(word.dropFirst(digits.count))] }
            return [word]
        }
    }
    /// Raised letters and digits such as ᴴᴰ and ⁴ᴷ.
    private static func small(_ s: Unicode.Scalar) -> Bool { (0x1D2C...0x1D6A).contains(s.value) || (0x2070...0x2079).contains(s.value) || [0xB2, 0xB3, 0xB9, 0x2B0, 0x2B3, 0x2E2].contains(s.value) }

    /// Lists often contain title rows such as "##### BEIN SPORTS #####" that can't be played.
    static func isDivider(_ name: String) -> Bool {
        let marks = Set("#*=-_•●★▬►◄~|┃▎✦"), text = name.filter { $0 != " " }
        return text.count > 4 && text.prefix(2).allSatisfy(marks.contains) && text.suffix(2).allSatisfy(marks.contains)
    }

    // MARK: Country

    private static let codes: [String: Tongue] = {
        let list: [(Tongue, String)] = [
            (.arabic, "ar ara arb arab arabic ksa uae qa qat kw kwt bhr omn eg egy iq irq iraq sy syr lb leb jo jor mar dz alg tn tun ly ye ps pal mena"),
            (.english, "en eng english uk gb us usa ca can au aus ie"), (.turkish, "tr tur turk"), (.french, "fr fra"), (.german, "de ger deu"),
            (.spanish, "es esp lat latam mx"), (.italian, "it ita"), (.portuguese, "pt por br bra"), (.kurdish, "ku kur kurd krd"), (.persian, "ir irn fa per"), (.indian, "in ind hindi pk")]
        return list.reduce(into: [:]) { out, row in row.1.split(separator: " ").forEach { out[String($0)] = row.0 } }
    }()
    /// Codes that are also everyday words need a sign after them.
    private static let ordinary: Set<String> = ["in", "it", "us", "es", "de", "can", "per", "ca", "ie", "por", "mar", "lat"]
    private static let tongueWords: [(String, Tongue)] = [
        ("arab", .arabic), ("عربي", .arabic), ("العربي", .arabic), ("عراقي", .arabic), ("العراقي", .arabic), ("سعودي", .arabic), ("السعودي", .arabic), ("مصري", .arabic), ("المصري", .arabic), ("خليجي", .arabic),
        ("saudi", .arabic), ("egypt", .arabic), ("iraq", .arabic), ("kurd", .kurdish), ("كردي", .kurdish), ("كرديه", .kurdish), ("الكردي", .kurdish), ("turk", .turkish), ("تركي", .turkish), ("التركي", .turkish),
        ("english", .english), ("انجليزي", .english), ("انكليزي", .english), ("الانجليزي", .english), ("الانكليزي", .english), ("بريطاني", .english), ("french", .french), ("france", .french), ("فرنسي", .french),
        ("german", .german), ("deutsch", .german), ("الماني", .german), ("spanish", .spanish), ("spain", .spanish), ("اسباني", .spanish), ("ital", .italian), ("ايطالي", .italian),
        ("persian", .persian), ("farsi", .persian), ("iran", .persian), ("فارسي", .persian), ("ايراني", .persian), ("india", .indian), ("hindi", .indian), ("هندي", .indian), ("portug", .portuguese), ("brazil", .portuguese)]

    /// The code a name opens with, such as "AR" in "AR: MBC 1", and how many characters it takes.
    static func code(_ name: String, loose: Bool) -> (word: String, length: Int)? {
        let lead = name.prefix { !$0.isLetter }.count
        guard lead < 4 else { return nil }
        let rest = name.dropFirst(lead), letters = rest.prefix { $0.isASCII && $0.isLetter }
        let word = letters.lowercased()
        guard (2...7).contains(letters.count), codes[word] != nil else { return nil }
        let after = rest.dropFirst(letters.count), gap = after.prefix { $0 == " " }.count
        guard let next = after.dropFirst(gap).first else { return loose ? (word, name.count) : nil }
        if ":|-–])›»/┃▎•".contains(next) {
            let signs = after.prefix { " :|-–])›»/┃▎•".contains($0) }.count
            return (word, lead + letters.count + signs)
        }
        guard gap > 0, letters.allSatisfy(\.isUppercase), loose || !ordinary.contains(word) else { return nil }
        return (word, lead + letters.count + gap)
    }
    static func tongue(code: String?) -> Tongue? { code.flatMap { codes[$0] } }
    static func tongue(words: [String]) -> Tongue? { words.lazy.compactMap { w in tongueWords.first { w.hasPrefix($0.0) }?.1 }.first }
    static func isArabicScript(_ text: String) -> Bool { text.unicodeScalars.contains { (0x0621...0x064A).contains($0.value) } }

    // MARK: Type

    /// "word" is the start of a word, "word." the whole of it, and two words stand next to each other.
    private static let genreWords: [(Genre, String)] = [
        (.docs, "documentar,docu.,doc.,national geographic,nat geo,natgeo,discovery,animal planet,history.,وثائقي,الوثائقي,وثاءقي,ناشيونال جيوغرافيك,ناشونال جيوغرافيك,ديسكفري,science."),
        (.kids, "kid,cartoon,spacetoon,toon,nick.,nickelodeon,nick jr,disney,baraem,jeem.,junior,baby.,boomerang,mbc 3,mbc3.,cn.,اطفال,الاطفال,للاطفال,كرتون,براعم,جيم.,سبيستون,طيور,ماجد.,ديزني,cbeebies"),
        (.sport, "sport,spor.,eurosport,skysport,beinsport,supersport,foxsport,tntsport,football,futbol,soccer,ssc.,ssc1.,ssc2.,ssc3.,thmanyah,thamanyah,ثمانيه,dazn,espn,alkass,al kass,kass.,الكاس.,ufc,wwe,nba.,nfl.,nhl.,formula,f1.,motogp,tennis,golf,fight,رياضي,رياضه,الرياضي,الرياضه,سبورت,كوره,الدوري.,دوري.,كاس العالم,world cup"),
        (.news, "news,cnn.,cnbc,bbc world,bbc arabic,jazeera,aljazeera,alarabiya,al arabiya,hadath,alhadath,euronews,france 24,rt arabic,bloomberg,اخبار,الاخبار,اخباري,الاخباري,نيوز,فرانس 24"),
        (.films, "movie,cinema,film,action,drama.,series.,افلام,الافلام,سينما,السينما,مسلسل,المسلسل,دراما,اكشن,osn.,ppv films,netflix,box office"),
        (.music, "music,rotana clip,hits.,radio,اغاني,الاغاني,موسيقي,الموسيقي,طرب.,كليب,راديو,mazzika,مزيكا"),
        (.faith, "quran,koran,makkah,madinah,sunnah,islam,relig,قران,القران,قرءان,مكه,السنه.,اسلامي,الاسلامي,ديني,الديني,الدينيه,christian,church"),
        (.sport, "bein.,بي ان,بين سبورت")]
    /// These only count when a channel's own name opens with them: "قنوات عربية" isn't a news section.
    private static let newsNames: Set<String> = ["العربيه", "الجزيره", "الحدث"]
    private static let tables: (whole: [String: Int], start: [String: Int], pair: [String: Int]) = {
        var out: (whole: [String: Int], start: [String: Int], pair: [String: Int]) = ([:], [:], [:])
        for (rank, row) in genreWords.enumerated() {
            for term in row.1.split(separator: ",").map(String.init) {
                if term.contains(" ") { out.pair[foldForSearch(term)] = rank } else if term.hasSuffix(".") { out.whole[foldForSearch(String(term.dropLast()))] = rank } else { out.start[foldForSearch(term)] = rank }
            }
        }
        return out
    }()
    static func genre(_ words: [String], isName: Bool) -> Genre? {
        var best = Int.max
        for (i, word) in words.enumerated() {
            if let r = tables.whole[word] { best = min(best, r) }
            if word.count >= 3 { for n in 3...max(3, min(word.count, 11)) { if let r = tables.start[String(word.prefix(n))] { best = min(best, r) } } }
            if i + 1 < words.count, let r = tables.pair[word + " " + words[i + 1]] { best = min(best, r) }
        }
        if best < Int.max { return genreWords[best].0 }
        return isName && words.first.map(newsNames.contains) == true ? .news : nil
    }
}

/// One channel as people think of it: its different qualities are together.
struct ChannelEntry: Identifiable, Hashable, Sendable {
    /// The best variant's number.
    let id: Int
    let title: String
    let genre: Genre?
    let tongue: Tongue?
    let categoryID: String
    /// Place in the subscription's own list.
    let place: Int
    /// Best quality first.
    var variants: [Variant]
    struct Variant: Identifiable, Hashable, Sendable {
        let channel: Channel
        let quality: Quality
        var id: Int { channel.id }
    }
    var best: Channel { variants[0].channel }
    var logo: String? { variants.lazy.compactMap(\.channel.logo).first }
    var hasArchive: Bool { variants.contains { $0.channel.hasArchive } }
    var qualities: [Quality] { variants.map(\.quality).reduce(into: []) { if $1 != .unmarked, !$0.contains($1) { $0.append($1) } } }
    func has(_ ids: Set<Int>) -> Bool { variants.contains { ids.contains($0.id) } }
}

struct ChannelFilter: Codable, Hashable, Sendable {
    enum Order: String, Codable, CaseIterable, Sendable { case mine, watched, name }
    var qualities = Set<Quality>()
    var tongues = Set<Tongue>()
    var genres = Set<Genre>()
    var archive = false
    var merge = true
    var order = Order.mine
    init() {}
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        qualities = (try? c.decodeIfPresent(Set<Quality>.self, forKey: .qualities)) ?? []
        tongues = (try? c.decodeIfPresent(Set<Tongue>.self, forKey: .tongues)) ?? []
        genres = (try? c.decodeIfPresent(Set<Genre>.self, forKey: .genres)) ?? []
        archive = (try? c.decodeIfPresent(Bool.self, forKey: .archive)) ?? false
        merge = (try? c.decodeIfPresent(Bool.self, forKey: .merge)) ?? true
        order = (try? c.decodeIfPresent(Order.self, forKey: .order)) ?? .mine
    }
    /// How many choices leave channels out.
    var count: Int { qualities.count + tongues.count + genres.count + (archive ? 1 : 0) }
}

/// Every playable channel, sorted into types.
struct ChannelBook: Sendable {
    private(set) var merged: [ChannelEntry] = []
    private(set) var single: [ChannelEntry] = []
    private(set) var categories: [MediaCategory] = []
    init() {}
    init(_ live: CatalogSnapshot<Channel>) {
        categories = live.categories
        struct Section { var code: String?, tongue: Tongue?, genre: Genre? }
        let sections = live.categories.reduce(into: [String: Section]()) { out, c in
            let words = ChannelNames.words(c.name), code = ChannelNames.code(c.name, loose: true)?.word
            out[c.id] = Section(code: code, tongue: ChannelNames.tongue(code: code) ?? ChannelNames.tongue(words: words), genre: ChannelNames.genre(words, isName: false))
        }
        var place: [String: Int] = [:]
        for (i, channel) in live.items.enumerated() where !ChannelNames.isDivider(channel.name) {
            let section = sections[channel.categoryID] ?? Section()
            let found = ChannelNames.code(channel.name, loose: false)
            let own = found.map { String(channel.name.dropFirst($0.length)) } ?? channel.name
            let words = ChannelNames.words(own), kept = words.filter { !Quality.isMark($0) }, quality = Quality(words)
            let tongue = ChannelNames.tongue(code: found?.word) ?? section.tongue ?? ChannelNames.tongue(words: words) ?? (ChannelNames.isArabicScript(own) ? .arabic : nil)
            let entry = ChannelEntry(id: channel.id, title: channel.name, genre: ChannelNames.genre(words, isName: true) ?? section.genre, tongue: tongue, categoryID: channel.categoryID, place: i,
                                     variants: [.init(channel: channel, quality: quality)])
            single.append(entry)
            // The same name in two countries is two channels.
            let key = kept.isEmpty ? "#\(channel.id)" : "\(found?.word ?? section.code ?? "")|\(kept.joined(separator: " "))"
            if let at = place[key] { merged[at].variants.append(entry.variants[0]) } else {
                place[key] = merged.count
                merged.append(ChannelEntry(id: channel.id, title: Self.title(own, fallback: channel.name), genre: entry.genre, tongue: tongue, categoryID: channel.categoryID, place: i, variants: entry.variants))
            }
        }
        for i in merged.indices where merged[i].variants.count > 1 {
            let e = merged[i], sorted = e.variants.enumerated().sorted { ($0.element.quality, $0.offset) < ($1.element.quality, $1.offset) }.map(\.element)
            merged[i] = ChannelEntry(id: sorted[0].id, title: e.title, genre: e.genre, tongue: e.tongue, categoryID: e.categoryID, place: e.place, variants: sorted)
        }
    }
    /// "beIN SPORTS 1" from "beIN SPORTS 1 | FHD".
    static func title(_ name: String, fallback: String) -> String {
        let parts = name.split(separator: " ").filter { part in
            let words = ChannelNames.words(String(part))
            return !(words.isEmpty || words.allSatisfy(Quality.isMark))
        }
        let text = parts.joined(separator: " ")
        return text.isEmpty ? fallback : text
    }

    func entry(for channel: Int) -> ChannelEntry? { merged.first { $0.variants.contains { $0.id == channel } } }

    func entries(_ filter: ChannelFilter, plays: [Int: Int] = [:]) -> [ChannelEntry] {
        var out = (filter.merge ? merged : single).compactMap { entry -> ChannelEntry? in
            if !filter.genres.isEmpty, !(entry.genre.map(filter.genres.contains) ?? false) { return nil }
            if !filter.tongues.isEmpty, !(entry.tongue.map(filter.tongues.contains) ?? false) { return nil }
            if filter.qualities.isEmpty, !filter.archive { return entry }
            let kept = entry.variants.filter { (filter.qualities.isEmpty || filter.qualities.contains($0.quality)) && (!filter.archive || $0.channel.hasArchive) }
            if kept.isEmpty { return nil }
            return ChannelEntry(id: kept[0].id, title: entry.title, genre: entry.genre, tongue: entry.tongue, categoryID: entry.categoryID, place: entry.place, variants: kept)
        }
        switch filter.order {
        case .mine: break
        case .name: out.sort { $0.title.compare($1.title, options: [.caseInsensitive, .numeric]) == .orderedAscending }
        case .watched:
            let count = Dictionary(uniqueKeysWithValues: out.map { e in (e.id, e.variants.reduce(0) { $0 + (plays[$1.id] ?? 0) }) })
            out.sort { (count[$1.id]!, $0.place) < (count[$0.id]!, $1.place) }
        }
        return out
    }
}
