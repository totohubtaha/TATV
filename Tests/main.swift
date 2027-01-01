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
check(live.items.count == 65 && live.categories.count == 7 && live.byCategory["1"]?.count == 10, "live catalogue")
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
// Channels by type, language and quality
func genre(_ n: String) -> Genre? { ChannelNames.genre(ChannelNames.words(n), isName: true) }
for (name, want) in [("beIN SPORTS 1", Genre.sport), ("beIN Movies 2", .films), ("beIN 4", .sport), ("Al Jazeera Documentary", .docs), ("Al Jazeera English", .news), ("العربية الحدث", .news), ("MBC 3", .kids), ("سبيستون", .kids), ("القرآن الكريم", .faith), ("روتانا كليب", .music), ("Eurosport 2", .sport), ("National Geographic", .docs), ("ثمانية 1", .sport), ("الرياضية", .sport)] {
    check(genre(name) == want, "type of \(name): \(genre(name)?.rawValue ?? "none")")
}
for name in ["MBC 1", "الرياض", "Transport TV", "قنوات عربية", "Being Human", "TRT 1", "Discover Iraq"] { check(genre(name) == nil, "no type for \(name): \(genre(name)?.rawValue ?? "none")") }
check(ChannelNames.words("beIN SPORTS 1ᴴᴰ ⁴ᴷ") == ["bein", "sports", "1", "hd", "4k"] && Quality(ChannelNames.words("X 1FHD")) == .fhd && Quality(["x"]) == .unmarked, "quality marks: \(ChannelNames.words("beIN SPORTS 1ᴴᴰ ⁴ᴷ"))")
check(ChannelNames.code("AR: MBC 1", loose: false)?.word == "ar" && ChannelNames.code("|KSA| Sport", loose: false)?.word == "ksa" && ChannelNames.code("IT Crowd", loose: false) == nil && ChannelNames.code("Arena 1", loose: false) == nil && ChannelNames.code("Us Weekly", loose: false) == nil, "country codes")
let book = ChannelBook(live)
let bein2 = book.merged.first { $0.title == "beIN SPORTS 2" }
check(bein2?.qualities == [.uhd, .fhd, .hd] && bein2?.id == 106 && bein2?.tongue == .arabic && bein2?.genre == .sport && !book.single.contains { $0.title.hasPrefix("#") }, "qualities of one channel are together: \(String(describing: bein2?.title)) \(bein2?.id ?? 0)")
check(book.merged.first { $0.title == "MBC 1" }?.genre == nil && book.merged.first { $0.title == "الجزيرة" }?.genre == .news && book.merged.first { $0.title == "Sky News" }?.genre == .news && book.merged.first { $0.title == "Sky News" }?.tongue == .english, "types beyond the section")
check(book.merged.reduce(0) { $0 + $1.variants.count } == 64 && book.single.count == 64, "no channel is lost")
var sift = ChannelFilter(); sift.genres = [.sport]; sift.tongues = [.arabic]; sift.qualities = [.fhd]
let sifted = book.entries(sift)
check(!sifted.isEmpty && sifted.allSatisfy { $0.genre == .sport && $0.variants.allSatisfy { $0.quality == .fhd } } && sifted.contains { $0.title == "THMANYAH 1" } && sift.count == 3, "filters together")
sift = ChannelFilter(); sift.order = .name; check(book.entries(sift).map(\.title).filter { $0.hasPrefix("beIN SPORTS") } == ["beIN SPORTS 1", "beIN SPORTS 2", "beIN SPORTS 3", "beIN SPORTS 10", "beIN SPORTS NEWS"], "numbers in order")
sift.order = .watched; check(book.entries(sift, plays: [107: 3, 33: 1]).prefix(2).map(\.id) == [109, 33], "most watched first: \(book.entries(sift, plays: [107: 3, 33: 1]).prefix(2).map(\.id))")
sift.merge = false; check(book.entries(sift).count == 64, "unmerged")
check((try? JSONDecoder().decode(ChannelFilter.self, from: JSONEncoder().encode(sift))) == sift && (try? JSONDecoder().decode(ChannelFilter.self, from: Data(#"{"tongues":["martian"],"archive":true}"#.utf8)))?.archive == true, "filter is kept")
// Names of films
for (raw, want) in [("AR - Dune: Part Two (2024) [4K]", "Dune: Part Two"), ("1917", "1917"), ("Blade Runner 2049", "Blade Runner 2049"), ("Heat - 1995", "Heat"), ("EN| The Matrix (MULTI SUB) FHD", "The Matrix"), ("It (2017)", "It"),
                    ("الفيل الأزرق 2 (2019)", "الفيل الأزرق 2"), ("Mission (Impossible)", "Mission (Impossible)"), ("4K", "4K"), ("Us (2019) مترجم", "Us"), ("WALL·E", "WALL·E"), ("صمت البحر", "صمت البحر")] {
    check(Titles.clean(raw) == want, "title \(raw): \(Titles.clean(raw))")
}
check(Titles.genres("Action & Adventure, Drama / Sci-Fi", arabic: true) == ["أكشن", "مغامرة", "دراما"] && Titles.genres(nil, arabic: true).isEmpty, "genres")
check(Titles.isAnime("VOD | أنمي مترجم") && Titles.isAnime("ANIME") && !Titles.isAnime("Animation"), "anime sections")
check(Titles.sharper("https://image.tmdb.org/t/p/w600_and_h900_bestv2/a.jpg", wide: false) == "https://image.tmdb.org/t/p/w780/a.jpg" && Titles.sharper("http://x/a.jpg", wide: true) == "http://x/a.jpg", "sharper pictures")
// 4K and HDR
check(VideoFacts(name: "EN - Dune (2024) [4K HDR]").badges == ["4K", "HDR"] && VideoFacts(name: "Dune 2160p DV").range == .dolby && VideoFacts(name: "Dune UHD Dolby Vision").badges == ["4K", "Dolby Vision"], "quality from names")
check(!VideoFacts(name: "The Hundred").isSharp && !VideoFacts(name: "24K Magic").isSharp && VideoFacts(name: "beIN ⁴ᴷ").isUHD && VideoFacts(name: "DV Lottery").range == nil, "names that say nothing")
do {
    let probed = VideoFacts(info: ["video": ["width": 3840, "height": "1600", "color_transfer": "smpte2084"], "audio": ["channels": 6]])
    check(probed.badges == ["4K", "HDR10", "5.1"], "quality from the panel \(probed.badges)")
    check(VideoFacts(info: ["video": [], "audio": []]) == VideoFacts() && VideoFacts(info: ["video": ["width": 1920, "height": 1080, "codec_tag_string": "dvh1"]]).badges == ["FHD", "Dolby Vision"], "panels that say little")
    check(VideoFacts(name: "X HDR").merged(probed).range == .hdr10 && probed.merged(VideoFacts(name: "X 4K HDR")).range == .hdr10, "the surer source wins")
    let clock = Date(); var n = 0
    for i in 0..<60_000 where VideoFacts(name: "AR - فيلم رقم \(i) Something (2021)").isSharp { n += 1 }
    check(n == 0 && Date().timeIntervalSince(clock) < 1.5, "60k names read in \(Date().timeIntervalSince(clock))s")
}
check(Titles.clean("Dune Dolby Vision 4K") == "Dune" && Titles.clean("Double Vision") == "Double Vision", "quality words leave titles")
// Football
func side(_ id: String, _ name: String, _ home: String, _ score: String = "") -> String { #"{"homeAway":"\#(home)"\#(score),"team":{"id":"\#(id)","displayName":"\#(name)","logos":[{"href":"d","rel":["full","dark"]},{"href":"n","rel":["full","default"]}]}}"# }
let games = FootballFeed.matches(Data(("{\"events\":[{\"id\":\"9\",\"date\":\"2027-01-07T17:00Z\",\"league\":{\"slug\":\"ksa.1\"},\"competitions\":[{\"status\":{\"displayClock\":\"63'\",\"type\":{\"name\":\"STATUS_IN_PROGRESS\",\"state\":\"in\"}},\"competitors\":["
    + side("2", "Al Nassr", "away", ",\"score\":{\"displayValue\":\"1\"}") + "," + side("1", "Al Hilal", "home", ",\"score\":\"2\"") + "]}]}]}").utf8))
check(games.count == 1 && games[0].home.title(arabic: true) == "الهلال" && games[0].homeScore == "2" && games[0].awayScore == "1" && games[0].state == .live && games[0].home.logo == "n" && games[0].home.darkLogo == "d" && League.title(games[0], arabic: true) == "دوري روشن السعودي", "match read")
check(FootballFeed.scores("esp.1", Date(timeIntervalSince1970: 1_799_373_600)).absoluteString.contains("dates=20270107"), "score day")
if let game = games.first {
    check(MatchChannels.names(game, in: "الدوري السعودي: الهلال - النصر") && MatchChannels.names(game, in: "Al-Hilal v Al-Nassr") && !MatchChannels.names(game, in: "ملخص مباراة الهلال"), "guide names both teams")
    func slot(_ title: String, _ offset: Double) -> EPGEntry { EPGEntry(json: ["id": "1", "title": title, "start_timestamp": game.date.timeIntervalSince1970 + offset, "stop_timestamp": game.date.timeIntervalSince1970 + offset + 7200])! }
    check(MatchChannels.programme(game, in: [slot("الهلال × النصر", 86400), slot("الهلال × النصر", -600)])?.start == game.date.addingTimeInterval(-600) && MatchChannels.programme(game, in: [slot("الهلال × النصر", -90000)]) == nil, "a repeat isn't the match")
    check(MatchChannels.usual(game, in: book.merged).map(\.title) == ["THMANYAH 1", "THMANYAH 2"], "who shows the league")
    var spanish = game; spanish.league = "esp.1"
    check(MatchChannels.usual(spanish, in: book.merged).map(\.title) == ["beIN SPORTS 1", "beIN SPORTS 2", "beIN SPORTS 3", "beIN SPORTS 10"], "beIN's match channels: \(MatchChannels.usual(spanish, in: book.merged).map(\.title))")
}
do {
    // The public scoreboard itself. Skipped when it can't be reached.
    if let (data, _) = try? await URLSession.shared.data(from: FootballFeed.schedule("86")) {
        let next = FootballFeed.matches(data); print("real fixtures: \(next.count) \(next.first.map { "\($0.home.name) - \($0.away.name) \($0.league) \($0.date)" } ?? "")")
        check(next.allSatisfy { !$0.league.isEmpty }, "fixtures name their competition")
    }
}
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
let names = ["AR: beIN SPORTS 1 HD", "UK| Sky Sports Football FHD", "TR: TRT Haber 4K", "الجزيرة الوثائقية", "FR - Canal+ Cinema"]
let lots = CatalogSnapshot<Channel>(categories: Data(#"[{"category_id":"1","category_name":"AR | Sports"}]"#.utf8), items: try JSONSerialization.data(withJSONObject: (1...20000).map { ["stream_id": $0, "name": "\(names[$0 % 5]) \($0 / 15)", "category_id": "1"] as [String: Any] }))
let t2 = Date(); let bigBook = ChannelBook(lots); print("20k channels sorted in \(Date().timeIntervalSince(t2))s, \(bigBook.merged.count) after merging")
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
