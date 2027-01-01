import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var latestMovies: [Movie] = []
    @State private var topMovies: [Movie] = []
    @State private var latestShows: [Show] = []
    @State private var features: [Feature] = []
    @State private var path = NavigationPath()
    enum Shelf: Hashable { case movies, shows }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(spacing: 20) {
                    ZStack(alignment: .top) {
                        if !features.isEmpty { Showcase(features: features, turning: path.isEmpty) }
                        PageHead(title: L("الرئيسية", "Home")).padding(.top, top)
                    }
                    if !app.movies.snapshot.items.isEmpty || !app.shows.snapshot.items.isEmpty { shelves }
                    if !app.continueWatching.isEmpty { continueRow }
                    if topMovies.count >= 5 { movieShelf(L("أفضل 10", "Top 10"), topMovies) }
                    channelRow(L("شاهدتها مؤخرًا", "Recently watched"), app.recentChannels)
                    movieShelf(L("أحدث الأفلام", "New movies"), latestMovies)
                    wideShows
                    channelRow(L("قنواتك المفضلة", "Favourite channels"), app.user.channels.compactMap { app.live.snapshot.byID[$0] })
                    myList
                    ForEach(app.movies.snapshot.categories.prefix(12)) { c in movieShelf(c.name, Array((app.movies.snapshot.byCategory[c.id] ?? []).prefix(20))) }
                    ForEach(app.shows.snapshot.categories.prefix(8)) { c in showShelf(c.name, Array((app.shows.snapshot.byCategory[c.id] ?? []).prefix(20))) }
                    status
                }
                .padding(.bottom, 24)
            }
            .ignoresSafeArea(edges: .top)
            // Keeps the clock readable once the pictures have scrolled under it.
            .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom).frame(height: top + 6).ignoresSafeArea(edges: .top).allowsHitTesting(false) }
            .refreshable { await Task { await app.refresh() }.value }
            .background { TA.ground.ignoresSafeArea() }
            .toolbar(.hidden, for: .navigationBar)
            .mediaDestinations()
            .navigationDestination(for: Shelf.self) { switch $0 { case .movies: MoviesView(); case .shows: ShowsView() } }
        }
        .task(id: app.movies.snapshot.items.count) {
            let items = app.movies.snapshot.items
            (latestMovies, topMovies) = await Task.detached {
                (Array(items.sorted { $0.added > $1.added }.prefix(20)), Array(items.filter { $0.rating > 0 && $0.rating <= 10 }.sorted { $0.rating > $1.rating }.prefix(10)))
            }.value
            features = Feature.pick(latestMovies, latestShows)
        }
        .task(id: app.shows.snapshot.items.count) {
            let items = app.shows.snapshot.items
            latestShows = await Task.detached { Array(items.sorted { $0.added > $1.added }.prefix(20)) }.value
            features = Feature.pick(latestMovies, latestShows)
        }
        #if DEBUG
        .onAppear { switch UserDefaults.standard.string(forKey: "testShelf") { case "movies": path.append(Shelf.movies); case "shows": path.append(Shelf.shows); default: break } }
        #endif
    }
    private var top: CGFloat { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.top }.first ?? 54 }

    /// The whole film and series lists, one tap away.
    private var shelves: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 12) {
                shelf(L("الأفلام", "Movies"), "film.fill", .movies)
                shelf(L("المسلسلات", "Series"), "play.rectangle.on.rectangle.fill", .shows)
            }
        }
        .padding(.horizontal, 18)
    }
    private func shelf(_ title: String, _ icon: String, _ to: Shelf) -> some View {
        NavigationLink(value: to) {
            HStack(spacing: 9) { Image(systemName: icon).foregroundStyle(TA.accent); Text(title) }.font(.ta(.headline)).foregroundStyle(TA.text)
                .frame(maxWidth: .infinity, minHeight: 54).glassCard(22, interactive: true).contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }
    private var wideShows: some View {
        Group {
            if !latestShows.isEmpty {
                row(L("أحدث المسلسلات", "New series")) {
                    ForEach(latestShows) { show in NavigationLink(value: show) { WideCard(title: show.name, subtitle: show.genre ?? "", link: show.backdrop ?? show.poster) }.buttonStyle(PressStyle()) }
                }
            }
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
        row(L("التالي لك", "Up next")) {
            ForEach(app.continueWatching.prefix(20)) { entry in
                // A recording's picture may have been taken after it was last watched.
                let item = Recorder.shared.recording(for: entry.item)?.playItem ?? entry.item
                Button { player.play(item, app: app) } label: {
                    WideCard(title: item.title, subtitle: [item.kind == .episode ? item.subtitle : "", L("باقي \(clock(entry.duration - entry.position))", "\(clock(entry.duration - entry.position)) left")].filter { !$0.isEmpty }.joined(separator: " · "),
                             link: item.artwork, progress: entry.progress)
                }
                .buttonStyle(PressStyle())
                .contextMenu { Button(L("إزالة من القائمة", "Remove from list"), systemImage: "xmark", role: .destructive) { app.forget(entry) } }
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
                                Text(channel.name).font(.ta(.caption)).foregroundStyle(TA.text).lineLimit(1).frame(width: 78)
                            }
                        }
                        .buttonStyle(PressStyle()).rowDepth(0.35)
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    @ViewBuilder private var myList: some View {
        let movies = app.user.movies.prefix(20).compactMap { app.movies.snapshot.byID[$0] }
        let shows = app.user.shows.prefix(20).compactMap { app.shows.snapshot.byID[$0] }
        if !movies.isEmpty || !shows.isEmpty {
            row(L("قائمتي", "My list")) {
                ForEach(movies) { MovieLink(movie: $0).frame(width: 134).rowDepth(0.35) }
                ForEach(shows) { ShowLink(show: $0).frame(width: 134).rowDepth(0.35) }
            }
        }
    }
    @ViewBuilder private func movieShelf(_ title: String, _ movies: [Movie]) -> some View {
        if !movies.isEmpty { row(title) { ForEach(movies) { MovieLink(movie: $0).frame(width: 134).rowDepth(0.35) } } }
    }
    @ViewBuilder private func showShelf(_ title: String, _ shows: [Show]) -> some View {
        if !shows.isEmpty { row(title) { ForEach(shows) { ShowLink(show: $0).frame(width: 134).rowDepth(0.35) } } }
    }
    private func row(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 10) {
            SectionTitle(title: title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 11) { content() }.padding(.horizontal, 18)
            }
        }
        .padding(.top, 6)
    }
}

private struct MoviePoster: View {
    let movie: Movie
    let showsTitle: Bool
    var body: some View {
        #if CINEMA
        CinemaPoster(feature: .movie(movie))
        #else
        PosterCard(title: movie.name, link: movie.poster, rating: movie.rating, showsTitle: showsTitle)
        #endif
    }
}
private struct ShowPoster: View {
    let show: Show
    var body: some View {
        #if CINEMA
        CinemaPoster(feature: .show(show))
        #else
        PosterCard(title: show.name, link: show.poster, rating: show.rating)
        #endif
    }
}

/// A poster that opens the title, with quick actions on a long press.
struct MovieLink: View {
    let movie: Movie
    var showsTitle = true
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    var body: some View {
        NavigationLink(value: movie) { MoviePoster(movie: movie, showsTitle: showsTitle) }.buttonStyle(PressStyle())
            .contextMenu {
                Button(L("تشغيل", "Play"), systemImage: "play.fill") { player.play(movie.playItem(), app: app) }
                Button(app.isFavorite(.movie, movie.id) ? L("إزالة من المفضلة", "Remove from favourites") : L("إضافة للمفضلة", "Add to favourites"), systemImage: "heart") { app.toggleFavorite(.movie, movie.id) }
                if let client = app.client, DownloadStore.shared.entry(for: movie.playItem(), account: app.current?.id) == nil {
                    Button(L("تحميل", "Download"), systemImage: "arrow.down.circle") { DownloadStore.shared.start(movie.playItem(), client: client) }
                }
            } preview: { PeekCard(title: movie.name, link: movie.poster, rating: movie.rating, text: nil) }
    }
}

struct ShowLink: View {
    let show: Show
    @Environment(AppModel.self) private var app
    var body: some View {
        NavigationLink(value: show) { ShowPoster(show: show) }.buttonStyle(PressStyle())
            .contextMenu {
                Button(app.isFavorite(.show, show.id) ? L("إزالة من المفضلة", "Remove from favourites") : L("إضافة للمفضلة", "Add to favourites"), systemImage: "heart") { app.toggleFavorite(.show, show.id) }
            } preview: { PeekCard(title: show.name, link: show.poster, rating: show.rating, text: show.plot) }
    }
}

private struct PeekCard: View {
    let title: String
    let link: String?
    let rating: Double
    let text: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RemoteImage(link: link, maxPixel: 1100).frame(width: 300, height: 380).clipped()
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.ta(.title3, .bold))
                if rating > 0 { Label { Text(rating, format: .number.precision(.fractionLength(1))) } icon: { Image(systemName: "star.fill").foregroundStyle(TA.star) }.font(.ta(.subheadline)) }
                if let text { Text(text).font(.ta(.subheadline)).foregroundStyle(TA.muted).lineLimit(4) }
            }
            .padding([.horizontal, .bottom], 16)
        }
        .frame(width: 300).foregroundStyle(TA.text).background(TA.raised)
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
            let icon = Image(systemName: on ? "heart.fill" : "heart").font(.ta(.title3)).foregroundStyle(on ? TA.accent : TA.text)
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

#if CINEMA
typealias FilmPage = CinemaMovie
typealias SeriesPage = CinemaShow
#else
typealias FilmPage = MovieDetail
typealias SeriesPage = ShowDetail
#endif

extension View {
    func mediaDestinations() -> some View {
        navigationDestination(for: Movie.self) { FilmPage(movie: $0) }
            .navigationDestination(for: Show.self) { SeriesPage(show: $0) }
            .navigationDestination(for: Channel.self) { GuideView(channel: $0) }
    }
}
