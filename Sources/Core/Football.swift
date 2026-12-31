import Foundation

/// A club or national team, as the public scoreboard names it.
struct Team: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var logo: String?
    var color: String?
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
        League(id: "uefa.champions", ar: "دوري أبطال أوروبا", en: "Champions League", emblem: 2),
        League(id: "eng.1", ar: "الدوري الإنجليزي", en: "Premier League", emblem: 23),
        League(id: "esp.1", ar: "الدوري الإسباني", en: "LaLiga", emblem: 15),
        League(id: "ita.1", ar: "الدوري الإيطالي", en: "Serie A", emblem: 12),
        League(id: "ger.1", ar: "الدوري الألماني", en: "Bundesliga", emblem: 10),
        League(id: "fra.1", ar: "الدوري الفرنسي", en: "Ligue 1", emblem: 9),
        League(id: "afc.champions", ar: "دوري أبطال آسيا للنخبة", en: "AFC Champions League Elite", emblem: 2200),
        League(id: "uefa.europa", ar: "الدوري الأوروبي", en: "Europa League", emblem: 2310),
        League(id: "fifa.world", ar: "كأس العالم", en: "World Cup", emblem: 4),
        League(id: "afc.asian.cup", ar: "كأس آسيا", en: "Asian Cup", emblem: 2243),
        League(id: "fifa.worldq.afc", ar: "تصفيات كأس العالم - آسيا", en: "World Cup Qualifying - AFC", emblem: 62),
        League(id: "caf.nations", ar: "كأس أمم أفريقيا", en: "Africa Cup of Nations", emblem: 76),
        League(id: "eng.fa", ar: "كأس الاتحاد الإنجليزي", en: "FA Cup", emblem: 40),
        League(id: "esp.copa_del_rey", ar: "كأس ملك إسبانيا", en: "Copa del Rey", emblem: 80),
        League(id: "ita.coppa_italia", ar: "كأس إيطاليا", en: "Coppa Italia", emblem: 2192),
        League(id: "eng.league_cup", ar: "كأس الرابطة الإنجليزية", en: "Carabao Cup", emblem: 41),
        League(id: "ksa.kings.cup", ar: "كأس الملك السعودي", en: "Saudi King's Cup", emblem: 0),
        League(id: "afc.cup", ar: "دوري أبطال آسيا 2", en: "AFC Champions League Two", emblem: 0),
        League(id: "fifa.friendly", ar: "مباريات ودية", en: "International Friendly", emblem: 53),
    ]
    static func find(_ id: String) -> League? { all.first { $0.id == id } }
}

struct Match: Codable, Hashable, Identifiable, Sendable {
    enum State: String, Codable, Sendable { case before, live, over, off }
    var id: String
    var league: String
    var date: Date
    var home: Team
    var away: Team
    var homeScore: String?
    var awayScore: String?
    var state: State
    /// "63'" or "HT" while it is on.
    var clock: String
    var venue: String?
    /// False while the day is known but the hour isn't.
    var timed = true

    func involves(_ teams: Set<String>) -> Bool { teams.contains(home.id) || teams.contains(away.id) }
    var isNearOrOn: Bool { state == .live || state == .before }
}

/// Reads fixtures, scores and crests from ESPN's public scoreboard. Nothing about the viewer is sent.
enum FootballFeed {
    private static let base = "https://site.api.espn.com/apis/site/v2/sports/soccer/"
    /// The server takes whole months ("202701") but refuses a range of days.
    static func months(from: Date, to: Date) -> [String] {
        let calendar = Calendar(identifier: .gregorian), utc = TimeZone(identifier: "UTC")!
        let names = [from, to].map { let c = calendar.dateComponents(in: utc, from: $0); return String(format: "%04d%02d", c.year!, c.month!) }
        return names[0] == names[1] ? [names[0]] : names
    }
    static func scoreboard(_ league: String, month: String) -> URL { URL(string: "\(base)\(league)/scoreboard?dates=\(month)&limit=300")! }
    static func teams(_ league: String) -> URL { URL(string: "\(base)\(league)/teams?limit=100")! }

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
        let logos = json["logos"] as? [[String: Any]]
        return Team(id: id, name: name, logo: J.opt(json["logo"]) ?? logos?.lazy.compactMap { J.opt($0["href"]) }.first, color: J.opt(json["color"]))
    }
    static func matches(_ data: Data, league: String) -> [Match] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let events = root["events"] as? [[String: Any]] else { return [] }
        return events.compactMap { event in
            guard let id = J.opt(event["id"]), let date = J.opt(event["date"]).flatMap(date), let game = (event["competitions"] as? [[String: Any]])?.first,
                  let sides = game["competitors"] as? [[String: Any]],
                  let home = sides.first(where: { J.str($0["homeAway"]) == "home" }), let away = sides.first(where: { J.str($0["homeAway"]) == "away" }),
                  let a = (home["team"] as? [String: Any]).flatMap(team), let b = (away["team"] as? [String: Any]).flatMap(team) else { return nil }
            // Knock-out places nobody has reached yet.
            if [a, b].contains(where: { t in t.logo == nil && ["Winner", "Place", "TBD", "Loser"].contains { t.name.contains($0) } }) { return nil }
            let status = (game["status"] ?? event["status"]) as? [String: Any] ?? [:], type = status["type"] as? [String: Any] ?? [:]
            let name = J.str(type["name"])
            var state: Match.State = switch J.str(type["state"]) { case "in": .live; case "post": .over; default: .before }
            if ["POSTPONED", "CANCELED", "ABANDONED", "SUSPENDED"].contains(where: name.contains) { state = .off }
            let clock = name.contains("HALFTIME") ? "HT" : J.opt(status["displayClock"]) ?? ""
            return Match(id: id, league: league, date: date, home: a, away: b, homeScore: J.opt(home["score"]), awayScore: J.opt(away["score"]), state: state, clock: clock,
                         venue: J.opt((game["venue"] as? [String: Any])?["fullName"]), timed: game["timeValid"] as? Bool ?? true)
        }
    }
    static func teams(_ data: Data) -> [Team] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let sport = (root["sports"] as? [[String: Any]])?.first,
              let league = (sport["leagues"] as? [[String: Any]])?.first, let rows = league["teams"] as? [[String: Any]] else { return [] }
        return rows.compactMap { ($0["team"] as? [String: Any]).flatMap(team) }
    }
}

extension Array where Element == Match {
    /// The match to put on the home screen: one that is on, else the next one, favourite teams before favourite leagues.
    func featured(teams: Set<String>, leagues: Set<String>, now: Date = .now) -> Match? {
        let open = filter { $0.state == .live || $0.state == .before && $0.date > now.addingTimeInterval(-7200) }.sorted { ($0.state == .live ? 0 : 1, $0.date) < ($1.state == .live ? 0 : 1, $1.date) }
        return open.first { $0.involves(teams) } ?? open.first { leagues.contains($0.league) }
    }
    /// A day's matches: favourites first, then those that are on, then by time.
    func on(_ day: Date, teams: Set<String>, leagues: Set<String>, calendar: Calendar = .current) -> [Match] {
        let order = League.all.enumerated().reduce(into: [String: Int]()) { $0[$1.element.id] = $1.offset }
        func rank(_ m: Match) -> (Int, Int, Date, Int) {
            (m.involves(teams) ? 0 : leagues.contains(m.league) ? 1 : 2, m.state == .live ? 0 : m.state == .before ? 1 : 2, m.date, order[m.league] ?? 99)
        }
        return filter { calendar.isDate($0.date, inSameDayAs: day) }.sorted { rank($0) < rank($1) }
    }
}

/// Which channels could be showing a match.
enum MatchChannels {
    static func isSport(_ name: String) -> Bool {
        let folded = foldForSearch(name)
        return ["sport", "رياض", "سبورت", "ssc", "thmanyah", "thamanyah", "ثمانيه", "dazn", "alkass", "al kass", "الكاس"].contains { folded.contains($0) }
    }
    /// Broadcasters first, by league. The viewer still chooses, because rights change.
    static func rank(_ name: String, league: String) -> Int {
        let folded = foldForSearch(name), saudi = league.hasPrefix("ksa")
        let local = ["thmanyah", "thamanyah", "ثمانيه", "ssc"].contains { folded.contains($0) }
        if saudi, local { return 0 }
        if Network.bein.matches(name) { return saudi ? 2 : 0 }
        if local { return 1 }
        return league.hasPrefix("eng") && Network.sky.matches(name) ? 1 : 3
    }
    /// True when a programme's title names one of the teams.
    static func names(_ match: Match, in title: String) -> Bool {
        let folded = foldForSearch(title)
        return [match.home, match.away].contains { team in
            [team.name, ClubNames.arabic(team.name)].contains { full in let n = foldForSearch(full); return n.count > 3 && folded.contains(n) }
        }
    }
}
