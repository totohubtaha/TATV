import SwiftUI

struct DetailHeader: View {
    let title: String
    let image: String?
    let facts: [String]
    var rating = 0.0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let on = ThemeStore.shared.depth && !still
        let x = on ? Tilt.shared.x : 0, y = on ? Tilt.shared.y : 0
        Color.clear.frame(height: 500)
            .overlay { RemoteImage(link: image, maxPixel: 1200).scaleEffect(1.08).offset(x: x * -18, y: y * 14) }
            .clipped()
            .mask(LinearGradient(stops: [.init(color: .black, location: 0.45), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            // Pulling down stretches the picture instead of showing a gap.
            .visualEffect { view, geo in
                let pull = max(0, geo.frame(in: .scrollView).minY)
                return view.scaleEffect(1 + pull / 500, anchor: .bottom)
            }
            .onAppear { Tilt.shared.begin() }
            .onDisappear { Tilt.shared.end() }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.ta(.largeTitle, .bold)).lineLimit(3).minimumScaleFactor(0.7)
                    HStack(spacing: 10) {
                        if rating > 0 {
                            Label { Text(rating, format: .number.precision(.fractionLength(1))) } icon: { Image(systemName: "star.fill").foregroundStyle(TA.star) }
                        }
                        Text(facts.filter { !$0.isEmpty }.joined(separator: " · ")).lineLimit(1)
                    }
                    .font(.ta(.subheadline, .medium)).foregroundStyle(TA.text.opacity(0.8))
                }
                .shadow(color: .black.opacity(0.6), radius: 10)
                .padding(.horizontal, 18)
            }
    }
}

struct MovieDetail: View {
    let movie: Movie
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var info: MovieInfo?

    var body: some View {
        let item = movie.playItem(ext: info?.ext)
        let saved = app.history(for: item.id).flatMap { $0.isFinished || $0.position < 15 ? nil : $0 }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DetailHeader(title: movie.name, image: info?.backdrop ?? movie.poster,
                             facts: [info?.year ?? "", info.map { $0.duration > 0 ? clock($0.duration) : "" } ?? "", info?.genre ?? ""], rating: movie.rating)
                GlassGroup {
                    HStack(spacing: 12) {
                        Button { player.play(item, app: app) } label: {
                            PrimaryLabel(title: saved.map { L("أكمل من \(clock($0.position))", "Resume from \(clock($0.position))") } ?? L("تشغيل", "Play"), icon: "play.fill")
                        }
                        .buttonStyle(.plain)
                        if saved != nil {
                            Button { player.play(item, app: app, fromStart: true) } label: {
                                Image(systemName: "arrow.counterclockwise").font(.ta(.title3)).foregroundStyle(TA.text).frame(width: 52, height: 52).glass(Circle(), interactive: true).contentShape(Circle())
                            }
                            .buttonStyle(.plain).accessibilityLabel(L("من البداية", "Start over"))
                        }
                        DownloadButton(item: item)
                        FavoriteButton(kind: .movie, id: movie.id)
                    }
                }
                .padding(.horizontal, 18)
                if let info, info.plot != nil || info.director != nil || info.cast != nil {
                    VStack(alignment: .leading, spacing: 16) {
                        if let plot = info.plot { Text(plot).lineSpacing(5) }
                        people(L("إخراج", "Director"), info.director)
                        people(L("بطولة", "Cast"), info.cast)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(18).glassCard(28).padding(.horizontal, 14)
                }
            }
            .padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: .top)
        .foregroundStyle(TA.text)
        .background { PosterGlow(link: movie.poster) }
        .toolbarTitleDisplayMode(.inline)
        .task { info = try? await app.client?.movieInfo(movie.id) }
    }
    @ViewBuilder private func people(_ title: String, _ value: String?) -> some View {
        if let value {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.ta(.subheadline, .semibold))
                Text(value).font(.ta(.subheadline)).foregroundStyle(TA.text.opacity(0.75))
            }
        }
    }
}

struct ShowDetail: View {
    let show: Show
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var info: ShowInfo?
    @State private var problem: String?
    @State private var season = 0

    private var allItems: [PlayItem] { info?.seasons.flatMap(\.episodes).map(show.playItem) ?? [] }
    /// The last episode started, or the one after it when it was finished.
    private var nextUp: PlayItem? {
        let items = allItems
        guard let last = app.user.history.first(where: { $0.item.showID == show.id }), let i = items.firstIndex(where: { $0.id == last.id }) else { return items.first }
        return last.isFinished && i + 1 < items.count ? items[i + 1] : items[i]
    }

    var body: some View {
        let queue = allItems
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                DetailHeader(title: show.name, image: info?.backdrop ?? show.backdrop ?? show.poster,
                             facts: [info?.year ?? "", info?.genre ?? show.genre ?? ""], rating: show.rating)
                GlassGroup {
                    HStack(spacing: 12) {
                        Button { if let nextUp { player.play(nextUp, queue: queue, app: app) } } label: {
                            PrimaryLabel(title: nextUp?.subtitle ?? L("تشغيل", "Play"), icon: "play.fill")
                        }
                        .buttonStyle(.plain).disabled(nextUp == nil)
                        FavoriteButton(kind: .show, id: show.id)
                    }
                }
                .padding(.horizontal, 18)
                if let plot = info?.plot ?? show.plot { Text(plot).lineSpacing(5).frame(maxWidth: .infinity, alignment: .leading).padding(18).glassCard(28).padding(.horizontal, 14) }
                if let info {
                    if info.seasons.isEmpty { EmptyNote(icon: "tray", title: L("لا توجد حلقات بعد", "No episodes yet")) }
                    if info.seasons.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 9) {
                                ForEach(info.seasons) { s in
                                    Chip(title: L("الموسم \(s.id)", "Season \(s.id)"), selected: s.id == season) { withAnimation(.smooth) { season = s.id } }
                                }
                            }
                            .padding(.horizontal, 18).padding(.vertical, 4)
                        }
                    }
                    ForEach(info.seasons.first { $0.id == season }?.episodes ?? []) { row($0, queue) }
                } else if let problem {
                    EmptyNote(icon: "wifi.exclamationmark", title: L("ما قدرنا نجيب الحلقات", "Couldn't load the episodes"), text: problem, action: (L("حاول مرة ثانية", "Try again"), { Task { await load() } }))
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(30)
                }
            }
            .padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: .top)
        .foregroundStyle(TA.text)
        .background { PosterGlow(link: show.poster) }
        .toolbarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard info == nil, let client = app.client else { return }
        problem = nil
        do {
            let loaded = try await client.showInfo(show.id)
            info = loaded
            let last = app.user.history.first { $0.item.showID == show.id }?.item.streamID
            season = loaded.seasons.first { s in s.episodes.contains { $0.id == last } }?.id ?? loaded.seasons.first { $0.id > 0 }?.id ?? loaded.seasons.first?.id ?? 0
        } catch { if !(error is CancellationError) { problem = message(for: error) } }
    }

    private func row(_ episode: Episode, _ queue: [PlayItem]) -> some View {
        let item = show.playItem(episode)
        let saved = app.history(for: item.id)
        return HStack(spacing: 0) {
        Button { player.play(item, queue: queue, app: app) } label: {
            HStack(spacing: 13) {
                Color.clear.frame(width: 124, height: 70)
                    .overlay { RemoteImage(link: episode.image ?? show.poster) }
                    .overlay { Image(systemName: "play.fill").shadow(radius: 6) }
                    .overlay(alignment: .bottom) { if let saved { ProgressStrip(value: saved.progress).padding(6) } }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "\(episode.number). \(episode.title)").font(.ta(.subheadline, .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    if episode.duration > 0 { Text(clock(episode.duration)).font(.ta(.caption)).foregroundStyle(TA.muted) }
                }
                Spacer(minLength: 0)
                if saved?.isFinished == true { Image(systemName: "checkmark.circle.fill").foregroundStyle(TA.accent) }
            }
            .padding(.leading, 10).padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        DownloadButton(item: item, plain: true).padding(.trailing, 6)
        }
        .glassCard(24, interactive: true).padding(.horizontal, 14)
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
                        if reminders.denied { Label(L("الإشعارات مقفلة. فعّلها لتطبيق TA TV من إعدادات الآيفون.", "Notifications are off. Turn them on for TA TV in iPhone Settings."), systemImage: "bell.slash").font(.ta(.subheadline)).foregroundStyle(TA.star).padding(8) }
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
