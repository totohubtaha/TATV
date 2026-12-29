import SwiftUI

struct HomeView: View {
    @Binding var tab: AppTab
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var settings = false
    @State private var roomSheet = false
    @Environment(WatchRoom.self) private var room
    @State private var latestMovies: [Movie] = []
    @State private var topMovies: [Movie] = []
    @State private var latestShows: [Show] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 14) {
                    if !latestMovies.isEmpty { HeroPager(movies: Array(latestMovies.filter { $0.poster != nil }.prefix(6))) }
                    if !app.continueWatching.isEmpty { continueRow }
                    if !app.downloads.isEmpty {
                        NavigationLink { DownloadsView() } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.down.circle.fill").font(.title2).foregroundStyle(TA.accent)
                                Text(L("التنزيلات", "Downloads")).font(.headline)
                                Spacer()
                                Text(app.downloads.count, format: .number).foregroundStyle(TA.muted)
                                Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(TA.muted)
                            }
                            .foregroundStyle(TA.text).padding(.horizontal, 18).frame(minHeight: 60)
                            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(PressStyle()).padding(.horizontal, 18).padding(.top, 8)
                    }
                    channelRow(L("قنواتك المفضلة", "Favourite channels"), app.user.channels.compactMap { app.live.snapshot.byID[$0] })
                    channelRow(L("شاهدتها مؤخرًا", "Recently watched"), app.recentChannels)
                    shelf(L("أحدث الأفلام", "New movies"), latestMovies)
                    if !latestShows.isEmpty {
                        SectionTitle(title: L("أحدث المسلسلات", "New series")).padding(.top, 8)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 12) {
                                ForEach(latestShows) { show in
                                    NavigationLink(value: show) { PosterCard(title: show.name, link: show.poster, rating: show.rating).frame(width: 118) }.buttonStyle(PressStyle())
                                }
                            }
                            .padding(.horizontal, 18)
                        }
                    }
                    shelf(L("الأعلى تقييمًا", "Top rated"), topMovies)
                    status
                }
                .padding(.bottom, 24)
            }
            .refreshable { await Task { await app.refresh() }.value }
            .screenBackground()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 8) {
                        Image("Mark").renderingMode(.original).resizable().scaledToFit().frame(width: 21, height: 32).accessibilityHidden(true)
                        Text(verbatim: "TA TV").font(.headline.bold()).fixedSize()
                    }
                    .padding(.horizontal, 6)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { roomSheet = true } label: { Image(systemName: "person.2.fill") }
                        .tint(room.active ? TA.accent : TA.text)
                        .accessibilityLabel(L("مشاهدة مع الأصدقاء", "Watch together"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { settings = true } label: { Image(systemName: "gearshape.fill") }.accessibilityLabel(L("الإعدادات", "Settings"))
                }
            }
            .toolbarTitleDisplayMode(.inline)
            .mediaDestinations()
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(isPresented: $roomSheet) { RoomSheet() }
        .task(id: app.movies.snapshot.items.count) {
            let items = app.movies.snapshot.items
            (latestMovies, topMovies) = await Task.detached {
                (Array(items.sorted { $0.added > $1.added }.prefix(20)), Array(items.filter { $0.rating <= 10 }.sorted { $0.rating > $1.rating }.prefix(20)))
            }.value
        }
        .task(id: app.shows.snapshot.items.count) {
            let items = app.shows.snapshot.items
            latestShows = await Task.detached { Array(items.sorted { $0.added > $1.added }.prefix(20)) }.value
        }
    }

    @ViewBuilder private var status: some View {
        let states = [app.live.state, app.movies.state, app.shows.state]
        let empty = app.live.snapshot.items.isEmpty && app.movies.snapshot.items.isEmpty && app.shows.snapshot.items.isEmpty
        if empty, states.contains(.loading) || states.contains(.idle) {
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text(L("نجهّز مكتبتك…", "Preparing your library…")).foregroundStyle(TA.muted)
            }
            .padding(.top, 220)
        } else if empty, let text = states.lazy.compactMap({ state -> String? in if case .failed(let t) = state { t } else { nil } }).first {
            EmptyNote(icon: "wifi.exclamationmark", title: L("ما قدرنا نجيب المكتبة", "Couldn't load your library"), text: text,
                      action: (L("حاول مرة ثانية", "Try again"), { Task { await app.refresh() } })).padding(.top, 140)
        }
    }

    private var continueRow: some View {
        VStack(spacing: 10) {
            SectionTitle(title: L("أكمل المشاهدة", "Continue watching"))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(app.continueWatching.prefix(20)) { entry in
                        Button { player.play(entry.item, app: app) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Color.clear.frame(width: 190, height: 107)
                                    .overlay { RemoteImage(link: entry.item.artwork) }
                                    .overlay { Image(systemName: "play.fill").font(.title3).frame(width: 46, height: 46).glass(Circle()) }
                                    .overlay(alignment: .bottom) { ProgressStrip(value: entry.progress).padding(9) }
                                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                Text(entry.item.title).font(.footnote.weight(.semibold)).lineLimit(1)
                                Text(entry.item.subtitle.isEmpty ? L("باقي \(clock(entry.duration - entry.position))", "\(clock(entry.duration - entry.position)) left") : entry.item.subtitle)
                                    .font(.caption).foregroundStyle(TA.muted).lineLimit(1)
                            }
                            .frame(width: 190).foregroundStyle(TA.text)
                        }
                        .buttonStyle(PressStyle())
                        .contextMenu { Button(L("إزالة من القائمة", "Remove from list"), systemImage: "xmark", role: .destructive) { app.forget(entry) } }
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    @ViewBuilder private func channelRow(_ title: String, _ channels: [Channel]) -> some View {
        if !channels.isEmpty {
            SectionTitle(title: title).padding(.top, 8)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(channels) { channel in
                        Button { player.play(channel.playItem, queue: channels.map(\.playItem), app: app) } label: {
                            VStack(spacing: 6) {
                                ChannelLogo(link: channel.logo, size: 74)
                                Text(channel.name).font(.caption).foregroundStyle(TA.text).lineLimit(1).frame(width: 78)
                            }
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    @ViewBuilder private func shelf(_ title: String, _ movies: [Movie]) -> some View {
        if !movies.isEmpty {
            SectionTitle(title: title).padding(.top, 8)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(movies) { movie in
                        NavigationLink(value: movie) { PosterCard(title: movie.name, link: movie.poster, rating: movie.rating).frame(width: 118) }.buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }
}

struct HeroPager: View {
    let movies: [Movie]
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(movies) { movie in
                    NavigationLink(value: movie) { card(movie) }.buttonStyle(.plain)
                        .containerRelativeFrame(.horizontal) { width, _ in min(width - 36, 520) }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .safeAreaPadding(.horizontal, 18)
        .frame(height: 400)
    }

    private func card(_ movie: Movie) -> some View {
        Color.clear
            .overlay { RemoteImage(link: movie.poster, maxPixel: 1100) }
            .overlay { LinearGradient(colors: [.clear, .clear, TA.ground.opacity(0.92)], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(movie.name).font(.title2.bold()).lineLimit(2).multilineTextAlignment(.leading)
                    if movie.rating > 0 {
                        Label { Text(movie.rating, format: .number.precision(.fractionLength(1))) } icon: { Image(systemName: "star.fill").foregroundStyle(TA.star) }
                            .font(.subheadline.weight(.semibold))
                    }
                    GlassGroup {
                        HStack(spacing: 12) {
                            Button { player.play(movie.playItem(), app: app) } label: {
                                Label(L("تشغيل", "Play"), systemImage: "play.fill").font(.headline).foregroundStyle(TA.accentInk)
                                    .padding(.horizontal, 24).frame(minHeight: 46).glass(Capsule(), tint: TA.accent, interactive: true).contentShape(Capsule())
                            }
                            FavoriteButton(kind: .movie, id: movie.id)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(TA.text).padding(18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(TA.line))
    }
}

struct FavoriteButton: View {
    let kind: FavoriteKind
    let id: Int
    var plain = false
    @Environment(AppModel.self) private var app
    var body: some View {
        let on = app.isFavorite(kind, id)
        Button { withAnimation(.bouncy) { app.toggleFavorite(kind, id) } } label: {
            let icon = Image(systemName: on ? "heart.fill" : "heart").font(.title3).foregroundStyle(on ? TA.accent : TA.text)
                .contentTransition(.symbolEffect(.replace)).frame(width: 46, height: 46).contentShape(Circle())
            if plain { icon } else { icon.glass(Circle(), interactive: true) }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityLabel(on ? L("إزالة من المفضلة", "Remove from favourites") : L("إضافة للمفضلة", "Add to favourites"))
    }
}

func clock(_ seconds: Double) -> String {
    let s = max(0, seconds.isFinite ? Int(seconds) : 0)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

extension View {
    func mediaDestinations() -> some View {
        navigationDestination(for: Movie.self) { MovieDetail(movie: $0) }
            .navigationDestination(for: Show.self) { ShowDetail(show: $0) }
            .navigationDestination(for: Channel.self) { GuideView(channel: $0) }
    }
}
