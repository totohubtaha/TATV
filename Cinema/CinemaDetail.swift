import SwiftUI

private var arabic: Bool { AppLanguage.current == .arabic }

/// The frame both title pages share: a large picture melting into black, the name, and what can be done with it.
private struct TitlePage<Play: View, Extra: View, More: View>: View {
    let feature: Feature
    let picture: String?
    let wide: Bool
    let facts: [String]
    let genres: [String]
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
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 170), spacing: 9)], spacing: 9) { ForEach(similar) { f in FeatureLink(feature: f) { CinemaPoster(feature: f) } } }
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

struct CinemaMovie: View {
    let movie: Movie
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var info: MovieInfo?
    @State private var looked = false
    var body: some View {
        let item = movie.playItem(ext: info?.ext), saved = app.history(for: item.id).flatMap { $0.isFinished || $0.position < 15 ? nil : $0 }
        TitlePage(feature: .movie(movie), picture: info?.backdrop ?? (looked ? movie.poster : nil), wide: info?.backdrop != nil,
                  facts: [info?.year ?? "", info.map { $0.duration > 0 ? length($0.duration) : "" } ?? ""].filter { !$0.isEmpty }, genres: Titles.genres(info?.genre, arabic: arabic), plot: info?.plot,
                  people: [(L("بطولة", "Cast"), info?.cast), (L("إخراج", "Director"), info?.director)],
                  similar: similar) {
            Button { player.play(item, app: app) } label: { WatchLabel(title: saved.map { L("أكمل من \(clock($0.position))", "Resume from \(clock($0.position))") } ?? L("شاهد الآن", "Watch now"), progress: saved?.progress) }.buttonStyle(.plain)
            if saved != nil { Button(L("من البداية", "Start over")) { player.play(item, app: app, fromStart: true) }.font(.ta(.subheadline, .semibold)).foregroundStyle(.white.opacity(0.8)).buttonStyle(.plain) }
        } extra: { DownloadTool(item: item) } more: { EmptyView() }
        .task { info = try? await app.client?.movieInfo(movie.id); looked = true }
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

struct CinemaShow: View {
    let show: Show
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var info: ShowInfo?
    @State private var problem: String?
    @State private var season = 0
    var body: some View {
        let queue = info?.seasons.flatMap(\.episodes).map(show.playItem) ?? [], next = app.nextUp(show, queue), wide = info?.backdrop ?? show.backdrop
        TitlePage(feature: .show(show), picture: wide ?? show.poster, wide: wide != nil,
                  facts: [info?.year ?? "", info.map { L("\($0.seasons.count) مواسم", "\($0.seasons.count) seasons") } ?? ""].filter { !$0.isEmpty }, genres: Titles.genres(info?.genre ?? show.genre, arabic: arabic), plot: info?.plot ?? show.plot,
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
        } catch { if !(error is CancellationError) { problem = message(for: error) } }
    }
}

/// "Who's watching?", on plain black with large faces.
struct CinemaProfiles: View {
    @Environment(AppModel.self) private var app
    @State private var managing = false
    @State private var editing: Profile?
    @State private var adding = false
    var body: some View {
        ScrollView {
            VStack(spacing: 40) {
                Text(managing ? L("إدارة البروفايلات", "Manage profiles") : L("من يشاهد؟", "Who's watching?")).font(.ta(.largeTitle, .bold)).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 26), GridItem(.flexible())], spacing: 30) {
                    ForEach(app.profiles) { p in
                        Button { Task { if managing { if await app.mayEdit(p) { editing = p } } else { await app.select(p) } } } label: {
                            face(p.name) {
                                ProfileAvatar(profile: p, size: 124).opacity(managing ? 0.5 : 1)
                                    .overlay { if managing { Image(systemName: "pencil").font(.system(size: 30, weight: .semibold)) } }
                                    .overlay(alignment: .bottomTrailing) { if p.locked, !managing { Image(systemName: "lock.fill").font(.ta(.footnote, .bold)).frame(width: 32, height: 32).glass(Circle()).padding(6) } }
                            }
                        }
                        .buttonStyle(PressStyle()).accessibilityLabel(p.locked ? L("\(p.name)، مقفل", "\(p.name), locked") : p.name)
                    }
                    if app.profiles.count < 8 {
                        Button { adding = true } label: { face(L("إضافة", "Add")) { Image(systemName: "plus").font(.system(size: 40, weight: .light)).frame(width: 124, height: 124).glass(AvatarFace.shape(124), interactive: true).contentShape(AvatarFace.shape(124)) } }.buttonStyle(PressStyle())
                    }
                }
                .frame(maxWidth: 330)
                Button { withAnimation(.smooth) { managing.toggle() } } label: {
                    Label(managing ? L("تم", "Done") : L("إدارة البروفايلات", "Manage profiles"), systemImage: managing ? "checkmark" : "pencil").font(.ta(.subheadline, .semibold)).padding(.horizontal, 22).frame(minHeight: 46).glass(Capsule(), interactive: true).contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(24).padding(.top, 70).frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white)
        .background { ZStack { Color.black; RadialGradient(colors: [TA.accent.opacity(0.22), .clear], center: .top, startRadius: 0, endRadius: 420) }.ignoresSafeArea() }
        .sheet(item: $editing) { ProfileEditor(profile: $0, isNew: false) }
        .sheet(isPresented: $adding) { ProfileEditor(profile: Profile(name: "", avatar: app.profiles.count % Avatar.all.count), isNew: true) }
    }
    private func face(_ name: String, @ViewBuilder _ picture: () -> some View) -> some View { VStack(spacing: 12) { picture(); Text(name).font(.ta(.headline)).lineLimit(1) }.frame(maxWidth: .infinity).contentShape(Rectangle()) }
}
