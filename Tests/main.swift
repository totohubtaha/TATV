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
// Sorting, filtering and forgiving search
func film(_ id: Int, _ name: String, _ rating: Double, _ added: Double, _ extra: [String: Any] = [:]) -> Movie { Movie(json: ["stream_id": id, "name": name, "rating": rating, "added": added].merging(extra) { $1 })! }
let shelf = [film(1, "Dune (2021)", 8, 10), film(2, "2012", 5.8, 30), film(3, "Heat 1995 4K", 8.3, 20), film(4, "Blade Runner 2049 (2017)", 80, 5), film(5, "New One", 0, 40, ["year": "2026"]), film(6, "Old Show", 7, 1, ["releaseDate": "2008-01-20"])]
check(shelf.map(\.year) == [2021, nil, 1995, 2017, 2026, 2008], "years: \(shelf.map(\.year))")
check(shelf.arranged(ShelfOptions()).map(\.id) == [1, 2, 3, 4, 5, 6] && shelf.arranged(ShelfOptions(order: .newest)).map(\.id) == [5, 2, 3, 1, 4, 6] && shelf.arranged(ShelfOptions(order: .rating)).map(\.id) == [3, 1, 6, 2, 5, 4]
      && shelf.arranged(ShelfOptions(order: .year)).map(\.id) == [5, 1, 4, 6, 3, 2] && shelf.arranged(ShelfOptions(order: .name)).first?.id == 2, "sort orders")
check(shelf.arranged(ShelfOptions(era: .recent), now: 2026).map(\.id) == [5] && shelf.arranged(ShelfOptions(era: .tens)).map(\.id) == [4] && shelf.arranged(ShelfOptions(era: .older)).map(\.id) == [3, 6]
      && shelf.arranged(ShelfOptions(rating: 8)).map(\.id) == [1, 3, 4] && shelf.arranged(ShelfOptions(unwatched: true), watched: [1, 2]).map(\.id) == [3, 4, 5, 6], "filters")
check(movies.search("crystl nihgt").isEmpty && movies.searchClose("crystl nihgt").first?.name == "Crystal Night" && movies.searchClose("مدينه الظوء").first?.name == "مدينة الضوء" && movies.searchClose("zzzzqq").isEmpty && movies.searchClose("abc").isEmpty, "finds names with typing mistakes")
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
// Football
let game = """
{"events":[{"id":"9","date":"2027-01-07T17:00Z","competitions":[{"venue":{"fullName":"King Fahd"},"status":{"displayClock":"63'","type":{"name":"STATUS_IN_PROGRESS","state":"in"}},"competitors":[{"homeAway":"away","score":"1","team":{"id":"2","displayName":"Al-Nassr","logo":"http://x/2.png"}},{"homeAway":"home","score":"2","team":{"id":"1","displayName":"Al Hilal","color":"1c31ce","logo":"http://x/1.png"}}]}]},
{"id":"10","date":"2027-01-08T17:00Z","competitions":[{"status":{"type":{"name":"STATUS_SCHEDULED","state":"pre"}},"competitors":[{"homeAway":"home","team":{"id":"3","displayName":"Iraq","logo":"http://x/3.png"}},{"homeAway":"away","team":{"id":"4","displayName":"Oman","logo":"http://x/4.png"}}]}]},
{"id":"11","date":"2027-01-08T17:00Z","competitions":[{"status":{"type":{"name":"STATUS_POSTPONED","state":"post"}},"competitors":[{"homeAway":"home","team":{"id":"5","displayName":"Group E Winner"}},{"homeAway":"away","team":{"id":"4","displayName":"Oman"}}]}]}]}
"""
let games = FootballFeed.matches(Data(game.utf8), league: "ksa.1")
check(games.count == 2 && games[0].home.title(arabic: true) == "الهلال" && games[0].away.title(arabic: true) == "النصر" && games[0].homeScore == "2" && games[0].state == .live && games[0].clock == "63'", "match read with sides, score and Arabic names")
check(games[1].state == .before && games[1].date == Date(timeIntervalSince1970: 1_799_427_600), "kick-off time in UTC")
let before = Date(timeIntervalSince1970: 1_799_330_000)
check(games.featured(teams: ["3"], leagues: ["ksa.1"], now: before)?.id == "10" && games.featured(teams: [], leagues: ["ksa.1"], now: before)?.id == "9" && games.featured(teams: [], leagues: [], now: before) == nil, "favourite team comes before favourite league")
check(FootballFeed.months(from: noon, to: noon.addingTimeInterval(10 * 86400)) == ["202612", "202701"] && FootballFeed.months(from: noon, to: noon) == ["202612"], "months to read")
check(MatchChannels.names(games[0], in: "الدوري السعودي: الهلال - النصر") && !MatchChannels.names(games[1], in: "الأخبار") && MatchChannels.isSport("beIN SPORTS 1") && !MatchChannels.isSport("MBC 1"), "channels for a match")
let news = """
{"articles":[{"images":[{"width":1296,"url":"https://a.espncdn.com/photo/2026/1228/r1_1296x729.jpg"}],"categories":[{"type":"team","teamId":1},{"type":"athlete","athleteId":7,"description":"A"}]},
{"images":[{"width":1296,"url":"https://a.espncdn.com/photo/2026/0104/r2_1296x729.jpg"}],"categories":[{"type":"athlete","athleteId":7,"description":"A"}]},
{"images":[{"width":1296,"url":"https://a.espncdn.com/photo/2026/1228/r3_1296x729.jpg"}],"categories":[{"type":"athlete","athleteId":8,"description":"B"}]},
{"images":[{"width":1296,"url":"https://a.espncdn.com/photo/2026/1228/r4_1296x729.jpg"}],"categories":[{"type":"athlete","athleteId":7},{"type":"athlete","athleteId":9}]}]}
"""
check(FootballFeed.photos(Data(news.utf8), players: ["7", "9"], now: noon).map(\.url) == ["https://a.espncdn.com/photo/2026/1228/r1_1296x729.jpg"], "only recent pictures of one current player")
check(games.highlight(now: before)?.id == "9", "match for someone who follows nobody")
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
