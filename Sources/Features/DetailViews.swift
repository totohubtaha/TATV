import SwiftUI

private var arabic: Bool { AppLanguage.current == .arabic }

/// The frame both title pages share: a large picture melting into black, the name, and what can be done with it.
private struct TitlePage<Play: View, Extra: View, More: View>: View {
    let feature: Feature
    let picture: String?
    let wide: Bool
    let facts: [String]
    let genres: [String]
    let video: VideoFacts
    let plot: String?
    let people: [(String, String?)]
    let similar: [Feature]
    @ViewBuilder let play: Play
    @ViewBuilder let extra: Extra
    @ViewBuilder let more: More
    @Environment(AppModel.self) private var app
    @State private var whole = false
    @State private var room = false
    private let height: CGFloat = 560

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 22) {
                Color.clear.frame(height: height)
                    .overlay { SharpImage(link: picture, wide: wide) }.clipped()
                    .overlay { LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .clear, location: 0.25), .init(color: .clear, location: 0.4), .init(color: .black.opacity(0.75), location: 0.72), .init(color: .black, location: 0.97)], startPoint: .top, endPoint: .bottom) }
                    .visualEffect { view, geo in view.scaleEffect(1 + max(0, geo.frame(in: .scrollView).minY) / 560, anchor: .bottom) }
                    .overlay(alignment: .bottom) { caption }
                VStack(spacing: 14) {
                    play
                    HStack(alignment: .top, spacing: 0) {
                        let on = app.isFavorite(feature.kind, feature.number)
                        Button { withAnimation(.bouncy) { app.toggleFavorite(feature.kind, feature.number) } } label: { Tool(icon: on ? "checkmark" : "plus", title: L("قائمتي", "My list")) }
                            .buttonStyle(.plain).sensoryFeedback(.selection, trigger: on).accessibilityValue(on ? L("مضاف", "Added") : "")
                        extra
                        Button { room = true } label: { Tool(icon: "person.2.fill", title: L("شاهدوا سوا", "Together")) }.buttonStyle(.plain)
                        ShareLink(item: feature.clean) { Tool(icon: "square.and.arrow.up", title: L("مشاركة", "Share")) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                if let plot {
                    Text(plot).font(.ta(.callout)).lineSpacing(6).foregroundStyle(.white.opacity(0.85)).lineLimit(whole ? nil : 4).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
                        .contentShape(Rectangle()).onTapGesture { withAnimation(.smooth) { whole.toggle() } }
                }
                more
                let known = people.compactMap { p in p.1.map { (p.0, $0) } }
                if !known.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(known, id: \.0) { role, names in
                            VStack(alignment: .leading, spacing: 3) { Text(role).font(.ta(.footnote)).foregroundStyle(TA.muted); Text(names).font(.ta(.subheadline)).lineLimit(3) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
                }
                if !similar.isEmpty {
                    VStack(spacing: 12) {
                        Text(L("قد يعجبك أيضًا", "You may also like")).font(.ta(.title3, .bold)).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 170), spacing: 9)], spacing: 9) { ForEach(similar) { f in FeatureLink(feature: f) { PosterTile(feature: f) } } }
                    }
                    .padding(.horizontal, 18)
                }
            }
            .padding(.bottom, 34)
        }
        .ignoresSafeArea(edges: .top)
        .foregroundStyle(.white).background { Color.black.ignoresSafeArea() }
        .toolbarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .sheet(isPresented: $room) { RoomSheet() }
    }
    private var caption: some View {
        VStack(spacing: 10) {
            Text(feature.clean).font(.ta(.largeTitle, .bold)).lineLimit(3).minimumScaleFactor(0.65).multilineTextAlignment(.center)
            HStack(spacing: 9) {
                if feature.rating > 0 { HStack(spacing: 4) { Image(systemName: "star.fill").font(.ta(.caption)).foregroundStyle(TA.star); Text(feature.rating, format: .number.precision(.fractionLength(1))) }; if !facts.isEmpty { Text(verbatim: "•").opacity(0.5) } }
                Text(facts.joined(separator: "  •  ")).lineLimit(1)
            }
            .font(.ta(.subheadline, .semibold))
            if !genres.isEmpty { Text(genres.joined(separator: "  •  ")).font(.ta(.subheadline)).foregroundStyle(.white.opacity(0.7)).lineLimit(1) }
            QualityRow(facts: video)
        }
        .padding(.horizontal, 24)
    }
}
private struct Tool: View {
    let icon: String
    let title: String
    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: 48, height: 48).glass(Circle(), interactive: true)
            Text(title).font(.ta(.caption)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
        }
        .frame(maxWidth: .infinity).contentShape(Rectangle())
    }
}
private struct DownloadTool: View {
    let item: PlayItem
    var body: some View {
        VStack(spacing: 7) { DownloadButton(item: item).frame(width: 48, height: 48); Text(L("تنزيل", "Download")).font(.ta(.caption)).foregroundStyle(.white.opacity(0.75)) }.frame(maxWidth: .infinity)
    }
}
private struct WatchLabel: View {
    let title: String
    var progress: Double?
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) { Image(systemName: "play.fill"); Text(title).lineLimit(1).minimumScaleFactor(0.8) }
                .font(.ta(.headline, .bold)).foregroundStyle(.black).padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 52).glass(Capsule(), tint: .white.opacity(0.94), interactive: true).contentShape(Capsule())
            if let progress { ProgressStrip(value: progress).padding(.horizontal, 16) }
        }
    }
}

struct MovieDetail: View {
    let movie: Movie
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var info: MovieInfo?
    @State private var looked = false
    var body: some View {
        let item = movie.playItem(ext: info?.ext), saved = app.history(for: item.id).flatMap { $0.isFinished || $0.position < 15 ? nil : $0 }
        TitlePage(feature: .movie(movie), picture: info?.backdrop ?? (looked ? movie.poster : nil), wide: info?.backdrop != nil,
                  facts: [info?.year ?? "", info.map { $0.duration > 0 ? length($0.duration) : "" } ?? ""].filter { !$0.isEmpty }, genres: Titles.genres(info?.genre, arabic: arabic), video: (info?.video ?? VideoFacts()).merged(VideoFacts(name: movie.name)), plot: info?.plot,
                  people: [(L("بطولة", "Cast"), info?.cast), (L("إخراج", "Director"), info?.director)],
                  similar: similar) {
            Button { player.play(item, app: app) } label: { WatchLabel(title: saved.map { L("أكمل من \(clock($0.position))", "Resume from \(clock($0.position))") } ?? L("شاهد الآن", "Watch now"), progress: saved?.progress) }.buttonStyle(.plain)
            if saved != nil { Button(L("من البداية", "Start over")) { player.play(item, app: app, fromStart: true) }.font(.ta(.subheadline, .semibold)).foregroundStyle(.white.opacity(0.8)).buttonStyle(.plain) }
        } extra: { DownloadTool(item: item) } more: { EmptyView() }
        .task { info = try? await app.client?.movieInfo(movie.id); looked = true; if let info { player.expect(info.video, for: movie.playItem()) } }
    }
    private var similar: [Feature] {
        let near = app.movies.snapshot.byCategory[movie.categoryID] ?? []
        return near.prefix(40).filter { $0.id != movie.id && $0.poster != nil }.prefix(12).map(Feature.movie)
    }
    private func length(_ s: Double) -> String {
        let m = max(1, Int(s / 60))
        return m >= 60 ? L("\(m / 60)س \(m % 60)د", "\(m / 60)h \(m % 60)m") : L("\(m) دقيقة", "\(m) min")
    }
}

struct ShowDetail: View {
    let show: Show
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var info: ShowInfo?
    @State private var problem: String?
    @State private var season = 0
    var body: some View {
        let queue = info?.seasons.flatMap(\.episodes).map(show.playItem) ?? [], next = app.nextUp(show, queue), wide = info?.backdrop ?? show.backdrop
        TitlePage(feature: .show(show), picture: wide ?? show.poster, wide: wide != nil,
                  facts: [info?.year ?? "", info.map { seasons($0.seasons.count) } ?? ""].filter { !$0.isEmpty }, genres: Titles.genres(info?.genre ?? show.genre, arabic: arabic), video: (next.flatMap { n in info?.seasons.lazy.flatMap(\.episodes).first { $0.id == n.streamID }?.video } ?? VideoFacts()).merged(VideoFacts(name: show.name)), plot: info?.plot ?? show.plot,
                  people: [(L("بطولة", "Cast"), info?.cast)],
                  similar: similar) {
            Button { if let next { player.play(next, queue: queue, app: app) } } label: { WatchLabel(title: next?.subtitle ?? L("شاهد الآن", "Watch now"), progress: next.flatMap { app.history(for: $0.id) }.flatMap { $0.isFinished || $0.position < 15 ? nil : $0.progress }) }
                .buttonStyle(.plain).disabled(next == nil)
        } extra: { if let next { DownloadTool(item: next) } } more: { episodes(queue) }
        .task { await load() }
    }
    private var similar: [Feature] {
        let near = app.shows.snapshot.byCategory[show.categoryID] ?? []
        return near.prefix(40).filter { $0.id != show.id && $0.poster != nil }.prefix(12).map(Feature.show)
    }
    private func seasons(_ n: Int) -> String {
        switch n {
        case 0: ""
        case 1: L("موسم واحد", "1 season")
        case 2: L("موسمان", "2 seasons")
        case 3...10: L("\(n) مواسم", "\(n) seasons")
        default: L("\(n) موسم", "\(n) seasons")
        }
    }
    @ViewBuilder private func episodes(_ queue: [PlayItem]) -> some View {
        if let info {
            if info.seasons.isEmpty { EmptyNote(icon: "tray", title: L("لا توجد حلقات بعد", "No episodes yet")) } else {
                HStack {
                    Text(L("الحلقات", "Episodes")).font(.ta(.title3, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if info.seasons.count > 1 {
                        Menu { Picker("", selection: $season) { ForEach(info.seasons) { Text(L("الموسم \($0.id)", "Season \($0.id)")).tag($0.id) } } } label: {
                            HStack(spacing: 7) { Text(L("الموسم \(season)", "Season \(season)")); Image(systemName: "chevron.down").font(.ta(.caption2, .bold)) }.font(.ta(.subheadline, .semibold)).foregroundStyle(.white).padding(.horizontal, 15).frame(height: 36).glass(Capsule(), interactive: true).contentShape(Capsule())
                        }
                    }
                }
                .padding(.horizontal, 20)
                ForEach(info.seasons.first { $0.id == season }?.episodes ?? []) { row($0, queue) }
            }
        } else if let problem {
            EmptyNote(icon: "wifi.exclamationmark", title: L("ما قدرنا نجيب الحلقات", "Couldn't load the episodes"), text: problem, action: (L("حاول مرة ثانية", "Try again"), { Task { await load() } }))
        } else { ProgressView().padding(30) }
    }
    private func row(_ episode: Episode, _ queue: [PlayItem]) -> some View {
        let item = show.playItem(episode), saved = app.history(for: item.id)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 13) {
                Button { player.play(item, queue: queue, app: app) } label: {
                    HStack(spacing: 13) {
                        Color.clear.frame(width: 136, height: 77).overlay { RemoteImage(link: episode.image ?? show.backdrop ?? show.poster) }
                            .overlay { Image(systemName: "play.fill").font(.system(size: 14)).frame(width: 34, height: 34).background(.black.opacity(0.5), in: Circle()).overlay(Circle().strokeBorder(.white.opacity(0.8))) }
                            .overlay(alignment: .bottom) { if let saved { ProgressStrip(value: saved.progress).padding(6) } }.clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: "\(episode.number). \(episode.title)").font(.ta(.subheadline, .bold)).lineLimit(2).multilineTextAlignment(.leading)
                            if episode.duration > 0 { Text(clock(episode.duration)).font(.ta(.caption)).foregroundStyle(TA.muted) }
                        }
                        Spacer(minLength: 0)
                        if saved?.isFinished == true { Image(systemName: "checkmark.circle.fill").foregroundStyle(TA.accent) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                DownloadButton(item: item, plain: true)
            }
            if let plot = episode.plot { Text(plot).font(.ta(.footnote)).foregroundStyle(TA.muted).lineLimit(2) }
        }
        .padding(.horizontal, 20)
    }
    private func load() async {
        guard info == nil, let client = app.client else { return }
        problem = nil
        do {
            let loaded = try await client.showInfo(show.id), last = app.user.history.first { $0.item.showID == show.id }?.item.streamID
            season = loaded.seasons.first { s in s.episodes.contains { $0.id == last } }?.id ?? loaded.seasons.first { $0.id > 0 }?.id ?? loaded.seasons.first?.id ?? 0
            info = loaded
            for e in loaded.seasons.flatMap(\.episodes) { player.expect(e.video, for: show.playItem(e)) }
        } catch { if !(error is CancellationError) { problem = message(for: error) } }
    }
}

/// 4K, HDR and surround marks, as outlined tags. Takes no room when there is nothing to say.
struct QualityRow: View {
    let facts: VideoFacts
    var body: some View {
        if !facts.badges.isEmpty {
            HStack(spacing: 7) {
                ForEach(facts.badges, id: \.self) { b in
                    Text(verbatim: b).font(.system(size: 11, weight: .heavy)).padding(.horizontal, 7).frame(height: 21)
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(0.55), lineWidth: 1))
                }
            }
            .foregroundStyle(.white.opacity(0.9)).accessibilityElement(children: .combine)
        }
    }
}

/// A channel's programme guide, with catch-up for past programmes when the provider keeps them.
struct GuideView: View {
    let channel: Channel
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var entries: [EPGEntry]?
    @State private var recording = false
    private var reminders: Reminders { .shared }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    if let entries {
                        if entries.isEmpty { EmptyNote(icon: "calendar", title: L("لا يوجد دليل برامج لهذه القناة", "This channel has no programme guide")).padding(.top, 80) }
                        if reminders.denied { Label(L("الإشعارات مقفلة. فعّلها لتطبيق \(Brand.name) من إعدادات الآيفون.", "Notifications are off. Turn them on for \(Brand.name) in iPhone Settings."), systemImage: "bell.slash").font(.ta(.subheadline)).foregroundStyle(TA.star).padding(8) }
                        ForEach(entries) { row($0).id($0.id) }
                    } else { ProgressView().padding(.top, 120) }
                }
                .padding(16)
            }
            .task {
                let list = (try? await app.client?.fullEPG(channel.id)) ?? []
                entries = list
                try? await Task.sleep(for: .milliseconds(100))
                if let now = list.first(where: { $0.end > .now }) { proxy.scrollTo(now.id, anchor: .top) }
            }
        }
        .screenBackground()
        .navigationTitle(channel.name).toolbarTitleDisplayMode(.inline)
        .sheet(isPresented: $recording) { RecordSheet(channel: channel.playItem) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button { recording = true } label: { Image(systemName: "record.circle") }.accessibilityLabel(L("تسجيل القناة", "Record channel")) }
            ToolbarItem(placement: .topBarTrailing) {
                Button { player.play(channel.playItem, app: app) } label: { Image(systemName: "play.fill") }.accessibilityLabel(L("تشغيل القناة", "Play channel"))
            }
        }
    }

    private func row(_ entry: EPGEntry) -> some View {
        let isNow = entry.start <= .now && entry.end > .now
        let replay = entry.end <= .now && (entry.hasArchive || channel.hasArchive)
        let ahead = entry.start > .now
        let reminded = reminders.scheduled.contains(Reminders.id(entry, channel))
        let past = PlayItem(kind: .catchup, streamID: channel.id, title: entry.title, subtitle: channel.name, artwork: channel.logo,
                            catchupStart: entry.serverStart, catchupMinutes: max(1, Int(entry.end.timeIntervalSince(entry.start) / 60)))
        let planned = Recorder.shared.planned(entry, channel)
        return HStack(spacing: 0) { Button {
            if isNow { player.play(channel.playItem, app: app) } else if replay {
                player.play(past, app: app)
            } else if ahead { Task { await reminders.toggle(entry, channel) } }
        } label: {
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 2) {
                    Text(entry.start, format: .dateTime.hour().minute()).font(.ta(.subheadline, .semibold)).monospacedDigit()
                    Text(entry.start, format: .dateTime.weekday(.abbreviated)).font(.ta(.caption2)).foregroundStyle(TA.muted)
                }
                .frame(width: 74)
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.title).font(.ta(.subheadline, .semibold))
                    if !entry.text.isEmpty { Text(entry.text).font(.ta(.caption)).foregroundStyle(TA.muted).lineLimit(2) }
                    if isNow { ProgressStrip(value: entry.progress(at: .now)) }
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                if isNow { Text(L("الآن", "Now")).font(.ta(.caption, .bold)).foregroundStyle(TA.live) }
                if ahead { Image(systemName: reminded ? "bell.fill" : "bell").foregroundStyle(reminded ? TA.accent : TA.muted).accessibilityLabel(reminded ? L("إلغاء التذكير", "Cancel reminder") : L("ذكّرني", "Remind me")) }
                if replay { Image(systemName: "gobackward").foregroundStyle(TA.accent).accessibilityLabel(L("إعادة", "Replay")) }
            }
            .foregroundStyle(TA.text).opacity(entry.end <= .now && !replay ? 0.5 : 1)
            .padding(.vertical, 14).padding(.leading, 14).padding(.trailing, isNow || replay || ahead ? 4 : 14).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle()).disabled(!isNow && !replay && !ahead)
            if replay { DownloadButton(item: past, plain: true).padding(.trailing, 6) }
            if isNow || ahead {
                Button { if isNow { recording = true } else { Task { await Recorder.shared.togglePlan(entry, channel) } } } label: {
                    Image(systemName: "record.circle").font(.ta(.title3)).foregroundStyle(planned || isNow && Recorder.shared.isRecording(channel.playItem) ? TA.live : TA.muted).frame(width: 46, height: 46).contentShape(Circle())
                }
                .buttonStyle(.plain).padding(.trailing, 6)
                .accessibilityLabel(planned ? L("إلغاء التسجيل", "Cancel recording") : L("تسجيل", "Record"))
            }
        }
        .glassCard(22, tint: isNow ? TA.accent.opacity(0.2) : nil, interactive: true)
        .sensoryFeedback(.success, trigger: reminded)
    }
}
