import SwiftUI

struct HomeView: View {
    @Binding var tab: AppTab
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @Environment(WatchRoom.self) private var room
    @State private var settings = false
    @State private var roomSheet = false
    @State private var teams = false
    @State private var editing: Profile?
    /// The height of the status bar and the buttons, which the opening picture runs under.
    @State private var inset: CGFloat = 0
    @State private var path = NavigationPath()
    @State private var latestMovies: [Movie] = []
    @State private var topMovies: [Movie] = []
    @State private var latestShows: [Show] = []

    private var features: [Feature] {
        // Films and series lead; the match is the second page.
        let films = Feature.pick(latestMovies, latestShows)
        return Match.home(app).map { Array(films.prefix(1)) + [.match($0)] + Array(films.dropFirst()) } ?? films
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { page in
                ScrollView {
                    LazyVStack(spacing: 24) {
                        let features = features
                        if features.isEmpty { jump.padding(.top, inset) } else {
                            Showcase(features: features, turning: tab == .home && path.isEmpty).overlay(alignment: .top) { jump.padding(.top, inset) }
                        }
                        everything
                        status
                    }
                    .padding(.bottom, 24)
                }
                .ignoresSafeArea(edges: .top)
                .refreshable { await Task { async let a: Void = app.refresh(); async let b: Void = FootballStore.shared.refresh(force: true); _ = await (a, b) }.value }
                #if DEBUG
                .task(id: latestMovies.isEmpty) {
                    guard !latestMovies.isEmpty, UserDefaults.standard.bool(forKey: "testScroll"), (try? await Task.sleep(for: .seconds(9))) != nil else { return }
                    page.scrollTo("rows", anchor: UnitPoint(x: 0.5, y: 0.16))
                }
                #endif
            }
            .background { GeometryReader { geo in Color.clear.onChange(of: geo.safeAreaInsets.top, initial: true) { inset = geo.safeAreaInsets.top } } }
            .screenBackground()
            .toolbar { bar }
            .toolbarTitleDisplayMode(.inline)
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
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(item: $editing) { ProfileEditor(profile: $0, isNew: false) }
        .sheet(isPresented: $roomSheet) { RoomSheet() }
        .sheet(isPresented: $teams) { TeamPicker() }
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

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            HStack(spacing: 8) {
                Image("Mark").renderingMode(.original).resizable().scaledToFit().frame(width: 21, height: 32).accessibilityHidden(true)
                Text(verbatim: "TA TV").font(.ta(.headline, .bold)).fixedSize()
            }
            .padding(.horizontal, 6)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { roomSheet = true } label: { Image(systemName: "person.2.fill") }
                .tint(room.active ? TA.accent : TA.text)
                .accessibilityLabel(L("مشاهدة مع الأصدقاء", "Watch together"))
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if app.profiles.count > 1 {
                    Section {
                        ForEach(app.profiles) { p in
                            Button { Task { await app.select(p) } } label: { Label(p.name, systemImage: p.id == app.profile.id ? "checkmark" : p.locked ? "lock" : "person") }
                        }
                    }
                }
                Section {
                    Button(L("فرقي ودورياتي", "My teams and leagues"), systemImage: "soccerball") { teams = true }
                    Button(L("قائمتي", "My list"), systemImage: "heart") { path.append(LibraryRoute.favorites) }
                    Button(L("التنزيلات", "Downloads"), systemImage: "arrow.down.circle") { path.append(LibraryRoute.downloads) }
                }
                Button(L("تعديل بروفايلي", "Edit my profile"), systemImage: "pencil") { editing = app.profile }
                Button(app.profiles.count > 1 ? L("كل البروفايلات", "All profiles") : L("إضافة بروفايل", "Add a profile"), systemImage: "person.2.crop.square.stack") { player.close(); app.choosing = true }
                Button(L("الإعدادات", "Settings"), systemImage: "gearshape") { settings = true }
            } label: { ProfileAvatar(profile: app.profile, size: 32) }
                .accessibilityLabel(L("بروفايل \(app.profile.name) والإعدادات", "\(app.profile.name)'s profile and settings"))
        }
    }
    private var jump: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 9) {
                Chip(title: L("أفلام", "Movies"), selected: false) { tab = .movies }
                Chip(title: L("مسلسلات", "Series"), selected: false) { tab = .shows }
                Chip(title: L("مباشر", "Live"), selected: false) { tab = .live }
                Chip(title: L("مباريات", "Matches"), selected: false) { path.append(LibraryRoute.matches) }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 18).padding(.top, 6)
    }

    // MARK: Contents

    @ViewBuilder private var everything: some View {
        movieShelf(L("أحدث الأفلام", "New movies"), latestMovies)
        showShelf(L("أحدث المسلسلات", "New series"), latestShows)
        if !app.continueWatching.isEmpty { continueRow(app.continueWatching) }
        SportShelf { path.append(LibraryRoute.matches) }.id("rows")
        FunShelf()
        channelRow(L("قنواتك المفضلة", "Favourite channels"), app.user.channels.compactMap { app.live.snapshot.byID[$0] })
        TopTen(movies: topMovies)
        myList
        channelRow(L("شاهدتها مؤخرًا", "Recently watched"), app.recentChannels)
        ForEach(app.movies.snapshot.categories.prefix(12)) { c in movieShelf(c.name, Array((app.movies.snapshot.byCategory[c.id] ?? []).prefix(20)), c.id) }
        ForEach(app.shows.snapshot.categories.prefix(8)) { c in showShelf(c.name, Array((app.shows.snapshot.byCategory[c.id] ?? []).prefix(20)), c.id) }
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
                switch route { case .movies: MoviesView(); case .shows: ShowsView(); case .favorites: FavoritesPage(); case .downloads: DownloadsView(); case .matches: MatchesView() }
            }
            .navigationDestination(for: Network.self) { NetworkView(network: $0) }
            .navigationDestination(for: FunRoute.self) { route in
                switch route { case .night: NightView(); case .recap: RecapView(); case .mine: MyChannelsView(); case .multi: MultiView() }
            }
    }
}
