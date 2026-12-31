import SwiftUI

/// What the bar at the top of the home screen shows. Tapping the chosen one again returns to everything.
enum HomeSection: String, CaseIterable, Identifiable {
    case movies, shows, matches
    var id: String { rawValue }
    var title: String {
        switch self { case .movies: L("أفلام", "Movies"); case .shows: L("مسلسلات", "Series"); case .matches: L("مباريات", "Matches") }
    }
}

struct HomeView: View {
    @Binding var tab: AppTab
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var section = HomeSection(rawValue: UserDefaults.standard.string(forKey: "startSection") ?? "")
    @State private var path = NavigationPath()
    @State private var latestMovies: [Movie] = []
    @State private var topMovies: [Movie] = []
    @State private var latestShows: [Show] = []

    private var features: [Feature] {
        switch section {
        case nil:
            // Films and series lead; the match is the second page.
            let films = Feature.pick(latestMovies, latestShows)
            return match.map { Array(films.prefix(1)) + [.match($0)] + Array(films.dropFirst()) } ?? films
        case .movies: return Feature.pick(latestMovies, [])
        case .shows: return Feature.pick([], latestShows)
        case .matches: return match.map { [.match($0)] } ?? []
        }
    }
    /// The favourite's match, or the day's biggest for someone who follows nobody.
    private var match: Match? {
        let all = FootballStore.shared.matches
        return all.featured(teams: Set(app.user.teams.map(\.id)), leagues: Set(app.user.leagues)) ?? all.highlight()
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { page in
                ScrollView {
                    LazyVStack(spacing: 24) {
                        let features = features
                        if features.isEmpty { Color.clear.frame(height: 118).id("top") } else {
                            Showcase(features: features, turning: tab == .home && path.isEmpty).id("top")
                        }
                        switch section {
                        case nil: everything
                        case .movies: films
                        case .shows: series
                        case .matches: MatchesPage()
                        }
                        status
                    }
                    .padding(.bottom, 24)
                }
                .ignoresSafeArea(edges: .top)
                .refreshable { await Task { async let a: Void = app.refresh(); async let b: Void = FootballStore.shared.refresh(force: true); _ = await (a, b) }.value }
                .onChange(of: section) { page.scrollTo("top", anchor: .top) }
                #if DEBUG
                .task(id: latestMovies.isEmpty) {
                    guard !latestMovies.isEmpty, UserDefaults.standard.bool(forKey: "testScroll"), (try? await Task.sleep(for: .seconds(9))) != nil else { return }
                    page.scrollTo("rows", anchor: UnitPoint(x: 0.5, y: 0.16))
                }
                #endif
            }
            .overlay(alignment: .top) { bar }
            .background(Color.black.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: Binding(get: { Router.shared.page }, set: { Router.shared.page = $0 })) { page in
                switch page {
                case .bein: NetworkView(network: .bein)
                case .osn: NetworkView(network: .osn)
                case .sky: NetworkView(network: .sky)
                case .night: NightView()
                case .mine: MyChannelsView()
                case .recap: RecapView()
                case .multi: MultiView()
                }
            }
            .mediaDestinations()
        }
        .task(id: app.movies.snapshot.items.count) {
            let items = app.movies.snapshot.items
            (latestMovies, topMovies) = await Task.detached {
                (Array(items.sorted { $0.added > $1.added }.prefix(20)), Array(items.filter { $0.rating > 0 && $0.rating <= 10 }.sorted { $0.rating > $1.rating }.prefix(10)))
            }.value
        }
        .task(id: app.shows.snapshot.items.count) {
            let items = app.shows.snapshot.items
            latestShows = await Task.detached { Array(items.sorted { $0.added > $1.added }.prefix(20)) }.value
        }
    }

    /// Films and series first, matches beside them, on clear glass over the picture.
    private var bar: some View {
        GlassGroup(spacing: 6) {
            HStack(spacing: 9) {
                ForEach(HomeSection.allCases) { item in
                    let on = section == item
                    Button { withAnimation(.smooth(duration: 0.3)) { section = on ? nil : item } } label: {
                        Text(item.title).font(.ta(.callout, .semibold)).foregroundStyle(on ? .black : .white).padding(.horizontal, 17).frame(height: 40)
                            .glass(Capsule(), tint: on ? .white : nil, interactive: true, clear: !on)
                            .overlay(Capsule().strokeBorder(.white.opacity(on ? 0 : 0.45), lineWidth: 1).allowsHitTesting(false)).contentShape(Capsule())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .padding(.top, 6).padding(.bottom, 14).frame(maxWidth: .infinity)
        .background { LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea(edges: .top).allowsHitTesting(false) }
        .sensoryFeedback(.selection, trigger: section)
    }

    // MARK: Contents

    @ViewBuilder private var everything: some View {
        movieShelf(L("أحدث الأفلام", "New movies"), latestMovies)
        showShelf(L("أحدث المسلسلات", "New series"), latestShows)
        if !app.continueWatching.isEmpty { continueRow(app.continueWatching) }
        SportShelf { withAnimation(.smooth) { section = .matches } }.id("rows")
        channelRow(L("قنواتك المفضلة", "Favourite channels"), app.user.channels.compactMap { app.live.snapshot.byID[$0] })
        TopTen(movies: topMovies)
        myList
        channelRow(L("شاهدتها مؤخرًا", "Recently watched"), app.recentChannels)
    }
    @ViewBuilder private var films: some View {
        allButton(L("كل الأفلام", "All movies"), app.movies.snapshot.items.count, .movies).id("rows")
        continueRow(app.continueWatching.filter { $0.item.kind == .movie })
        TopTen(movies: topMovies)
        ForEach(app.movies.snapshot.categories.prefix(20)) { c in movieShelf(c.name, Array((app.movies.snapshot.byCategory[c.id] ?? []).prefix(20)), c.id) }
    }
    @ViewBuilder private var series: some View {
        allButton(L("كل المسلسلات", "All series"), app.shows.snapshot.items.count, .shows).id("rows")
        continueRow(app.continueWatching.filter { $0.item.kind == .episode })
        ForEach(app.shows.snapshot.categories.prefix(20)) { c in showShelf(c.name, Array((app.shows.snapshot.byCategory[c.id] ?? []).prefix(20)), c.id) }
    }

    private func allButton(_ title: String, _ count: Int, _ route: LibraryRoute) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 12) {
                Image(systemName: "square.grid.2x2.fill").foregroundStyle(TA.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.ta(.headline, .bold))
                    Text(L("ترتيب وتصفية وبحث بالأقسام", "Sort, filter and browse sections")).font(.ta(.caption)).foregroundStyle(TA.muted)
                }
                Spacer()
                Text(count, format: .number).font(.ta(.subheadline)).foregroundStyle(TA.muted)
                Image(systemName: "chevron.forward").font(.ta(.footnote, .bold)).foregroundStyle(TA.muted)
            }
            .foregroundStyle(TA.text).padding(.horizontal, 18).frame(minHeight: 66).glassCard(24, interactive: true).contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(PressStyle()).padding(.horizontal, 16)
    }

    @ViewBuilder private var status: some View {
        let states = [app.live.state, app.movies.state, app.shows.state]
        let empty = app.live.snapshot.items.isEmpty && app.movies.snapshot.items.isEmpty && app.shows.snapshot.items.isEmpty
        if empty, states.contains(.loading) || states.contains(.idle) {
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text(L("نجهّز مكتبتك…", "Preparing your library…")).foregroundStyle(TA.muted)
            }
            .padding(.top, 300)
        } else if empty, let text = states.lazy.compactMap({ state -> String? in if case .failed(let t) = state { t } else { nil } }).first {
            EmptyNote(icon: "wifi.exclamationmark", title: L("ما قدرنا نجيب المكتبة", "Couldn't load your library"), text: text,
                      action: (L("حاول مرة ثانية", "Try again"), { Task { await app.refresh() } })).padding(.top, 220)
        }
    }

    @ViewBuilder private func continueRow(_ entries: [HistoryEntry]) -> some View {
        if !entries.isEmpty {
            row(L("أكمل المشاهدة", "Continue watching")) {
                ForEach(entries.prefix(20)) { entry in
                    Button { player.play(entry.item, app: app) } label: {
                        WideCard(title: entry.item.title, subtitle: entry.item.subtitle.isEmpty ? L("باقي \(clock(entry.duration - entry.position))", "\(clock(entry.duration - entry.position)) left") : entry.item.subtitle,
                                 link: entry.item.artwork, progress: entry.progress, width: 246)
                    }
                    .buttonStyle(PressStyle())
                    .contextMenu { Button(L("إزالة من القائمة", "Remove from list"), systemImage: "xmark", role: .destructive) { app.forget(entry) } }
                }
            }
        }
    }
    @ViewBuilder private func channelRow(_ title: String, _ channels: [Channel]) -> some View {
        if !channels.isEmpty {
            row(title) {
                ForEach(channels) { channel in
                    Button { player.play(channel.playItem, queue: channels.map(\.playItem), app: app) } label: {
                        VStack(spacing: 6) {
                            ChannelLogo(name: channel.name, link: channel.logo, size: 80, width: 126)
                            Text(channel.name).font(.ta(.caption)).foregroundStyle(TA.muted).lineLimit(1).frame(width: 120)
                        }
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }
    @ViewBuilder private var myList: some View {
        let movies = app.user.movies.prefix(20).compactMap { app.movies.snapshot.byID[$0] }
        let shows = app.user.shows.prefix(20).compactMap { app.shows.snapshot.byID[$0] }
        if !movies.isEmpty || !shows.isEmpty {
            row(L("قائمتي", "My list")) {
                ForEach(movies) { MovieLink(movie: $0).frame(width: 130) }
                ForEach(shows) { ShowLink(show: $0).frame(width: 130) }
            }
        }
    }
    @ViewBuilder private func movieShelf(_ title: String, _ movies: [Movie], _ category: String? = nil) -> some View {
        if !movies.isEmpty { row(title, ShelfRoute(kind: .movies, title: title, category: category)) { ForEach(movies) { MovieLink(movie: $0).frame(width: 130) } } }
    }
    @ViewBuilder private func showShelf(_ title: String, _ shows: [Show], _ category: String? = nil) -> some View {
        if !shows.isEmpty { row(title, ShelfRoute(kind: .shows, title: title, category: category)) { ForEach(shows) { ShowLink(show: $0).frame(width: 130) } } }
    }
    private func row(_ title: String, _ route: ShelfRoute? = nil, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 12) {
            SectionTitle(title: title, route: route)
            ScrollView(.horizontal, showsIndicators: false) { LazyHStack(alignment: .top, spacing: 13) { content() }.padding(.horizontal, 18) }
        }
    }
}

/// The ten best rated, with a large number standing behind each poster.
struct TopTen: View {
    let movies: [Movie]
    var body: some View {
        if movies.count >= 5 {
            VStack(spacing: 10) {
                SectionTitle(title: L("أفضل 10 تقييمًا في اشتراكك", "Top 10 rated in your subscription"))
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 6) {
                        ForEach(Array(movies.enumerated()), id: \.element.id) { index, movie in
                            HStack(alignment: .bottom, spacing: -20) {
                                Text(verbatim: "\(index + 1)").font(.system(size: 132, weight: .black, design: .rounded)).tracking(-12)
                                    .foregroundStyle(LinearGradient(colors: [TA.accent, TA.indigo.opacity(0.35)], startPoint: .top, endPoint: .bottom))
                                    .fixedSize().frame(height: 120, alignment: .bottom).accessibilityHidden(true)
                                MovieLink(movie: movie, showsTitle: false).frame(width: 118).shadow(color: .black.opacity(0.6), radius: 10)
                            }
                            .rowDepth(0.8)
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
            .padding(.top, 6)
        }
    }
}

/// A poster that opens the title, with quick actions on a long press.
struct MovieLink: View {
    let movie: Movie
    var showsTitle = true
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    var body: some View {
        NavigationLink(value: movie) { PosterCard(title: movie.name, link: movie.poster, rating: movie.rating, showsTitle: showsTitle) }.buttonStyle(PressStyle())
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
        NavigationLink(value: show) { PosterCard(title: show.name, link: show.poster, rating: show.rating) }.buttonStyle(PressStyle())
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

extension View {
    func mediaDestinations() -> some View {
        navigationDestination(for: Movie.self) { MovieDetail(movie: $0) }
            .navigationDestination(for: Show.self) { ShowDetail(show: $0) }
            .navigationDestination(for: Channel.self) { GuideView(channel: $0) }
            .navigationDestination(for: ShelfRoute.self) { ShelfPage(route: $0) }
            .navigationDestination(for: LibraryRoute.self) { route in
                switch route { case .movies: MoviesView(); case .shows: ShowsView(); case .favorites: FavoritesPage(); case .downloads: DownloadsView() }
            }
            .navigationDestination(for: Network.self) { NetworkView(network: $0) }
            .navigationDestination(for: FunRoute.self) { route in
                switch route { case .night: NightView(); case .recap: RecapView(); case .mine: MyChannelsView(); case .multi: MultiView() }
            }
    }
}
