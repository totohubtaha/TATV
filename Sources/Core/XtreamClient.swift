import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum XtreamError: Error, Equatable {
    case badAddress, badLogin, inactive(String), server(Int), notAPanel, offline
}

enum EngineKind: String, Sendable { case apple, vlc }

struct PlaySource: Hashable, Sendable {
    let url: URL
    let engine: EngineKind
}

struct XtreamClient: Sendable {
    let account: Account
    static let userAgent = "TATV/1.0 (iOS)"

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 240
        c.httpAdditionalHeaders = ["User-Agent": userAgent]
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    // MARK: Address parsing

    /// Accepts "host:port", "http://host:port/" or a complete get.php / player_api.php link.
    static func parse(address: String) -> (base: String, username: String?, password: String?)? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") { text = "http://" + text }
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              let host = parts.host, !host.isEmpty else { return nil }
        var path = parts.path
        for file in ["get.php", "player_api.php", "xmltv.php", "panel_api.php"] where path.hasSuffix(file) {
            path = String(path.dropLast(file.count))
        }
        while path.hasSuffix("/") { path.removeLast() }
        let base = scheme + "://" + host + (parts.port.map { ":\($0)" } ?? "") + path
        func query(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        return (base, query("username"), query("password"))
    }

    private static let allowed: CharacterSet = {
        var set = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        set.insert(charactersIn: "-._~")
        return set
    }()
    static func escape(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s }

    // MARK: API

    func data(_ action: String?, _ params: [String: String] = [:]) async throws -> Data {
        var query = "username=\(Self.escape(account.username))&password=\(Self.escape(account.password))"
        if let action { query += "&action=\(action)" }
        for (k, v) in params.sorted(by: { $0.key < $1.key }) { query += "&\(k)=\(Self.escape(v))" }
        guard let url = URL(string: account.base + "/player_api.php?" + query) else { throw XtreamError.badAddress }
        do {
            let (data, response) = try await Self.session.data(from: url)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 200
            if code == 401 || code == 403 { throw XtreamError.badLogin }
            guard (200..<300).contains(code) else { throw XtreamError.server(code) }
            return data
        } catch let error as XtreamError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw XtreamError.offline
        }
    }

    private func object(_ action: String?, _ params: [String: String] = [:]) async throws -> [String: Any] {
        let raw = try await data(action, params)
        guard let dict = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else { throw XtreamError.notAPanel }
        return dict
    }

    func login() async throws -> AccountInfo {
        let json = try await object(nil)
        guard json["user_info"] != nil else { throw XtreamError.notAPanel }
        guard let info = AccountInfo(json: json) else { throw XtreamError.badLogin }
        guard info.isActive else { throw XtreamError.inactive(info.status) }
        return info
    }
    func movieInfo(_ id: Int) async throws -> MovieInfo {
        MovieInfo(json: try await object("get_vod_info", ["vod_id": String(id)]))
    }
    func showInfo(_ id: Int) async throws -> ShowInfo {
        ShowInfo(json: try await object("get_series_info", ["series_id": String(id)]))
    }
    func shortEPG(_ id: Int, limit: Int = 4) async throws -> [EPGEntry] {
        Self.epg(try await object("get_short_epg", ["stream_id": String(id), "limit": String(limit)]))
    }
    func fullEPG(_ id: Int) async throws -> [EPGEntry] {
        Self.epg(try await object("get_simple_data_table", ["stream_id": String(id)]))
    }
    private static func epg(_ json: [String: Any]) -> [EPGEntry] {
        (json["epg_listings"] as? [Any] ?? [])
            .compactMap { ($0 as? [String: Any]).flatMap(EPGEntry.init(json:)) }
            .sorted { $0.start < $1.start }
    }

    // MARK: Stream addresses

    /// Sources in the order they should be tried.
    func sources(for item: PlayItem, formats: [String] = [], preferVLC: Bool = false) -> [PlaySource] {
        let user = Self.escape(account.username), pass = Self.escape(account.password)
        func make(_ path: String, _ engine: EngineKind) -> PlaySource? {
            URL(string: account.base + "/" + path).map { PlaySource(url: $0, engine: engine) }
        }
        var list: [PlaySource?]
        switch item.kind {
        case .live:
            let stem = "live/\(user)/\(pass)/\(item.streamID)"
            let hls = formats.isEmpty || formats.contains("m3u8")
            list = [hls ? make(stem + ".m3u8", .apple) : nil, make(stem + ".ts", .vlc), hls ? make(stem + ".m3u8", .vlc) : nil]
        case .movie, .episode:
            let folder = item.kind == .movie ? "movie" : "series"
            let ext = item.ext.isEmpty ? "mp4" : item.ext
            let path = "\(folder)/\(user)/\(pass)/\(item.streamID).\(Self.escape(ext))"
            let native = ["mp4", "m4v", "mov", "m3u8"].contains(ext.lowercased())
            list = [native ? make(path, .apple) : nil, make(path, .vlc)]
        case .catchup:
            let start = Self.catchupStamp(item.catchupStart ?? "")
            let stem = "timeshift/\(user)/\(pass)/\(item.catchupMinutes ?? 60)/\(start)/\(item.streamID)"
            list = [make(stem + ".m3u8", .apple), make(stem + ".ts", .vlc)]
        }
        let found = list.compactMap { $0 }
        return preferVLC ? found.filter { $0.engine == .vlc } + found.filter { $0.engine == .apple } : found
    }

    /// "2026-01-31 20:30:00" becomes "2026-01-31:20-30".
    static func catchupStamp(_ s: String) -> String {
        let parts = s.split(separator: " ")
        guard parts.count == 2 else { return escape(s) }
        return parts[0] + ":" + parts[1].split(separator: ":").prefix(2).joined(separator: "-")
    }
}

/// An immutable, indexed copy of one catalogue. Built away from the main thread.
struct CatalogSnapshot<T: CatalogItem>: Sendable {
    var categories: [MediaCategory] = []
    var items: [T] = []
    var byCategory: [String: [T]] = [:]
    var byID: [Int: T] = [:]

    init() {}
    init(categories catData: Data, items itemData: Data) {
        var seen = Set<Int>()
        items = J.rows(itemData).compactMap { T(json: $0) }.filter { seen.insert($0.id).inserted }
        byCategory = Dictionary(grouping: items, by: \.categoryID)
        byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var seenCategories = Set<String>()
        categories = J.rows(catData).compactMap { row in
            guard let id = J.opt(row["category_id"]), let name = J.opt(row["category_name"]),
                  byCategory[id] != nil, seenCategories.insert(id).inserted else { return nil }
            return MediaCategory(id: id, name: name)
        }
    }
    func hiding(_ hidden: Set<String>) -> CatalogSnapshot<T> {
        guard !hidden.isEmpty else { return self }
        var out = CatalogSnapshot<T>()
        out.categories = categories.filter { !hidden.contains($0.id) }
        out.items = items.filter { !hidden.contains($0.categoryID) }
        out.byCategory = byCategory.filter { !hidden.contains($0.key) }
        out.byID = byID.filter { !hidden.contains($0.value.categoryID) }
        return out
    }
    func search(_ text: String, limit: Int = 60) -> [T] {
        let words = foldForSearch(text).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        var prefix: [T] = [], rest: [T] = []
        for item in items where words.allSatisfy({ item.searchKey.contains($0) }) {
            if item.searchKey.hasPrefix(words[0]) { prefix.append(item) } else if rest.count < limit { rest.append(item) }
            if prefix.count >= limit { break }
        }
        return Array((prefix + rest).prefix(limit))
    }
}
