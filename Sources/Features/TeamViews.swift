import SwiftUI

private var arabic: Bool { AppLanguage.current == .arabic }

/// A club's own crest in its own colours. The few that are black use the club's light version, which stays visible here.
struct Crest: View {
    let team: Team
    let size: CGFloat
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            if let image { Image(uiImage: image).resizable().scaledToFit().transition(.opacity) } else { Image(systemName: "shield.fill").resizable().scaledToFit().foregroundStyle(.white.opacity(0.12)).padding(size * 0.12) }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.4), radius: size * 0.08, y: size * 0.04)
        .task(id: team.logo) {
            guard let url = team.logo.flatMap(URL.init(string:)) else { return }
            var loaded = await ImageLoader.shared.image(url, maxPixel: 300)
            if let first = loaded?.cgImage, let dark = team.darkLogo.flatMap(URL.init(string:)), await Task.detached(operation: { Self.isBlack(first) }).value { loaded = await ImageLoader.shared.image(dark, maxPixel: 300) ?? loaded }
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { image = loaded } }
        }
        .accessibilityHidden(true)
    }
    nonisolated private static func isBlack(_ image: CGImage) -> Bool {
        let n = 24
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        var sum = 0, count = 0
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 200 { sum += Int(max(px[i], px[i + 1], px[i + 2])); count += 1 }
        return count > 0 && sum / count < 45
    }
}

private struct LeagueMark: View {
    let link: String
    @State private var image: UIImage?
    var body: some View {
        ZStack { if let image { Image(uiImage: image).resizable().scaledToFit() } }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: link) { if let url = URL(string: link) { image = await ImageLoader.shared.image(url, maxPixel: 160) } }
            .accessibilityHidden(true)
    }
}

func matchDay(_ date: Date) -> String {
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return L("اليوم", "Today") }
    if calendar.isDateInTomorrow(date) { return L("غدًا", "Tomorrow") }
    return date.formatted(.dateTime.weekday(.wide).day().month().locale(AppLanguage.current.locale))
}

/// The follower's teams on the channels page: crest, next match and the channels showing it.
struct TeamBlock: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var picking = false
    @State private var chosen: String?
    private var store: FootballStore { .shared }
    var body: some View {
        let teams = app.user.teams, team = teams.first { $0.id == chosen } ?? teams.first
        VStack(spacing: 12) {
            if let team {
                HStack(spacing: 10) {
                    Text(teams.count > 1 ? L("فرقي", "My teams") : L("فريقي", "My team")).font(.ta(.title3, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    ForEach(teams.prefix(4)) { t in
                        Button { withAnimation(.smooth(duration: 0.25)) { chosen = t.id } } label: {
                            Crest(team: t, size: 28).frame(width: 42, height: 42).glass(Circle(), tint: t.id == team.id && teams.count > 1 ? TA.accent.opacity(0.35) : nil, interactive: true).contentShape(Circle())
                        }
                        .buttonStyle(.plain).accessibilityLabel(t.title(arabic: arabic)).accessibilityAddTraits(t.id == team.id ? .isSelected : [])
                    }
                    Button { picking = true } label: { Image(systemName: "plus").font(.ta(.subheadline, .bold)).frame(width: 42, height: 42).glass(Circle(), interactive: true).contentShape(Circle()) }
                        .buttonStyle(.plain).accessibilityLabel(L("اختيار الفرق", "Choose teams"))
                }
                .padding(.horizontal, 18)
                if let match = store.next(team) { MatchCard(match: match, team: team).id(match.id) } else { waiting(team) }
            } else { invite }
        }
        .foregroundStyle(TA.text)
        .task(id: "\(team?.id ?? "")\(phase == .active)") {
            guard let team, phase == .active else { return }
            // Often while a match is on, else only when the list is old.
            while !Task.isCancelled { await store.refresh(team); try? await Task.sleep(for: .seconds(45)) }
        }
        .sheet(isPresented: $picking) { TeamPicker() }
    }
    private var invite: some View {
        Button { picking = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "soccerball").font(.system(size: 30)).foregroundStyle(TA.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("اختر فريقك", "Choose your team")).font(.ta(.headline, .bold))
                    Text(L("تطلع لك مباراته والقنوات اللي تنقلها من اشتراكك", "See its next match and which of your channels show it")).font(.ta(.footnote)).foregroundStyle(TA.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.ta(.footnote, .bold)).foregroundStyle(TA.muted)
            }
            .multilineTextAlignment(.leading).padding(18).glassCard(26, interactive: true).contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(PressStyle()).padding(.horizontal, 16)
    }
    private func waiting(_ team: Team) -> some View {
        HStack(spacing: 14) {
            Crest(team: team, size: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(team.title(arabic: arabic)).font(.ta(.headline, .bold))
                Text(store.knows(team) ? L("ما في مباراة معلنة له حاليًا", "No match announced yet") : store.failed.contains(team.id) ? L("ما قدرنا نجيب المباريات، نحاول مرة ثانية", "Couldn't load matches, trying again") : L("نجيب مباراته…", "Finding its next match…")).font(.ta(.footnote)).foregroundStyle(TA.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(18).glassCard(26).padding(.horizontal, 16)
    }
}

/// Both crests, the time or the score, and the channels to press.
struct MatchCard: View {
    let match: Match
    var team: Team?
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text(League.title(match, arabic: arabic)).font(.ta(.footnote, .semibold)).foregroundStyle(TA.muted).lineLimit(1)
                Spacer()
                if let team {
                    NavigationLink(value: team) { HStack(spacing: 5) { Text(L("كل المباريات", "All matches")); Image(systemName: "chevron.forward").font(.ta(.caption2, .bold)) }.font(.ta(.footnote, .semibold)).foregroundStyle(TA.accent).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            }
            HStack(alignment: .top, spacing: 6) { side(match.home); middle.frame(minWidth: 96).padding(.top, 10); side(match.away) }
            CarrierList(match: match)
        }
        .foregroundStyle(TA.text).padding(18).glassCard(28).padding(.horizontal, 16)
    }
    private func side(_ team: Team) -> some View {
        VStack(spacing: 9) { Crest(team: team, size: 68); Text(team.title(arabic: arabic)).font(.ta(.callout, .bold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8) }
            .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
    private var middle: some View {
        VStack(spacing: 5) {
            switch match.state {
            case .live, .over:
                HStack(spacing: 8) { Text(match.homeScore ?? "0"); Text(verbatim: "-").opacity(0.5); Text(match.awayScore ?? "0") }.font(.system(size: 32, weight: .heavy, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                HStack(spacing: 5) {
                    if match.state == .live { Circle().fill(TA.live).frame(width: 7, height: 7) }
                    Text(match.state == .over ? L("انتهت", "Full time") : match.clock == "HT" ? L("استراحة", "Half-time") : L("مباشر \(match.clock)", "Live \(match.clock)"))
                }
                .font(.ta(.caption, .bold))
            case .before:
                Text(match.timed ? hour(match.date) : L("الوقت لم يحدد", "Time to be set")).font(.ta(match.timed ? .title2 : .footnote, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(matchDay(match.date)).font(.ta(.caption, .semibold)).foregroundStyle(TA.muted).multilineTextAlignment(.center)
                if match.timed, match.date.timeIntervalSinceNow < 86400 { TimelineView(.periodic(from: .now, by: 30)) { c in Text(left(c.date)).font(.ta(.caption, .bold)).foregroundStyle(TA.accent) } }
            case .off: Text(L("تأجلت", "Postponed")).font(.ta(.callout, .bold)).foregroundStyle(TA.star)
            }
        }
        .accessibilityElement(children: .combine)
    }
    private func left(_ now: Date) -> String {
        let m = Int(match.date.timeIntervalSince(now) / 60)
        if m <= 0 { return L("بدأت", "Started") }
        return m >= 60 ? L("باقي \(m / 60) س و\(m % 60) د", "in \(m / 60)h \(m % 60)m") : L("باقي \(m) دقيقة", "in \(m) min")
    }
}

/// The viewer's own channels for a match. Pressing one plays it.
struct CarrierList: View {
    let match: Match
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var found: [Carrier]?
    var body: some View {
        let sure = (found ?? []).filter(\.sure), usual = (found ?? []).filter { !$0.sure }
        VStack(alignment: .leading, spacing: 10) {
            if found == nil {
                HStack(spacing: 9) { ProgressView(); Text(L("ندور على القناة الناقلة في اشتراكك…", "Looking for the channel in your subscription…")) }.font(.ta(.footnote)).foregroundStyle(TA.muted).frame(maxWidth: .infinity, minHeight: 50)
            } else if sure.isEmpty, usual.isEmpty {
                Text(L("ما لقينا قناة تنقلها في اشتراكك. ممكن يتحدث دليل القنوات قرب المباراة.", "We couldn't find a channel for it in your subscription. The guide may be updated closer to the match.")).font(.ta(.footnote)).foregroundStyle(TA.muted)
                NavigationLink(value: ChannelShelf.genre(.sport)) { Label(L("كل القنوات الرياضية", "All sports channels"), systemImage: "soccerball").font(.ta(.subheadline, .semibold)).frame(maxWidth: .infinity, minHeight: 46).background(TA.row, in: Capsule()).contentShape(Capsule()) }.buttonStyle(.plain)
            }
            if !sure.isEmpty {
                Label(L("تنقل المباراة", "Showing the match"), systemImage: "checkmark.seal.fill").font(.ta(.footnote, .bold)).foregroundStyle(TA.accent)
                ForEach(sure) { carrier in
                    Button { play(carrier.entry, (found ?? []).map(\.entry), app, player) } label: {
                        HStack(spacing: 12) {
                            ChannelLogo(link: carrier.entry.logo, size: 46)
                            VStack(alignment: .leading, spacing: 4) { Text(carrier.entry.title).font(.ta(.callout, .bold)).lineLimit(1); Text(carrier.entry.qualities.map(\.title).joined(separator: " · ")).font(.ta(.caption2)).foregroundStyle(TA.muted) }
                            Spacer(minLength: 0)
                            Image(systemName: "play.fill").foregroundStyle(TA.accentInk).frame(width: 40, height: 40).background(TA.accent, in: Circle())
                        }
                        .padding(9).background(TA.row, in: RoundedRectangle(cornerRadius: 20, style: .continuous)).contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .buttonStyle(PressStyle()).accessibilityElement(children: .combine)
                }
            }
            if !usual.isEmpty {
                Text(sure.isEmpty ? L("عادة تنقل هذي البطولة", "Usually shows this competition") : L("قنوات ثانية تنقل البطولة", "Others with this competition")).font(.ta(.footnote, .semibold)).foregroundStyle(TA.muted)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(usual) { carrier in
                            Button { play(carrier.entry, (found ?? []).map(\.entry), app, player) } label: {
                                VStack(spacing: 6) { ChannelLogo(link: carrier.entry.logo, size: 54); Text(carrier.entry.title).font(.ta(.caption2, .semibold)).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true).minimumScaleFactor(0.8).frame(width: 84) }.contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle()).accessibilityElement(children: .combine)
                        }
                    }
                }
                .frame(height: 100)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(match.id)|\(app.live.revision)") {
            guard !app.live.snapshot.items.isEmpty else { return }
            // Panels fill in their guides as a match comes closer, so an open page looks again.
            while !Task.isCancelled {
                let made = await CarrierFinder.find(match, app: app)
                if Task.isCancelled { return }
                withAnimation(.smooth) { found = made }
                try? await Task.sleep(for: .seconds(1860))
            }
        }
    }
}

/// Every announced match of one team. Opening one shows its channels.
struct TeamPage: View {
    let team: Team
    @State private var open: String?
    private var store: FootballStore { .shared }
    var body: some View {
        let list = store.coming(team)
        ScrollView {
            LazyVStack(spacing: 12) {
                Crest(team: team, size: 96).padding(.vertical, 8)
                if list.isEmpty { EmptyNote(icon: "calendar", title: L("ما في مباراة معلنة له حاليًا", "No match announced yet")) }
                ForEach(list) { match in
                    if (open ?? list.first?.id) == match.id { MatchCard(match: match) } else {
                        Button { withAnimation(.smooth) { open = match.id } } label: {
                            HStack(spacing: 10) {
                                Crest(team: match.home, size: 34); Crest(team: match.away, size: 34)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(verbatim: "\(match.home.title(arabic: arabic)) × \(match.away.title(arabic: arabic))").font(.ta(.subheadline, .bold)).lineLimit(1).minimumScaleFactor(0.8)
                                    Text(verbatim: "\(matchDay(match.date))\(match.timed ? " · \(hour(match.date))" : "") · \(League.title(match, arabic: arabic))").font(.ta(.caption)).foregroundStyle(TA.muted).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.down").font(.ta(.caption, .bold)).foregroundStyle(TA.muted)
                            }
                            .foregroundStyle(TA.text).padding(14).glassCard(22, interactive: true).contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(PressStyle()).padding(.horizontal, 16)
                    }
                }
            }
            .padding(.vertical, 10)
        }
        .refreshable { await Task { await store.refresh(team, force: true) }.value }
        .task { await store.refresh(team) }
        .screenBackground()
        .navigationTitle(team.title(arabic: arabic)).toolbarTitleDisplayMode(.inline)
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
        // Searching looks through every league that has loaded.
        let pool = words.isEmpty ? store.clubs[league.id] ?? [] : League.all.flatMap { store.clubs[$0.id] ?? [] }.reduce(into: (seen: Set<String>(), out: [Team]())) { if $0.seen.insert($1.id).inserted { $0.out.append($1) } }.out
        let shown = words.isEmpty ? pool : pool.filter { foldForSearch($0.name).contains(words) || foldForSearch($0.title(arabic: true)).contains(words) }
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if !app.user.teams.isEmpty { SectionTitle(title: L("فرقي", "My teams")); grid(app.user.teams) }
                    if words.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10) { ForEach(League.all) { card($0) } }.padding(.horizontal, 18) }
                        SectionTitle(title: league.title(arabic: arabic))
                    }
                    if shown.isEmpty {
                        if !words.isEmpty { EmptyNote(icon: "magnifyingglass", title: L("ما لقينا فريقًا بهذا الاسم", "No team has that name")) } else if store.failedLeagues.contains(league.id) {
                            EmptyNote(icon: "wifi.exclamationmark", title: L("ما قدرنا نجيب الفرق", "Couldn't load the teams"), action: (L("حاول مرة ثانية", "Try again"), { Task { await store.loadClubs(league.id) } }))
                        } else { ProgressView().controlSize(.large).padding(40) }
                    }
                    grid(shown)
                }
                .padding(.vertical, 14)
            }
            .scrollDismissesKeyboard(.immediately)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: L("ابحث عن فريق", "Find a team"))
            .navigationTitle(L("اختر فريقك", "Choose your team")).toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
        }
        .foregroundStyle(TA.text).glassSheet()
        .task(id: league) { await store.loadClubs(league.id) }
        .task(id: words.isEmpty) { if !words.isEmpty { await withTaskGroup(of: Void.self) { group in for l in League.all { group.addTask { await store.loadClubs(l.id) } } } } }
        .sensoryFeedback(.selection, trigger: app.user.teams)
    }
    private func card(_ l: League) -> some View {
        Button { withAnimation(.smooth(duration: 0.2)) { league = l } } label: {
            VStack(spacing: 7) {
                Group { if l.emblem > 0 { LeagueMark(link: l.logo) } else { Image(systemName: "trophy.fill").font(.system(size: 26)).foregroundStyle(TA.star) } }.frame(width: 42, height: 42)
                Text(l.title(arabic: arabic)).font(.ta(.caption, .semibold)).multilineTextAlignment(.center).lineLimit(2).frame(height: 34)
            }
            .padding(10).frame(width: 106, height: 112)
            .background(league == l ? TA.accent.opacity(0.28) : TA.row, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(league == l ? TA.accent : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain).accessibilityAddTraits(league == l ? .isSelected : [])
    }
    private func grid(_ teams: [Team]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 11)], spacing: 11) {
            ForEach(teams) { team in
                let on = app.user.teams.contains { $0.id == team.id }
                Button { withAnimation(.smooth(duration: 0.2)) { app.toggleTeam(team) } } label: {
                    VStack(spacing: 8) { Crest(team: team, size: 56); Text(team.title(arabic: arabic)).font(.ta(.footnote, .semibold)).lineLimit(1).minimumScaleFactor(0.75) }
                        .padding(.vertical, 14).padding(.horizontal, 6).frame(maxWidth: .infinity)
                        .background(on ? TA.accent.opacity(0.28) : TA.row, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(alignment: .topTrailing) { if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(TA.accent).padding(9) } }
                        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
    }
}
