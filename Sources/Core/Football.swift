import Foundation

/// A club or national team, as the public scoreboard names it.
struct Team: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var short: String?
    /// The club's own crest in its own colours.
    var logo: String?
    /// The version made for dark backgrounds, for the few crests that are black.
    var darkLogo: String?
    func title(arabic: Bool) -> String { arabic ? ClubNames.arabic(name) : name }
}

struct League: Identifiable, Hashable, Sendable {
    let id: String
    let ar: String
    let en: String
    /// The number of its emblem on the scoreboard's picture server, or 0 when it has none.
    let emblem: Int
    func title(arabic: Bool) -> String { arabic ? ar : en }
    var logo: String { "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/\(emblem).png" }

    static let all: [League] = [
        League(id: "ksa.1", ar: "دوري روشن السعودي", en: "Saudi Pro League", emblem: 2488),
        League(id: "esp.1", ar: "الدوري الإسباني", en: "LaLiga", emblem: 15),
        League(id: "eng.1", ar: "الدوري الإنجليزي", en: "Premier League", emblem: 23),
        League(id: "ita.1", ar: "الدوري الإيطالي", en: "Serie A", emblem: 12),
        League(id: "ger.1", ar: "الدوري الألماني", en: "Bundesliga", emblem: 10),
        League(id: "fra.1", ar: "الدوري الفرنسي", en: "Ligue 1", emblem: 9),
        League(id: "uefa.champions", ar: "دوري أبطال أوروبا", en: "Champions League", emblem: 2),
        League(id: "afc.champions", ar: "دوري أبطال آسيا للنخبة", en: "AFC Champions League Elite", emblem: 2200),
        League(id: "uefa.europa", ar: "الدوري الأوروبي", en: "Europa League", emblem: 2310),
        League(id: "uefa.europa.conf", ar: "دوري المؤتمر الأوروبي", en: "Conference League", emblem: 0),
        League(id: "afc.asian.cup", ar: "منتخبات آسيا", en: "Asian teams", emblem: 2243),
        League(id: "caf.nations", ar: "منتخبات أفريقيا", en: "African teams", emblem: 76),
        League(id: "fifa.world", ar: "منتخبات العالم", en: "World teams", emblem: 4),
    ]
    /// Competitions a team can meet in, beyond the ones teams are chosen from.
    private static let cups: [String: (ar: String, en: String)] = [
        "eng.fa": ("كأس الاتحاد الإنجليزي", "FA Cup"), "eng.league_cup": ("كأس الرابطة الإنجليزية", "Carabao Cup"), "esp.copa_del_rey": ("كأس ملك إسبانيا", "Copa del Rey"),
        "esp.super_cup": ("كأس السوبر الإسباني", "Spanish Supercopa"), "ita.coppa_italia": ("كأس إيطاليا", "Coppa Italia"), "ger.dfb_pokal": ("كأس ألمانيا", "DFB-Pokal"),
        "fra.coupe_de_france": ("كأس فرنسا", "Coupe de France"), "ksa.kings.cup": ("كأس الملك السعودي", "Saudi King's Cup"), "afc.cup": ("دوري أبطال آسيا 2", "AFC Champions League Two"),
        "afc.asian.cup": ("كأس آسيا", "Asian Cup"), "caf.nations": ("كأس أمم أفريقيا", "Africa Cup of Nations"), "fifa.world": ("كأس العالم", "World Cup"),
        "fifa.friendly": ("مباراة ودية", "International Friendly"), "club.friendly": ("مباراة ودية", "Club Friendly"), "fifa.worldq.afc": ("تصفيات كأس العالم", "World Cup Qualifying")]
    static func find(_ id: String) -> League? { all.first { $0.id == id } }
    static func title(_ match: Match, arabic: Bool) -> String {
        if let cup = cups[match.league] { return arabic ? cup.ar : cup.en }
        return find(match.league)?.title(arabic: arabic) ?? match.leagueName
    }
}

struct Match: Codable, Hashable, Identifiable, Sendable {
    enum State: String, Codable, Sendable { case before, live, over, off }
    var id: String
    var league: String
    var leagueName: String
    var date: Date
    var home: Team
    var away: Team
    var homeScore: String?
    var awayScore: String?
    var state: State
    /// "63'" or "HT" while it is on.
    var clock: String
    /// False while the day is known but the hour isn't.
    var timed = true
    /// Worth showing until some time after the final whistle.
    func isOpen(_ now: Date = .now) -> Bool { state == .live || state == .before && date > now.addingTimeInterval(-3 * 3600) }
    /// Close enough to kick-off for the score to change.
    func isOn(_ now: Date = .now) -> Bool { state == .live || state == .before && abs(date.timeIntervalSince(now)) < 3 * 3600 && date < now.addingTimeInterval(600) }
}

/// Reads fixtures, scores and crests from ESPN's public scoreboard. Nothing about the viewer is sent.
enum FootballFeed {
    private static let base = "https://site.api.espn.com/apis/site/v2/sports/soccer/"
    static func schedule(_ team: String) -> URL { URL(string: "\(base)all/teams/\(team)/schedule?fixture=true")! }
    static func teams(_ league: String) -> URL { URL(string: "\(base)\(league)/teams?limit=100")! }
    /// Every match on the day a match is played, by the server's clock.
    static func scores(_ league: String, _ date: Date) -> URL {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return URL(string: "\(base)\(league)/scoreboard?dates=\(String(format: "%04d%02d%02d", c.year!, c.month!, c.day!))&limit=300")!
    }

    /// Dates come as "2026-12-31T17:00Z", without seconds.
    static func date(_ text: String) -> Date? {
        let n = text.split { !$0.isNumber }.compactMap { Int($0) }
        guard n.count >= 5 else { return nil }
        var c = DateComponents()
        (c.year, c.month, c.day, c.hour, c.minute) = (n[0], n[1], n[2], n[3], n[4])
        c.timeZone = TimeZone(identifier: "UTC")
        return Calendar(identifier: .gregorian).date(from: c)
    }
    private static func team(_ json: [String: Any]) -> Team? {
        guard let id = J.opt(json["id"]), let name = J.opt(json["displayName"]) ?? J.opt(json["name"]) else { return nil }
        let logos = json["logos"] as? [[String: Any]] ?? []
        func logo(_ kind: String) -> String? { logos.first { ($0["rel"] as? [String])?.contains(kind) == true }.flatMap { J.opt($0["href"]) } }
        return Team(id: id, name: name, short: J.opt(json["shortDisplayName"]), logo: logo("default") ?? J.opt(json["logo"]) ?? logos.first.flatMap { J.opt($0["href"]) }, darkLogo: logo("dark"))
    }
    /// A score is plain text in one answer and an object in the other.
    private static func score(_ v: Any?) -> String? { (v as? [String: Any]).map { J.opt($0["displayValue"]) } ?? J.opt(v) }

    static func matches(_ data: Data, league: String = "") -> [Match] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let events = root["events"] as? [[String: Any]] else { return [] }
        return events.compactMap { event in
            guard let id = J.opt(event["id"]), let date = J.opt(event["date"]).flatMap(date), let game = (event["competitions"] as? [[String: Any]])?.first,
                  let sides = game["competitors"] as? [[String: Any]],
                  let home = sides.first(where: { J.str($0["homeAway"]) == "home" }), let away = sides.first(where: { J.str($0["homeAway"]) == "away" }),
                  let a = (home["team"] as? [String: Any]).flatMap(team), let b = (away["team"] as? [String: Any]).flatMap(team) else { return nil }
            let place = event["league"] as? [String: Any] ?? [:]
            let status = (game["status"] ?? event["status"]) as? [String: Any] ?? [:], type = status["type"] as? [String: Any] ?? [:]
            let name = J.str(type["name"])
            var state: Match.State = switch J.str(type["state"]) { case "in": .live; case "post": .over; default: .before }
            if ["POSTPONED", "CANCELED", "ABANDONED", "SUSPENDED"].contains(where: name.contains) { state = .off }
            let clock = name.contains("HALFTIME") ? "HT" : J.opt(status["displayClock"]) ?? ""
            return Match(id: id, league: J.opt(place["slug"]) ?? league, leagueName: J.opt(place["name"]) ?? "", date: date, home: a, away: b, homeScore: score(home["score"]), awayScore: score(away["score"]),
                         state: state, clock: clock, timed: (event["timeValid"] ?? game["timeValid"]) as? Bool ?? true)
        }
    }
    static func teams(_ data: Data) -> [Team] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let sport = (root["sports"] as? [[String: Any]])?.first,
              let league = (sport["leagues"] as? [[String: Any]])?.first, let rows = league["teams"] as? [[String: Any]] else { return [] }
        return rows.compactMap { ($0["team"] as? [String: Any]).flatMap(team) }
    }
}

/// Which of the viewer's channels show a match.
enum MatchChannels {
    /// Who usually has each competition: Arab broadcasters this season first. Rights change, so the app says "usually".
    private static let rights: [(leagues: [String], names: [String])] = [
        (["esp.1", "fra.1", "afc.champions"], ["bein"]),
        (["eng.1"], ["bein", "sky sport", "skysport"]),
        (["uefa.champions", "uefa.europa", "uefa.europa.conf"], ["bein", "tnt sport"]),
        (["ksa.1", "ksa.kings.cup"], ["thmanyah", "thamanyah", "ثمانيه"]),
        (["ger.1"], ["mbc action", "mbc اكشن", "ام بي سي اكشن"]),
        (["ita.1"], ["starzplay", "ad sport", "abu dhabi sport", "ابو ظبي الرياضيه", "ابوظبي الرياضيه"]),
    ]
    /// Channels that usually show the competition, Arabic ones first and numbered ones in order.
    static func usual(_ match: Match, in entries: [ChannelEntry]) -> [ChannelEntry] {
        guard let names = rights.first(where: { $0.leagues.contains(match.league) })?.names else { return [] }
        func rank(_ e: ChannelEntry) -> (Int, Int)? {
            let words = ChannelNames.words(e.title)
            var text = " " + words.joined(separator: " ")
            if text.hasPrefix(" be in ") { text = " bein " + text.dropFirst(7) }
            if text.hasPrefix(" بي ان ") { text = " bein " + text.dropFirst(7) }
            guard let i = names.firstIndex(where: { text.contains(" " + $0) }) else { return nil }
            // Its film, news and series channels don't carry matches.
            if names[i] == "bein" { guard e.genre == .sport, !text.contains(" being"), !words.contains(where: { ["news", "movies", "series", "اخبار", "الاخباريه", "xtra", "nba"].contains($0) }) else { return nil } }
            return (i, e.tongue == .arabic ? 0 : e.tongue == nil ? 1 : 2)
        }
        return entries.compactMap { e in rank(e).map { (e, $0) } }.sorted { a, b in
            if a.1 != b.1 { return a.1 < b.1 }
            let order = a.0.title.compare(b.0.title, options: [.caseInsensitive, .numeric])
            return order == .orderedSame ? a.0.place < b.0.place : order == .orderedAscending
        }.map(\.0)
    }

    private static let loose: Set<String> = ["fc", "cf", "sc", "ac", "afc", "club", "al", "real", "city", "united", "de", "the"]
    private static func text(_ s: String) -> String { " " + ChannelNames.words(s).joined(separator: " ") + " " }
    /// The ways a guide might write a team's name.
    private static func names(_ team: Team) -> [String] {
        [team.name, ClubNames.arabic(team.name), team.short ?? "", ClubNames.key(team.name)].map(text).filter { t in
            let words = t.split(separator: " ").map(String.init)
            return t.count > 5 && !words.allSatisfy(loose.contains)
        }
    }
    static func mentions(_ team: Team, in title: String) -> Bool { let t = text(title); return names(team).contains { t.contains($0) } }
    /// True when a title names both sides, so it can only be this match.
    static func names(_ match: Match, in title: String) -> Bool { mentions(match.home, in: title) && mentions(match.away, in: title) }
    /// The programme that is this match: it names both teams and is on at kick-off. A repeat at another hour doesn't count.
    static func programme(_ match: Match, in guide: [EPGEntry]) -> EPGEntry? {
        guide.first { $0.start < match.date.addingTimeInterval(1800) && $0.end > match.date.addingTimeInterval(900) && names(match, in: $0.title + " " + $0.text) }
    }
}
