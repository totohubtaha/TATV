import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { failures += 1 } }

let p1 = XtreamClient.parse(address: "http://host.tv:8080/get.php?username=ab&password=c%26d&type=m3u_plus")
check(p1?.base == "http://host.tv:8080" && p1?.username == "ab" && p1?.password == "c&d", "full playlist link")
check(XtreamClient.parse(address: " host.tv:8080/ ")?.base == "http://host.tv:8080", "bare host")
check(XtreamClient.parse(address: "https://host.tv/c/")?.base == "https://host.tv/c", "https with folder")
check(XtreamClient.parse(address: "") == nil, "empty address")
check(XtreamClient.catchupStamp("2026-01-31 20:30:00") == "2026-01-31:20-30", "catch-up stamp")
check(foldForSearch("أفلام مُشاهدة") == foldForSearch("افلام مشاهده"), "arabic folding")

let good = XtreamClient(account: Account(name: "t", base: "http://127.0.0.1:8099", username: "demo", password: "p@ss/1"))
let info = try await good.login()
check(info.isActive && info.maxConnections == 2 && info.expires != nil, "login")
var bad = good.account; bad.password = "x"
do { _ = try await XtreamClient(account: bad).login(); check(false, "wrong password") } catch { check(error as? XtreamError == .badLogin, "wrong password") }
bad.base = "http://127.0.0.1:1"
do { _ = try await XtreamClient(account: bad).login(); check(false, "server down") } catch { check(error as? XtreamError == .offline, "server down") }

let live = CatalogSnapshot<Channel>(categories: try await good.data("get_live_categories"), items: try await good.data("get_live_streams"))
let movies = CatalogSnapshot<Movie>(categories: try await good.data("get_vod_categories"), items: try await good.data("get_vod_streams"))
let shows = CatalogSnapshot<Show>(categories: try await good.data("get_series_categories"), items: try await good.data("get_series"))
check(live.items.count == 40 && live.categories.count == 4 && live.byCategory["1"]?.count == 10, "live catalogue")
check(movies.items.count == 48 && movies.byID[501]?.ext == "mkv", "movie catalogue")
check(shows.items.count == 12 && shows.categories.count == 3, "series catalogue")
check(movies.search("crystal").first?.name == "Crystal Night" && !movies.search("مدينه الضوء").isEmpty, "search")
let detail = try await good.showInfo(900)
check(detail.seasons.map(\.id) == [1, 2] && detail.seasons[0].episodes.map(\.number) == [1, 2, 3], "seasons sorted")
let movie = try await good.movieInfo(500)
check(movie.year == "2026" && movie.backdrop != nil && movie.duration == 24, "movie details")
let guide = try await good.fullEPG(3)
check(guide.count == 6 && guide[0].hasArchive && guide[0].title.hasPrefix("برنامج"), "guide")

let liveItem = PlayItem(kind: .live, streamID: 3, title: "x")
let s = good.sources(for: liveItem)
check(s.map(\.engine) == [.apple, .vlc, .vlc] && s[0].url.absoluteString == "http://127.0.0.1:8099/live/demo/p%40ss%2F1/3.m3u8", "live sources escaped")
check(good.sources(for: liveItem, formats: ["ts"]).map(\.engine) == [.vlc], "ts-only account")
check(good.sources(for: PlayItem(kind: .movie, streamID: 1, title: "x", ext: "mkv")).map(\.engine) == [.vlc], "mkv goes to VLC")
check(good.sources(for: PlayItem(kind: .movie, streamID: 1, title: "x", ext: "mp4"), preferVLC: true).map(\.engine) == [.vlc, .apple], "VLC preference")
for source in [s[0], s[1], good.sources(for: PlayItem(kind: .catchup, streamID: 3, title: "x", catchupStart: guide[0].serverStart, catchupMinutes: 60))[0]] {
    let (_, r) = try await URLSession.shared.data(from: source.url)
    check((r as? HTTPURLResponse)?.statusCode == 200, "reachable \(source.url.pathExtension) \(source.url.pathComponents[1])")
}
check({ let h = movies.hiding(["2"]); return h.items.count == 36 && h.byID[501] == nil && h.categories.count == 3 && h.search("ليل الكريستال").isEmpty }(), "hidden sections leave lists and search")
check({ let d = Data((0..<1003).map { UInt8($0 % 251) }); let p = PackedFile.transform(d); return p != d && PackedFile.transform(p) == d }(), "packed file round trip")
// Watch rooms
var wire = MQTT.publish("a/b", Data(repeating: 7, count: 300)) + Data([0x20, 2, 0, 0]) + Data([0x90, 3, 0, 1, 0])
let tail = wire.suffix(3); wire.removeLast(3)
let first = MQTT.parse(&wire)
check(first == [.message(topic: "a/b", body: Data(repeating: 7, count: 300)), .connected(true)] && wire.count == 2, "relay packets, one cut short")
wire.append(tail)
check(MQTT.parse(&wire) == [.subscribed(true)] && wire.isEmpty, "cut packet completes")
var junk = Data([0x30, 0xFF, 0xFF, 0xFF, 0xFF, 0x01]); check(MQTT.parse(&junk) == nil, "malformed packet refused")
let code = RoomCode.random()
check(RoomCode.clean("تعال! الكود: \(RoomCode.pretty(code).lowercased())") == code && RoomCode.clean("ABCD-EFGH") == nil, "room code in an invitation")
check(RoomMatch.find("crystal  NIGHT", id: 1, sameProvider: false, in: movies)?.id == 500 && RoomMatch.find("x", id: 501, sameProvider: true, in: movies)?.id == 501 && RoomMatch.find("nope", id: 501, sameProvider: false, in: movies) == nil, "title matching")
// Recording
let master = HLSPlaylist("#EXTM3U\n#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=9,BANDWIDTH=100\nlow.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=900\nhigh.m3u8\n", base: URL(string: "http://h/a/b.m3u8?t=1")!)
check(master?.variant?.absoluteString == "http://h/a/high.m3u8", "best quality chosen")
check(HLSPlaylist("#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI=\"k\"\n#EXTINF:4,\ns.ts", base: URL(string: "http://h/")!)?.unsupported == true && HLSPlaylist("<html>", base: URL(string: "http://h/")!) == nil, "encrypted and wrong lists refused")
func record(_ id: Int, _ seconds: Double) async throws -> CaptureFile {
    let file = try CaptureFile(url: URL(fileURLWithPath: "rec\(id).ts"))
    let job = Task { try await LiveCapture(sources: good.sources(for: PlayItem(kind: .live, streamID: id, title: "x")).map(\.url), file: file).run() }
    try await Task.sleep(nanoseconds: UInt64(seconds * 1e9)); job.cancel(); _ = await job.result
    return file
}
async let rolling = record(2, 30); async let dropping = record(4, 30)
let (r2, r4) = try await (rolling, dropping)
print("recorded \(r2.seconds)s \(r2.bytes) and \(r4.seconds)s \(r4.bytes)")
check(r2.seconds > 25 && r2.seconds < 45, "records a moving playlist"); check(r4.seconds > 18 && r4.seconds < 32, "records a stream that drops")
check(r2.byte(secondsBack: 10) > 0 && r2.byte(secondsBack: 10) % 188 == 0 && r2.byte(secondsBack: 999) == 0, "joins a few seconds back")
// Large catalogue
let many = try JSONSerialization.data(withJSONObject: (1...60000).map { ["stream_id": $0, "name": "Movie Title \($0)", "category_id": "\($0 % 90)", "stream_icon": "http://x/\($0).jpg"] as [String: Any] })
let t0 = Date(); let big = CatalogSnapshot<Movie>(categories: Data("[]".utf8), items: many); let t1 = Date()
_ = big.search("title 59999"); print("60k movies: parse \(t1.timeIntervalSince(t0))s, search \(Date().timeIntervalSince(t1))s")
check(big.items.count == 60000, "large catalogue")
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
