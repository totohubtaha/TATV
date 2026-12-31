import SwiftUI

private var arabic: Bool { AppLanguage.current == .arabic }

extension Color {
    init?(hex: String?) {
        guard let hex, hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}

/// The club's own crest, in its own colours.
struct Crest: View {
    let team: Team
    let size: CGFloat
    @State private var image: UIImage?
    var body: some View {
        ZStack { if let image { Image(uiImage: image).resizable().scaledToFit().transition(.opacity) } else { Image(systemName: "shield.lefthalf.filled").resizable().scaledToFit().foregroundStyle(.white.opacity(0.25)).padding(size * 0.14) } }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.45), radius: size * 0.08, y: size * 0.04)
            .task(id: team.logo) {
                guard let url = team.logo.flatMap(URL.init(string:)) else { return }
                let loaded = await ImageLoader.shared.image(url, maxPixel: 300)
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { image = loaded } }
            }
            .accessibilityHidden(true)
    }
}

/// The two clubs' colours meeting in the middle, darkened so white crests and text stay clear.
private struct ClubColours: View {
    let match: Match
    var body: some View {
        let a = Color(hex: match.home.color) ?? TA.indigo, b = Color(hex: match.away.color) ?? TA.second
        ZStack {
            Color(white: 0.09)
            LinearGradient(stops: [.init(color: a.opacity(0.75), location: 0), .init(color: a.opacity(0.35), location: 0.46), .init(color: b.opacity(0.35), location: 0.54), .init(color: b.opacity(0.75), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
            LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.62)], startPoint: .top, endPoint: .bottom)
        }
    }
}

private struct LeagueMark: View {
    let league: String
    var size: CGFloat = 26
    var body: some View {
        if let league = League.find(league), league.emblem > 0 { RemoteMark(link: league.logo).frame(width: size, height: size).accessibilityLabel(league.title(arabic: arabic)) }
    }
}
/// A small transparent picture that shows nothing until it has loaded.
private struct RemoteMark: View {
    let link: String
    @State private var image: UIImage?
    var body: some View {
        ZStack { if let image { Image(uiImage: image).resizable().scaledToFit() } }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: link) { if let url = URL(string: link) { image = await ImageLoader.shared.image(url, maxPixel: 160) } }
    }
}

func matchDay(_ date: Date) -> String {
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return L("اليوم", "Today") }
    if calendar.isDateInTomorrow(date) { return L("غدًا", "Tomorrow") }
    if calendar.isDateInYesterday(date) { return L("أمس", "Yesterday") }
    return date.formatted(.dateTime.weekday(.wide).day().month().locale(AppLanguage.current.locale))
}
private func hour(_ date: Date) -> String { date.formatted(.dateTime.hour().minute().locale(AppLanguage.current.locale)) }

/// "Today | 3:40", the running minute, or that it is over. Tapping the bell sets a reminder.
private struct MatchPill: View {
    let match: Match
    private var reminders: Reminders { .shared }
    var body: some View {
        switch match.state {
        case .before where !match.timed:
            Text(L("\(matchDay(match.date)) | الوقت لم يحدد", "\(matchDay(match.date)) | Time to be set")).font(.ta(.footnote, .semibold)).lineLimit(1).padding(.horizontal, 12).frame(height: 32).glass(Capsule(), tint: .black.opacity(0.25))
        case .before:
            let on = reminders.scheduled.contains(Reminders.id(match))
            Button { Task { await reminders.toggle(match) } } label: {
                HStack(spacing: 7) {
                    Image(systemName: on ? "bell.fill" : "bell").foregroundStyle(on ? TA.star : .white).contentTransition(.symbolEffect(.replace))
                    Text(verbatim: "\(matchDay(match.date)) | \(hour(match.date))")
                }
                .font(.ta(.footnote, .semibold)).lineLimit(1).padding(.horizontal, 12).frame(height: 32).glass(Capsule(), tint: .black.opacity(0.25), interactive: true).contentShape(Capsule())
            }
            .buttonStyle(.plain).sensoryFeedback(.selection, trigger: on)
            .accessibilityLabel(on ? L("إلغاء التذكير", "Remove reminder") : L("ذكّرني بالمباراة، \(matchDay(match.date)) \(hour(match.date))", "Remind me, \(matchDay(match.date)) \(hour(match.date))"))
        case .live:
            HStack(spacing: 6) {
                Circle().fill(TA.live).frame(width: 8, height: 8)
                Text(match.clock == "HT" ? L("استراحة", "Half-time") : L("مباشر \(match.clock)", "Live \(match.clock)"))
            }
            .font(.ta(.footnote, .bold)).padding(.horizontal, 12).frame(height: 32).glass(Capsule(), tint: TA.live.opacity(0.25))
        case .over: Text(L("انتهت", "Full time")).font(.ta(.footnote, .semibold)).padding(.horizontal, 12).frame(height: 32).glass(Capsule(), tint: .black.opacity(0.25))
        case .off: Text(L("تأجلت", "Postponed")).font(.ta(.footnote, .semibold)).foregroundStyle(TA.star).padding(.horizontal, 12).frame(height: 32).glass(Capsule(), tint: .black.opacity(0.25))
        }
    }
}

private struct ScoreLine: View {
    let match: Match
    var size: CGFloat = 26
    var body: some View {
        if match.state == .live || match.state == .over, let a = match.homeScore, let b = match.awayScore {
            HStack(spacing: 7) { Text(a); Text(verbatim: "-").opacity(0.5); Text(b) }.font(.system(size: size, weight: .heavy, design: .rounded)).monospacedDigit().contentTransition(.numericText())
        } else { Text(verbatim: "×").font(.system(size: size * 0.8, weight: .semibold)).opacity(0.45) }
    }
}

/// A match in a row: time and league above, crests and names below.
struct MatchCard: View {
    let match: Match
    var width: CGFloat? = 246
    @State private var open = false
    var body: some View {
        VStack(spacing: 0) {
            HStack { MatchPill(match: match); Spacer(); LeagueMark(league: match.league) }
            Spacer(minLength: 6)
            HStack(alignment: .center, spacing: 4) {
                side(match.home); ScoreLine(match: match).fixedSize(); side(match.away)
            }
        }
        .padding(12).frame(width: width, height: 168).frame(maxWidth: width == nil ? .infinity : nil)
        .foregroundStyle(.white)
        .background { ClubColours(match: match).onTapGesture { open = true } }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.13)).allowsHitTesting(false))
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: L("القنوات", "Channels")) { open = true }
        .sheet(isPresented: $open) { MatchSheet(match: match) }
    }
    private func side(_ team: Team) -> some View {
        VStack(spacing: 7) {
            Crest(team: team, size: 50)
            Text(team.title(arabic: arabic)).font(.ta(.footnote, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity).allowsHitTesting(false)
    }
}

/// The favourite team's match, with the time left counted down.
struct MyMatchCard: View {
    let match: Match
    @State private var open = false
    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                LeagueMark(league: match.league, size: 24)
                Text(League.find(match.league)?.title(arabic: arabic) ?? "").font(.ta(.subheadline, .semibold)).lineLimit(1)
                Spacer()
                MatchPill(match: match)
            }
            HStack(alignment: .top, spacing: 6) {
                side(match.home); ScoreLine(match: match, size: 40).fixedSize().padding(.top, 18); side(match.away)
            }
            if match.state == .before, match.timed { Countdown(to: match.date) }
            Button { open = true } label: { ShowcaseLabel(title: match.state == .live ? L("شاهد الآن", "Watch now") : L("القنوات الناقلة", "Channels"), icon: match.state == .live ? "play.fill" : "tv") }
                .buttonStyle(.plain).frame(maxWidth: 230)
        }
        .padding(18).foregroundStyle(.white)
        .background { ClubColours(match: match) }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.15)).allowsHitTesting(false))
        .padding(.horizontal, 16)
        .sheet(isPresented: $open) { MatchSheet(match: match) }
    }
    private func side(_ team: Team) -> some View {
        VStack(spacing: 9) {
            Crest(team: team, size: 80)
            Text(team.title(arabic: arabic)).font(.ta(.headline, .bold)).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

private struct Countdown: View {
    let to: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(0, Int(to.timeIntervalSince(context.date)))
            if left == 0 { Text(L("تبدأ الآن", "Kicking off")).font(.ta(.headline, .bold)) } else {
                HStack(spacing: 8) {
                    if left >= 86400 { box(left / 86400, L("يوم", "days")) }
                    box(left / 3600 % 24, L("ساعة", "hours")); box(left / 60 % 60, L("دقيقة", "min")); box(left % 60, L("ثانية", "sec"))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("باقي \(left / 86400) يوم و\(left / 3600 % 24) ساعة و\(left / 60 % 60) دقيقة", "\(left / 86400) days, \(left / 3600 % 24) hours and \(left / 60 % 60) minutes left"))
            }
        }
    }
    private func box(_ value: Int, _ name: String) -> some View {
        VStack(spacing: 1) {
            Text(verbatim: String(format: "%02d", value)).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText(countsDown: true)).animation(.smooth(duration: 0.3), value: value)
            Text(name).font(.ta(.caption2)).opacity(0.7)
        }
        .frame(width: 62, height: 58).glass(RoundedRectangle(cornerRadius: 17, style: .continuous), tint: .black.opacity(0.2), clear: true)
    }
}

/// Invites someone who hasn't chosen a team yet.
struct PickTeamCard: View {
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "soccerball.inverse").font(.system(size: 30)).foregroundStyle(TA.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("اختر فريقك أو دوريك", "Choose your team or league")).font(.ta(.headline, .bold))
                    Text(L("وتطلع لك مباراته هنا مع الوقت المتبقي", "Its next match shows here with a countdown")).font(.ta(.footnote)).foregroundStyle(TA.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.ta(.footnote, .bold)).foregroundStyle(TA.muted)
            }
            .multilineTextAlignment(.leading).foregroundStyle(TA.text).padding(18).glassCard(26, interactive: true).contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(PressStyle()).padding(.horizontal, 16)
        .sheet(isPresented: $open) { TeamPicker() }
    }
}

/// The favourite's card and the day's matches, on the home screen.
struct SportShelf: View {
    @Environment(AppModel.self) private var app
    let showAll: () -> Void
    private var store: FootballStore { .shared }
    var body: some View {
        let teams = Set(app.user.teams.map(\.id)), leagues = Set(app.user.leagues)
        let mine = store.matches.featured(teams: teams, leagues: leagues)
        let today = store.matches.on(.now, teams: teams, leagues: leagues).filter { $0.id != mine?.id }
        // On a day without matches the next ones take the row.
        let next = today.isEmpty ? Array(store.matches.filter { $0.state == .before && $0.date > .now && $0.id != mine?.id }.sorted { $0.date < $1.date }.prefix(12)) : today
        VStack(spacing: 22) {
            if let mine { MyMatchCard(match: mine) } else if teams.isEmpty, leagues.isEmpty { PickTeamCard() }
            if !next.isEmpty {
                VStack(spacing: 12) {
                    Button(action: showAll) {
                        HStack(spacing: 6) { Text(today.isEmpty ? L("المباريات القادمة", "Upcoming matches") : L("مباريات اليوم", "Today's matches")); Image(systemName: "chevron.forward").font(.ta(.footnote, .bold)).foregroundStyle(TA.muted); Spacer() }
                            .font(.ta(.title3, .bold)).foregroundStyle(TA.text).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(.horizontal, 18)
                    ScrollView(.horizontal, showsIndicators: false) { LazyHStack(spacing: 14) { ForEach(next.prefix(30)) { MatchCard(match: $0) } }.padding(.horizontal, 18) }
                }
            }
        }
        .modifier(FootballUpdates())
    }
}

/// Loads scores while the view is on screen, often when something is being played.
private struct FootballUpdates: ViewModifier {
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content.task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                await FootballStore.shared.refresh()
                try? await Task.sleep(for: .seconds(50))
            }
        }
    }
}

/// Every match from yesterday to ten days ahead.
struct MatchesPage: View {
    @Environment(AppModel.self) private var app
    @State private var offset = 0
    @State private var league: String?
    @State private var picking = false
    private var store: FootballStore { .shared }
    var body: some View {
        let teams = Set(app.user.teams.map(\.id)), leagues = Set(app.user.leagues)
        let day = Calendar.current.date(byAdding: .day, value: offset, to: .now) ?? .now
        let all = store.matches.on(day, teams: teams, leagues: leagues)
        let shown = league.map { id in all.filter { $0.league == id } } ?? all
        let present = League.all.filter { l in all.contains { $0.league == l.id } }
        VStack(spacing: 18) {
            if let mine = store.matches.featured(teams: teams, leagues: leagues) { MyMatchCard(match: mine) } else if teams.isEmpty, leagues.isEmpty { PickTeamCard() }
            strip {
                ForEach(-1..<10) { i in
                    let date = Calendar.current.date(byAdding: .day, value: i, to: .now) ?? .now
                    Chip(title: matchDay(date), selected: i == offset) { withAnimation(.smooth(duration: 0.25)) { offset = i; league = nil } }
                }
            }
            if present.count > 1 {
                strip {
                    Chip(title: L("كل الدوريات", "All leagues"), selected: league == nil) { withAnimation(.smooth(duration: 0.25)) { league = nil } }
                    ForEach(present) { l in Chip(title: l.title(arabic: arabic), selected: league == l.id) { withAnimation(.smooth(duration: 0.25)) { league = l.id } } }
                }
            }
            if shown.isEmpty {
                if store.matches.isEmpty, !store.failed { ProgressView().controlSize(.large).padding(.top, 60) } else if store.failed, store.matches.isEmpty {
                    EmptyNote(icon: "wifi.exclamationmark", title: L("ما قدرنا نجيب المباريات", "Couldn't load the matches"), action: (L("حاول مرة ثانية", "Try again"), { Task { await store.refresh(force: true) } }))
                } else { EmptyNote(icon: "soccerball", title: L("ما في مباريات بهذا اليوم", "No matches on this day")) }
            }
            LazyVStack(spacing: 12) { ForEach(shown) { MatchCard(match: $0, width: nil) } }.padding(.horizontal, 16)
            Button { picking = true } label: { PrimaryLabel(title: L("فرقي ودورياتي", "My teams and leagues"), icon: "star.fill") }.buttonStyle(.plain).padding(.horizontal, 60)
        }
        .modifier(FootballUpdates())
        .sheet(isPresented: $picking) { TeamPicker() }
    }
    private func strip(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView(.horizontal, showsIndicators: false) { GlassGroup(spacing: 6) { HStack(spacing: 8) { content() }.padding(.horizontal, 18).padding(.vertical, 3) } }
    }
}

/// Where to watch a match. Channels whose guide names a team come first.
struct MatchSheet: View {
    let match: Match
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var channels: [Channel]?
    @State private var named = Set<Int>()
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 10) {
                    HStack(alignment: .top) {
                        side(match.home)
                        VStack(spacing: 8) { ScoreLine(match: match, size: 34); Text(match.state == .before ? "\(matchDay(match.date))\n\(match.timed ? hour(match.date) : L("الوقت لم يحدد", "Time to be set"))" : match.state == .live ? L("مباشر \(match.clock)", "Live \(match.clock)") : "").font(.ta(.footnote)).foregroundStyle(TA.muted).multilineTextAlignment(.center) }.padding(.top, 12)
                        side(match.away)
                    }
                    if let venue = match.venue { Label(venue, systemImage: "mappin.and.ellipse").font(.ta(.footnote)).foregroundStyle(TA.muted) }
                    if Reminders.shared.denied { Label(L("الإشعارات مقفلة. فعّلها لتطبيق TA TV من إعدادات الآيفون.", "Notifications are off. Turn them on for TA TV in iPhone Settings."), systemImage: "bell.slash").font(.ta(.footnote)).foregroundStyle(TA.star) }
                    let sure = (channels ?? []).filter { named.contains($0.id) }, others = (channels ?? []).filter { !named.contains($0.id) }
                    if !sure.isEmpty { SectionTitle(title: L("في دليل القناة", "In the channel's guide")).padding(.top, 8); ForEach(sure) { row($0) } }
                    if !others.isEmpty {
                        SectionTitle(title: L("قنوات رياضية في اشتراكك", "Sports channels you have")).padding(.top, 8)
                        ForEach(others.prefix(60)) { row($0) }
                    }
                    if channels == nil { ProgressView().padding(40) } else if channels?.isEmpty == true { EmptyNote(icon: "tv", title: L("ما لقينا قنوات رياضية في اشتراكك", "Your subscription has no sports channels")) }
                }
                .padding(16)
            }
            .navigationTitle(League.find(match.league)?.title(arabic: arabic) ?? "").toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
            .navigationDestination(for: Channel.self) { GuideView(channel: $0) }
        }
        .foregroundStyle(TA.text).glassSheet()
        .task {
            let live = app.live.snapshot, league = match.league
            let found = await Task.detached(priority: .userInitiated) {
                live.items.filter { !Network.isDivider($0.name) && MatchChannels.isSport($0.name) }.enumerated()
                    .sorted { (MatchChannels.rank($0.element.name, league: league), $0.offset) < (MatchChannels.rank($1.element.name, league: league), $1.offset) }.map(\.element)
            }.value
            channels = found
            for channel in found.prefix(24) {
                if Task.isCancelled { return }
                let guide = await app.guide(for: channel.id)
                if guide.contains(where: { MatchChannels.names(match, in: $0.title) && $0.end > match.date && $0.start < match.date.addingTimeInterval(7200) }) { withAnimation(.smooth) { _ = named.insert(channel.id) } }
            }
        }
    }
    private func row(_ channel: Channel) -> some View {
        ChannelRow(channel: channel) { dismiss(); player.play(channel.playItem, queue: (channels ?? []).map(\.playItem), app: app) }
    }
    private func side(_ team: Team) -> some View {
        VStack(spacing: 8) { Crest(team: team, size: 72); Text(team.title(arabic: arabic)).font(.ta(.callout, .bold)).multilineTextAlignment(.center).lineLimit(2) }.frame(maxWidth: .infinity)
    }
}

struct TeamPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var league = League.all[0]
    @State private var text = ""
    private var store: FootballStore { .shared }
    var body: some View {
        let words = foldForSearch(text)
        // Searching looks through every league that has been loaded.
        let pool = words.isEmpty ? store.clubs[league.id] ?? [] : League.all.flatMap { store.clubs[$0.id] ?? [] }.reduce(into: [Team]()) { if !$0.map(\.id).contains($1.id) { $0.append($1) } }
        let shown = words.isEmpty ? pool : pool.filter { foldForSearch($0.name).contains(words) || foldForSearch($0.title(arabic: true)).contains(words) }
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    if !app.user.teams.isEmpty {
                        SectionTitle(title: L("فرقي", "My teams"))
                        grid(app.user.teams)
                    }
                    if words.isEmpty {
                        SectionTitle(title: L("الدوريات", "Leagues"))
                        ScrollView(.horizontal, showsIndicators: false) {
                            GlassGroup(spacing: 6) { HStack(spacing: 10) { ForEach(League.all) { card($0) } }.padding(.horizontal, 18).padding(.vertical, 3) }
                        }
                        SectionTitle(title: league.title(arabic: arabic))
                    }
                    if shown.isEmpty {
                        if words.isEmpty { ProgressView().padding(30) } else { EmptyNote(icon: "magnifyingglass", title: L("ما لقينا فريقًا بهذا الاسم", "No team has that name")) }
                    }
                    grid(shown)
                }
                .padding(.vertical, 14)
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: L("ابحث عن فريق", "Find a team"))
            .navigationTitle(L("فرقي ودورياتي", "My teams and leagues")).toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
        }
        .foregroundStyle(TA.text).glassSheet()
        .task(id: league) { await store.loadClubs(league.id) }
        .task(id: words.isEmpty) { if !words.isEmpty { await withTaskGroup(of: Void.self) { group in for l in League.all { group.addTask { await store.loadClubs(l.id) } } } } }
        .sensoryFeedback(.selection, trigger: app.user.teams)
    }
    private func card(_ l: League) -> some View {
        let on = app.user.leagues.contains(l.id)
        return Button { withAnimation(.smooth(duration: 0.2)) { league = l } } label: {
            VStack(spacing: 7) {
                Group { if l.emblem > 0 { RemoteMark(link: l.logo) } else { Image(systemName: "trophy.fill").font(.system(size: 28)).foregroundStyle(TA.star) } }.frame(width: 46, height: 46)
                Text(l.title(arabic: arabic)).font(.ta(.caption, .semibold)).multilineTextAlignment(.center).lineLimit(2).frame(height: 32)
            }
            .padding(10).frame(width: 112, height: 116)
            .glassCard(24, tint: league == l ? TA.accent.opacity(0.3) : nil, interactive: true)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button { app.toggleLeague(l.id) } label: { Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? TA.star : TA.muted).frame(width: 40, height: 40).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel(on ? L("إزالة \(l.ar) من المفضلة", "Unfollow \(l.en)") : L("متابعة \(l.ar)", "Follow \(l.en)"))
        }
    }
    private func grid(_ teams: [Team]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 12) {
            ForEach(teams) { team in
                let on = app.user.teams.contains { $0.id == team.id }
                Button { withAnimation(.smooth(duration: 0.2)) { app.toggleTeam(team) } } label: {
                    VStack(spacing: 8) { Crest(team: team, size: 54); Text(team.title(arabic: arabic)).font(.ta(.footnote, .semibold)).lineLimit(1).minimumScaleFactor(0.75) }
                        .padding(.vertical, 14).padding(.horizontal, 6).frame(maxWidth: .infinity)
                        .glassCard(24, tint: on ? TA.accent.opacity(0.35) : nil, interactive: true)
                        .overlay(alignment: .topTrailing) { if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(TA.accent).padding(9) } }
                        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
    }
}
