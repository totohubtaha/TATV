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
check(live.items.count == 64 && live.categories.count == 5 && live.byCategory["1"]?.count == 18, "live catalogue")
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
let nets = Network.sections(live)
check(nets[.bein]?.count == 7 && nets[.bein]?.first?.name == "AR: beIN SPORTS 1 4K" && nets[.bein]?.last?.name == "BeIN Movies 1"
      && nets[.bein]!.map(\.name).filter { $0.contains("SPORTS") } == ["AR: beIN SPORTS 1 4K", "AR|beIN-SPORTS 1 FHD", "AR: beIN SPORTS 1 HD", "AR: beIN SPORTS 2 HD", "AR: beIN SPORTS 10 HD"], "beIN channels, in order")
check(Set(nets[.osn]?.map(\.name) ?? []) == ["OSN Movies Action HD", "Yahala HD", "OSN Yahala FHD"], "OSN channels, by name or section")
check(Set(nets[.sky]?.map(\.name) ?? []) == ["UK: Sky Sports Main Event FHD", "UK: Sky Sports F1 4K", "SKY SPORT Football"], "Sky Sports without Sky News")
check(Network.logos(nets[.osn] ?? []).isEmpty && Network.logos(nets[.bein] ?? []).count == 1 + (nets[.bein]!.contains { $0.logo?.contains("80") == true } ? 1 : 0), "network logos")
let logos = LogoBook((try? String(contentsOfFile: "Sources/Resources/logos.txt", encoding: .utf8)) ?? "")
for (name, file) in ["AR: beIN SPORTS 1 4K": "bein-sports-1-mea", "بي إن سبورت 4": "bein-sports-4-mea", "BeIN Movies 1": "bein-movies-1-premiere-mea", "OSN ياهلا": "osn-tv-yahala-ae", "UK: Sky Sports F1 4K": "sky-sports-f1-icon-uk",
                     "DE: Sky Sport 1 HD": "sky-sport-1-de", "قناة العربية HD": "al-arabiya-ae", "Al Jazeera HD": "aljazeera-uk", "AR: MBC2": "mbc-2-ae", "AR | Abu Dhabi Sports 1": "abu-dhabi-sports-tv-ae"] {
    check(logos.link(for: name)?.hasSuffix("/" + file + ".png") == true, "logo for \(name): \(logos.link(for: name) ?? "none")")
}
check(logos.link(for: "TA Sports 1 HD") == nil && logos.link(for: "News") == nil && logos.link(for: "HD") == nil, "no made-up logos")
check(logos.links(for: "beIN SPORTS NEWS", panel: "p") == ["p", Network.bein.logo] && logos.links(for: "BeIN Movies 9", panel: nil).isEmpty, "logo order")
let round = GuessRound.deal(movies.items, excluding: Set(movies.items.dropLast(2).map(\.id)))
check(round.map { r in r.options.count == 4 && Set(r.options.map(\.searchKey)).count == 4 && r.options.contains { $0.id == r.answer.id } && movies.items.suffix(2).contains { $0.id == r.answer.id } } == true, "a guessing round has four names")
check(GuessRound.deal(Array(movies.items.prefix(3)), excluding: []) == nil && GuessRound.deal(movies.items, excluding: Set(movies.items.map(\.id))) == nil, "no round without enough films")
check(GuessRound.points(left: 1) == 100 && GuessRound.points(left: 0) == 10 && GuessRound.points(left: -3) == 10, "guessing points")
// Tonight, recap, personal channels and stand-ins
check(Mood.scary.matches("أفلام رعب") && Mood.laugh.matches("EN | Comedy") && !Mood.scary.matches("Drama") && Mood.action.matches("إثارة"), "moods")
check({ let p = Mood.drama.pool(movies, excluding: [502]); return !p.sure.isEmpty && p.sure.allSatisfy { m in m.categoryID == "3" && m.id != 502 } && p.maybe.allSatisfy { $0.categoryID != "3" } }(), "mood pool")
check(Evening.short.fits(80 * 60) == true && Evening.long.fits(80 * 60) == false && Evening.normal.fits(0) == nil, "evening length")
var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
let noon = Date(timeIntervalSince1970: 1_798_545_600) // 2026-12-29 12:00
var stats = WatchStats()
for back in [1, 2, 3, 5] { stats.add(600, title: "A", sport: false, at: noon.addingTimeInterval(Double(-back) * 86400), calendar: utc) }
check(stats.streak(now: noon, calendar: utc) == 3, "streak survives a day that isn't over")
stats.add(600, title: "B", sport: true, at: noon.addingTimeInterval(-10 * 3600), calendar: utc)
check(stats.streak(now: noon, calendar: utc) == 4 && stats.late == 600 && stats.sport == 600 && stats.total == 3000 && stats.top(1).first?.title == "A", "recap totals")
check(stats.week(ending: noon, calendar: utc).map(\.watched) == [false, true, false, true, true, true, true], "recap week")
check(Badge.loyal.progress(stats, streak: 7) == 1 && Badge.legend.progress(stats, streak: 0) < 0.01, "badges")
func ep(_ n: Int) -> PlayItem { PlayItem(kind: .episode, streamID: n, title: "\(n)") }
check(MyChannel.lineup([[ep(1), ep(2), ep(3)], [ep(10)], [ep(20), ep(1)]]).map(\.streamID) == [1, 10, 20, 2, 3], "personal channel line-up")
check(IntroMark(start: 10, end: 70).contains(30) && !IntroMark(start: 10, end: 70).contains(69) && !IntroMark(start: 10, end: 0).contains(20), "intro marks")
check(ChannelTwin.find(116, tried: [116], in: live)?.id == 117 && ChannelTwin.find(117, tried: [116, 117], in: live) == nil, "stand-in channel")
check(ChannelTwin.find(103, tried: [103], in: live)?.id == 104 && ChannelTwin.find(102, tried: [102], in: live) == nil, "stand-in prefers quality")
// Widgets and links
for link in [AppLink.play("live-12-"), .play("catchup-3-2026-12-29:20-00"), .page(.multi), .search] { check(AppLink(link.url) == link, "link \(link.url)") }
check(AppLink(URL(string: "tatv://open/nothing")!) == nil && AppLink(URL(string: "https://play?id=1")!) == nil && AppLink(URL(string: "tatv://play")!) == nil, "bad links refused")
var board = WidgetBoard()
board.watching = (0..<8).map { .init(id: "\($0)", title: "t", image: Data(count: 20_000)) }
board.channels = (0..<12).map { .init(id: "c\($0)", title: "t", image: Data(count: 6_000)) }
let small = board.trimmed(to: 90_000)
check(try! JSONEncoder().encode(small).count <= 90_000 && small.watching.count == 8 && small.channels.count == 12 && small.watching[0].image != nil && small.channels[0].image != nil, "board fits the Keychain")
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
// Large catalogue
let many = try JSONSerialization.data(withJSONObject: (1...60000).map { ["stream_id": $0, "name": "Movie Title \($0)", "category_id": "\($0 % 90)", "stream_icon": "http://x/\($0).jpg"] as [String: Any] })
let t0 = Date(); let big = CatalogSnapshot<Movie>(categories: Data("[]".utf8), items: many); let t1 = Date()
_ = big.search("title 59999"); print("60k movies: parse \(t1.timeIntervalSince(t0))s, search \(Date().timeIntervalSince(t1))s")
check(big.items.count == 60000, "large catalogue")
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
