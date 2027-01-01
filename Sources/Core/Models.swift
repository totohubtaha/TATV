import Foundation

/// Xtream panels are inconsistent about types: the same field can be a string, a number or null.
enum J {
    static func str(_ v: Any?) -> String {
        if let s = v as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = v as? NSNumber { return n.stringValue }
        if let i = v as? Int { return String(i) }
        if let d = v as? Double { return String(d) }
        return ""
    }
    static func dbl(_ v: Any?) -> Double {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s.trimmingCharacters(in: .whitespaces)) ?? 0 }
        return 0
    }
    static func int(_ v: Any?) -> Int {
        let d = dbl(v)
        return d.isFinite && abs(d) < 9e15 ? Int(d) : 0
    }
    static func opt(_ v: Any?) -> String? {
        let s = str(v)
        return s.isEmpty || s == "null" ? nil : s
    }
    static func firstURL(_ v: Any?) -> String? {
        if let list = v as? [Any] { return list.lazy.compactMap { opt($0) }.first }
        return opt(v)
    }
    static func rows(_ data: Data) -> [[String: Any]] {
        let any = try? JSONSerialization.jsonObject(with: data)
        if let list = any as? [[String: Any]] { return list }
        if let list = any as? [Any] { return list.compactMap { $0 as? [String: Any] } }
        if let dict = any as? [String: Any] { return dict.values.compactMap { $0 as? [String: Any] } }
        return []
    }
}

struct Account: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var base: String
    var username: String
    var password: String
}

struct AccountInfo: Codable, Hashable, Sendable {
    var status: String
    var expires: Date?
    var maxConnections: Int
    var activeConnections: Int
    var formats: [String]

    /// Returns nil when the panel did not accept the login.
    init?(json: [String: Any]) {
        guard let user = json["user_info"] as? [String: Any] else { return nil }
        if user["auth"] != nil, J.int(user["auth"]) == 0 { return nil }
        status = J.opt(user["status"]) ?? "Active"
        let exp = J.dbl(user["exp_date"])
        expires = exp > 0 ? Date(timeIntervalSince1970: exp) : nil
        maxConnections = J.int(user["max_connections"])
        activeConnections = J.int(user["active_cons"])
        formats = (user["allowed_output_formats"] as? [Any])?.map { J.str($0) } ?? []
    }
    var isActive: Bool { status.lowercased() == "active" || status.lowercased() == "trial" }
}

struct MediaCategory: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
}

protocol CatalogItem: Identifiable, Hashable, Sendable where ID == Int {
    var id: Int { get }
    var name: String { get }
    var categoryID: String { get }
    var searchKey: String { get }
    init?(json: [String: Any])
}

func foldForSearch(_ s: String) -> String {
    var out = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    for (a, b) in [("أ", "ا"), ("إ", "ا"), ("آ", "ا"), ("ة", "ه"), ("ى", "ي")] {
        out = out.replacingOccurrences(of: a, with: b)
    }
    // Short vowels and tatweel, which Foundation does not strip on every platform.
    out.unicodeScalars.removeAll { (0x064B...0x0652).contains($0.value) || $0.value == 0x0670 || $0.value == 0x0640 }
    return out
}

struct Channel: CatalogItem {
    let id: Int
    let name: String
    let logo: String?
    let categoryID: String
    let number: Int
    let hasArchive: Bool
    let searchKey: String

    init?(json: [String: Any]) {
        id = J.int(json["stream_id"])
        name = J.str(json["name"])
        guard id != 0, !name.isEmpty else { return nil }
        logo = J.opt(json["stream_icon"])
        categoryID = J.str(json["category_id"])
        number = J.int(json["num"])
        hasArchive = J.int(json["tv_archive"]) == 1
        searchKey = foldForSearch(name)
    }
}

struct Movie: CatalogItem {
    let id: Int
    let name: String
    let poster: String?
    let categoryID: String
    let rating: Double
    let added: Double
    let ext: String
    let searchKey: String

    init?(json: [String: Any]) {
        id = J.int(json["stream_id"])
        name = J.str(json["name"])
        guard id != 0, !name.isEmpty else { return nil }
        poster = J.opt(json["stream_icon"])
        categoryID = J.str(json["category_id"])
        rating = J.dbl(json["rating"])
        added = J.dbl(json["added"])
        ext = J.opt(json["container_extension"]) ?? "mp4"
        searchKey = foldForSearch(name)
    }
}

struct Show: CatalogItem {
    let id: Int
    let name: String
    let poster: String?
    let backdrop: String?
    let plot: String?
    let genre: String?
    let categoryID: String
    let rating: Double
    let added: Double
    let searchKey: String

    init?(json: [String: Any]) {
        id = J.int(json["series_id"])
        name = J.str(json["name"])
        guard id != 0, !name.isEmpty else { return nil }
        poster = J.opt(json["cover"])
        backdrop = J.firstURL(json["backdrop_path"])
        plot = J.opt(json["plot"])
        genre = J.opt(json["genre"])
        categoryID = J.str(json["category_id"])
        rating = J.dbl(json["rating"])
        added = J.dbl(json["last_modified"])
        searchKey = foldForSearch(name)
    }
}

struct MovieInfo: Sendable {
    var plot: String?
    var genre: String?
    var cast: String?
    var director: String?
    var year: String?
    var duration: Double
    var backdrop: String?
    var ext: String?
    var video: VideoFacts

    init(json: [String: Any]) {
        let info = json["info"] as? [String: Any] ?? [:]
        let data = json["movie_data"] as? [String: Any] ?? [:]
        plot = J.opt(info["plot"]) ?? J.opt(info["description"])
        genre = J.opt(info["genre"])
        cast = J.opt(info["cast"]) ?? J.opt(info["actors"])
        director = J.opt(info["director"])
        year = (J.opt(info["releasedate"]) ?? J.opt(info["release_date"])).map { String($0.prefix(4)) }
        duration = J.dbl(info["duration_secs"])
        backdrop = J.firstURL(info["backdrop_path"])
        ext = J.opt(data["container_extension"])
        video = VideoFacts(info: info)
    }
}

struct Episode: Identifiable, Hashable, Sendable {
    let id: Int
    let season: Int
    let number: Int
    let title: String
    let plot: String?
    let image: String?
    let duration: Double
    let ext: String
    var video = VideoFacts()
}

struct SeasonGroup: Identifiable, Hashable, Sendable {
    let id: Int
    let episodes: [Episode]
}

struct ShowInfo: Sendable {
    var plot: String?
    var cast: String?
    var genre: String?
    var year: String?
    var backdrop: String?
    var seasons: [SeasonGroup]

    init(json: [String: Any]) {
        let info = json["info"] as? [String: Any] ?? [:]
        plot = J.opt(info["plot"])
        cast = J.opt(info["cast"])
        genre = J.opt(info["genre"])
        year = (J.opt(info["releaseDate"]) ?? J.opt(info["release_date"])).map { String($0.prefix(4)) }
        backdrop = J.firstURL(info["backdrop_path"])

        // "episodes" is a dictionary keyed by season on most panels and an array of arrays on some.
        var raw: [(Int, [String: Any])] = []
        if let dict = json["episodes"] as? [String: Any] {
            for (key, value) in dict {
                for case let row as [String: Any] in (value as? [Any] ?? []) { raw.append((Int(key) ?? 0, row)) }
            }
        } else if let list = json["episodes"] as? [Any] {
            for (index, value) in list.enumerated() {
                if let rows = value as? [Any] {
                    for case let row as [String: Any] in rows { raw.append((index + 1, row)) }
                } else if let row = value as? [String: Any] {
                    raw.append((1, row))
                }
            }
        }
        let episodes: [Episode] = raw.compactMap { fallbackSeason, row in
            let id = J.int(row["id"])
            guard id != 0 else { return nil }
            let extra = row["info"] as? [String: Any] ?? [:]
            let number = J.int(row["episode_num"])
            return Episode(
                id: id,
                season: J.opt(row["season"]) != nil ? J.int(row["season"]) : fallbackSeason,
                number: number,
                title: J.opt(row["title"]) ?? "E\(number)",
                plot: J.opt(extra["plot"]),
                image: J.opt(extra["movie_image"]),
                duration: J.dbl(extra["duration_secs"]),
                ext: J.opt(row["container_extension"]) ?? "mp4",
                video: VideoFacts(info: extra))
        }
        seasons = Dictionary(grouping: episodes, by: \.season)
            .map { SeasonGroup(id: $0.key, episodes: $0.value.sorted { $0.number < $1.number }) }
            .sorted { $0.id < $1.id }
    }
}

struct EPGEntry: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let text: String
    let start: Date
    let end: Date
    /// Start in the panel's own time zone, which is what the catch-up URL expects.
    let serverStart: String
    let hasArchive: Bool

    init?(json: [String: Any]) {
        let begin = J.dbl(json["start_timestamp"]), finish = J.dbl(json["stop_timestamp"])
        guard begin > 0, finish > begin else { return nil }
        start = Date(timeIntervalSince1970: begin)
        end = Date(timeIntervalSince1970: finish)
        title = Self.decode(J.str(json["title"]))
        text = Self.decode(J.str(json["description"]))
        serverStart = J.str(json["start"])
        hasArchive = J.int(json["has_archive"]) == 1
        id = "\(J.str(json["id"]))-\(Int(begin))"
    }
    static func decode(_ s: String) -> String {
        guard !s.isEmpty, let data = Data(base64Encoded: s), let text = String(data: data, encoding: .utf8) else { return s }
        return text
    }
    func progress(at now: Date) -> Double {
        min(max(now.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1)
    }
}

/// Everything the player needs to start something. It never holds credentials, so it is safe to save in history.
struct PlayItem: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case live, movie, episode, catchup }
    var kind: Kind
    var streamID: Int
    var title: String
    var subtitle: String = ""
    var artwork: String?
    var ext: String = ""
    var showID: Int?
    var season: Int?
    var number: Int?
    var catchupStart: String?
    var catchupMinutes: Int?

    var id: String { "\(kind.rawValue)-\(streamID)-\(catchupStart ?? "")" }
    var isLive: Bool { kind == .live }
}

struct HistoryEntry: Codable, Hashable, Identifiable, Sendable {
    var item: PlayItem
    var position: Double
    var duration: Double
    var date: Date
    var id: String { item.id }
    var progress: Double { duration > 0 ? min(max(position / duration, 0), 1) : 0 }
    var isFinished: Bool { duration > 0 && progress > 0.94 }
}
