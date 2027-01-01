import AVKit
import SwiftUI

private var arabic: Bool { AppLanguage.current == .arabic }

/// Three tabs and the system's separate search button.
struct MainTabs: View {
    @State private var tab = AppTab(rawValue: UserDefaults.standard.string(forKey: "startTab") ?? "") ?? .home
    var body: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: $tab) {
                Tab(L("الرئيسية", "Home"), systemImage: "house.fill", value: AppTab.home) { HomeView(tab: $tab) }
                Tab(L("القنوات", "Channels"), systemImage: "tv.fill", value: AppTab.live) { LiveView() }
                Tab(L("قائمتي", "My list"), systemImage: "square.stack.3d.up.fill", value: AppTab.library) { LibraryView() }
                Tab(L("بحث", "Search"), systemImage: "magnifyingglass", value: AppTab.search, role: .search) { SearchView() }
            }
            .minimizingTabBar()
        } else {
            TabView(selection: $tab) {
                HomeView(tab: $tab).tabItem { Label(L("الرئيسية", "Home"), systemImage: "house.fill") }.tag(AppTab.home)
                LiveView().tabItem { Label(L("القنوات", "Channels"), systemImage: "tv.fill") }.tag(AppTab.live)
                LibraryView().tabItem { Label(L("قائمتي", "My list"), systemImage: "square.stack.3d.up.fill") }.tag(AppTab.library)
                SearchView().tabItem { Label(L("بحث", "Search"), systemImage: "magnifyingglass") }.tag(AppTab.search)
            }
        }
    }
}

/// What the home page is showing.
enum HomeScope: Hashable, Sendable {
    case all, movies, shows, uhd, anime, movieSection(MediaCategory), showSection(MediaCategory)
    var title: String {
        switch self {
        case .all: ""; case .movies: L("الأفلام", "Films"); case .shows: L("المسلسلات", "Series"); case .uhd: "4K HDR"; case .anime: L("الأنمي", "Anime")
        case .movieSection(let c), .showSection(let c): c.name
        }
    }
}

struct HomeShelf: Identifiable, Hashable, Sendable {
    enum Look: Hashable, Sendable { case posters, ranked, wide }
    let id: String
    let title: String
    var look = Look.posters
    let items: [Feature]
}

/// The page's rows, made away from the interface because libraries hold tens of thousands of titles.
struct HomeContent: Sendable {
    var features: [Feature] = []
    var shelves: [HomeShelf] = []
    var fresh = Set<String>()
    struct Names: Sendable { let dontMiss, top, uhd, newMovies, newShows, anime, everything: String }

    init() {}
    init(_ scope: HomeScope, movies: CatalogSnapshot<Movie>, shows: CatalogSnapshot<Show>, names: Names, now: Date = .now) {
        let animeMovies = Set(movies.categories.filter { Titles.isAnime($0.name) }.map(\.id)), animeShows = Set(shows.categories.filter { Titles.isAnime($0.name) }.map(\.id))
        // A section called 4K says it for everything inside.
        let sharpMovies = Set(movies.categories.filter { VideoFacts(name: $0.name).isSharp }.map(\.id)), sharpShows = Set(shows.categories.filter { VideoFacts(name: $0.name).isSharp }.map(\.id))
        func sharp(_ m: Movie) -> Bool { sharpMovies.contains(m.categoryID) || VideoFacts(name: m.name).isSharp }
        func sharp(_ s: Show) -> Bool { sharpShows.contains(s.categoryID) || VideoFacts(name: s.name).isSharp }
        let films: [Movie], series: [Show]
        switch scope {
        case .all: (films, series) = (movies.items, shows.items)
        case .movies: (films, series) = (movies.items, [])
        case .shows: (films, series) = ([], shows.items)
        case .uhd: (films, series) = (movies.items.filter(sharp), shows.items.filter(sharp))
        case .anime: (films, series) = (movies.items.filter { animeMovies.contains($0.categoryID) }, shows.items.filter { animeShows.contains($0.categoryID) })
        case .movieSection(let c): (films, series) = (movies.byCategory[c.id] ?? [], [])
        case .showSection(let c): (films, series) = ([], shows.byCategory[c.id] ?? [])
        }
        let newFilms = films.sorted { $0.added > $1.added }, newSeries = series.sorted { $0.added > $1.added }
        features = Self.mix(newFilms.filter { $0.poster != nil }.prefix(6).map(Feature.movie), newSeries.filter { $0.poster != nil }.prefix(4).map(Feature.show), 8)
        // "New" means the last two weeks, and never more than a handful, because some panels stamp everything with today.
        let edge = now.timeIntervalSince1970 - 14 * 86400
        fresh = Set(newFilms.prefix(40).filter { $0.added > edge }.map { Feature.movie($0).id } + newSeries.prefix(25).filter { $0.added > edge }.map { Feature.show($0).id })

        var out: [HomeShelf] = []
        defer { shelves = out }
        func add(_ id: String, _ title: String, _ items: [Feature], _ look: HomeShelf.Look = .posters) { if !items.isEmpty { out.append(HomeShelf(id: id, title: title, look: look, items: items)) } }
        func good(_ r: Double) -> Bool { r > 0 && r <= 10 }
        let bestFilms = newFilms.prefix(250).filter { good($0.rating) }.sorted { $0.rating > $1.rating }, bestSeries = newSeries.prefix(120).filter { good($0.rating) }.sorted { $0.rating > $1.rating }
        let miss = Self.mix(bestFilms.prefix(14).map(Feature.movie), bestSeries.prefix(8).map(Feature.show), 20)
        add("miss", names.dontMiss, miss.isEmpty ? features : miss)
        let topFilms = films.filter { good($0.rating) && $0.poster != nil }.sorted { $0.rating > $1.rating }.prefix(10).map(Feature.movie)
        let topSeries = series.filter { good($0.rating) && $0.poster != nil }.sorted { $0.rating > $1.rating }.prefix(10).map(Feature.show)
        let top = Array((topFilms + topSeries).sorted { $0.rating > $1.rating }.prefix(10))
        if top.count == 10 { add("top", names.top, top, .ranked) }
        if scope == .all { add("uhd", names.uhd, Self.mix(newFilms.lazy.filter(sharp).prefix(40).map(Feature.movie), newSeries.lazy.filter(sharp).prefix(20).map(Feature.show), 60), .wide) }
        add("films", names.newMovies, newFilms.prefix(60).map(Feature.movie))
        add("series", names.newShows, newSeries.prefix(40).map(Feature.show), .wide)
        switch scope {
        case .movieSection, .showSection, .uhd: add("rest", names.everything, films.map(Feature.movie) + series.map(Feature.show)); return
        default: break
        }
        if scope == .all {
            add("anime", names.anime, Self.mix(newFilms.filter { animeMovies.contains($0.categoryID) }.prefix(20).map(Feature.movie), newSeries.filter { animeShows.contains($0.categoryID) }.prefix(20).map(Feature.show), 30))
        }
        let filmSections = films.isEmpty ? [] : movies.categories.filter { scope == .anime ? animeMovies.contains($0.id) : scope == .movies || !animeMovies.contains($0.id) }
        let seriesSections = series.isEmpty ? [] : shows.categories.filter { scope == .anime ? animeShows.contains($0.id) : scope == .shows || !animeShows.contains($0.id) }
        for i in 0..<max(filmSections.count, seriesSections.count) {
            if i < filmSections.count { let c = filmSections[i]; add("m\(c.id)", c.name, (movies.byCategory[c.id] ?? []).map(Feature.movie)) }
            if i < seriesSections.count { let c = seriesSections[i]; add("s\(c.id)", c.name, (shows.byCategory[c.id] ?? []).map(Feature.show)) }
        }
    }
    /// Two films, then a series, and so on.
    private static func mix(_ films: [Feature], _ series: [Feature], _ most: Int) -> [Feature] {
        var films = films[...], series = series[...], out: [Feature] = []
        while out.count < most, !films.isEmpty || !series.isEmpty {
            for _ in 0..<2 { if let f = films.popFirst() { out.append(f) } }
            if let s = series.popFirst() { out.append(s) }
        }
        return Array(out.prefix(most))
    }
}

struct HomeView: View {
    @Binding var tab: AppTab
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var path = NavigationPath()
    @State private var scope = HomeScope.all
    @State private var page = HomeContent()
    /// Whether the library has anything in 4K, which the whole-library page finds out.
    @State private var hasSharp = false
    @State private var scrolled = false
    @State private var more = false
        private struct Key: Equatable { let movies: UUID, shows: UUID, scope: HomeScope }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .top) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 26) {
                        if !page.features.isEmpty { HomeHero(features: page.features, turning: path.isEmpty && !more).id("top") }
                        ForEach(Array(page.shelves.enumerated()), id: \.element.id) { i, shelf in
                            row(shelf).id("top\(i)")
                            if i == 0, scope == .all { continueRow; HomeMatch(); channels }
                        }
                        status
                    }
                    .padding(.bottom, 30)
                    .background(GeometryReader { geo in Color.clear.preference(key: ScrollTop.self, value: geo.frame(in: .named("home")).minY) })
                }
                .coordinateSpace(.named("home"))
                .onPreferenceChange(ScrollTop.self) { y in let now = y < -330; if now != scrolled { withAnimation(.smooth(duration: 0.25)) { scrolled = now } } }
                .refreshable { await Task { await app.refresh() }.value }
                #if DEBUG
                .onChange(of: page.shelves.count) { if UserDefaults.standard.bool(forKey: "testScroll") { Task { try? await Task.sleep(for: .seconds(4)); withAnimation { proxy.scrollTo("top3", anchor: .top) } } } }
                #endif
                .onChange(of: scope) { proxy.scrollTo("top", anchor: .top) }
            }
            .ignoresSafeArea(edges: .top)
            bar
            }
            .background { Color.black.ignoresSafeArea() }
            .toolbar(.hidden, for: .navigationBar)
            .mediaDestinations()
            .navigationDestination(for: HomeShelf.self) { ShelfGrid(shelf: $0, fresh: page.fresh) }
            .navigationDestination(for: Team.self) { TeamPage(team: $0) }
        }
        .environment(\.freshTitles, page.fresh)
        .task(id: Key(movies: app.movies.revision, shows: app.shows.revision, scope: scope)) {
            let (movies, shows, scope) = (app.movies.snapshot, app.shows.snapshot, scope)
            let names = HomeContent.Names(dontMiss: L("لا تفوّتها", "Don't miss"), top: L("أفضل 10", "Top 10"), uhd: L("بدقة 4K وHDR", "In 4K and HDR"), newMovies: L("أفلام وصلت حديثًا", "New films"), newShows: L("أحدث المسلسلات", "New series"), anime: L("أنمي", "Anime"), everything: L("الكل", "Everything"))
            let made = await Task.detached(priority: .userInitiated) { HomeContent(scope, movies: movies, shows: shows, names: names) }.value
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.35)) { page = made; if scope == .all { hasSharp = made.shelves.contains { $0.id == "uhd" } } } }
        }
        .sheet(isPresented: $more) {
            MoreSheet { choice in
                more = false
                switch choice { case .scope(let s): withAnimation(.smooth) { scope = s }; case .live: tab = .live }
            }
        }
        #if DEBUG
        .onAppear {
            switch UserDefaults.standard.string(forKey: "testShelf") {
            case "movies": scope = .movies; case "shows": scope = .shows; case "uhd": scope = .uhd; case "anime": scope = .anime; case "more": more = true; default: break
            }
        }
        #endif
    }

    // MARK: The top of the page

    private var bar: some View {
        VStack(spacing: 13) {
            HStack(spacing: 20) {
                ProfileMenu()
                Spacer()
                RoutePicker().frame(width: 30, height: 34).accessibilityLabel(L("عرض على التلفزيون", "Play on TV"))
                Button { tab = .search } label: { Image(systemName: "magnifyingglass").font(.system(size: 23, weight: .medium)).frame(width: 34, height: 38).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel(L("بحث", "Search"))
            }
            .padding(.horizontal, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                GlassGroup(spacing: 4) {
                    HStack(spacing: 9) {
                        if scope != .all {
                            Button { withAnimation(.smooth) { scope = .all } } label: { Image(systemName: "xmark").font(.ta(.footnote, .bold)).frame(width: 36, height: 36).glass(Circle(), interactive: true, clear: true).contentShape(Circle()) }
                                .buttonStyle(.plain).accessibilityLabel(L("رجوع للكل", "Back to everything"))
                        }
                        switch scope {
                        case .all:
                            pill(.movies); pill(.shows)
                            if hasSharp { pill(.uhd) }
                            if hasAnime { pill(.anime) }
                        default: pill(scope)
                        }
                        Button { more = true } label: {
                            HStack(spacing: 7) { Text(scope == .all ? L("المزيد", "More") : L("كل التصنيفات", "All categories")); Image(systemName: "chevron.down").font(.ta(.caption2, .bold)) }.modifier(PillFace(on: false))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 2)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.top, 4).padding(.bottom, 12)
        .background {
            // Only a veil over the picture, and solid enough to read once rows pass beneath.
            LinearGradient(stops: [.init(color: .black.opacity(scrolled ? 0.96 : 0.55), location: 0), .init(color: .black.opacity(scrolled ? 0.88 : 0.25), location: 0.68), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .top).allowsHitTesting(false)
        }
    }
    private var hasAnime: Bool { app.movies.snapshot.categories.contains { Titles.isAnime($0.name) } || app.shows.snapshot.categories.contains { Titles.isAnime($0.name) } }
    private func pill(_ s: HomeScope) -> some View {
        Button { withAnimation(.smooth) { scope = scope == s ? .all : s } } label: { Text(s.title).lineLimit(1).modifier(PillFace(on: scope == s)) }
            .buttonStyle(.plain).accessibilityAddTraits(scope == s ? .isSelected : [])
    }

    // MARK: Rows

    private func row(_ shelf: HomeShelf) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text(shelf.title).font(.ta(.title3, .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer()
                if shelf.items.count > 6, shelf.look != .ranked { NavigationLink(value: shelf) { Text(L("عرض الكل", "See all")).font(.ta(.subheadline)).foregroundStyle(TA.muted).contentShape(Rectangle()) }.buttonStyle(.plain) }
            }
            .foregroundStyle(.white).padding(.horizontal, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: shelf.look == .ranked ? 2 : 9) {
                    ForEach(Array(shelf.items.prefix(20).enumerated()), id: \.element.id) { i, feature in
                        switch shelf.look {
                        case .posters: FeatureLink(feature: feature) { PosterTile(feature: feature) }.frame(width: 124)
                        case .ranked: FeatureLink(feature: feature) { RankedPoster(feature: feature, rank: i + 1) }
                        case .wide: FeatureLink(feature: feature) { WideCard(title: feature.clean, subtitle: Titles.genres(feature.genre, arabic: arabic).joined(separator: " • "), link: feature.wide, width: 262) }
                        }
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }
    @ViewBuilder private var continueRow: some View {
        if !app.continueWatching.isEmpty {
            VStack(spacing: 12) {
                Text(L("تابع المشاهدة", "Continue watching")).font(.ta(.title3, .bold)).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(app.continueWatching.prefix(20)) { entry in
                            let item = Recorder.shared.recording(for: entry.item)?.playItem ?? entry.item, left = clock(entry.duration - entry.position)
                            Button { player.play(item, app: app) } label: {
                                WideCard(title: Titles.clean(item.title), subtitle: [item.kind == .episode ? item.subtitle : "", L("باقي \(left)", "\(left) left")].filter { !$0.isEmpty }.joined(separator: " · "),
                                         link: item.showID.flatMap { app.shows.snapshot.byID[$0]?.backdrop } ?? item.artwork, progress: entry.progress, width: 236)
                            }
                            .buttonStyle(PressStyle())
                            .contextMenu { Button(L("إزالة من القائمة", "Remove from list"), systemImage: "xmark", role: .destructive) { app.forget(entry) } }
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
        }
    }
    /// Favourites first, then what was watched lately.
    @ViewBuilder private var channels: some View {
        let favourites = app.user.channels.compactMap { app.live.snapshot.byID[$0] }, known = Set(favourites.map(\.id))
        let all = Array((favourites + app.recentChannels.filter { !known.contains($0.id) }).prefix(20))
        if !all.isEmpty {
            VStack(spacing: 12) {
                HStack {
                    Text(L("قنواتك", "Your channels")).font(.ta(.title3, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { tab = .live } label: { Text(L("كل القنوات", "All channels")).font(.ta(.subheadline)).foregroundStyle(TA.muted).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
                .foregroundStyle(.white).padding(.horizontal, 18)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(all) { c in
                            Button { player.play(c.playItem, queue: all.map(\.playItem), app: app) } label: {
                                VStack(spacing: 7) { ChannelLogo(link: c.logo, size: 76); Text(ChannelBook.title(c.name, fallback: c.name)).font(.ta(.caption)).foregroundStyle(.white.opacity(0.8)).lineLimit(1).frame(width: 82) }
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
        }
    }
    @ViewBuilder private var status: some View {
        let states = [app.movies.state, app.shows.state]
        if page.shelves.isEmpty {
            if states.contains(.loading) || states.contains(.idle) || !app.movies.snapshot.items.isEmpty || !app.shows.snapshot.items.isEmpty {
                VStack(spacing: 14) { ProgressView().controlSize(.large); Text(L("نجهّز مكتبتك…", "Preparing your library…")).foregroundStyle(TA.muted) }.padding(.top, 330)
            } else if let text = states.lazy.compactMap({ s -> String? in if case .failed(let t) = s { t } else { nil } }).first {
                EmptyNote(icon: "wifi.exclamationmark", title: L("ما قدرنا نجيب المكتبة", "Couldn't load your library"), text: text, action: (L("حاول مرة ثانية", "Try again"), { Task { await app.refresh() } })).padding(.top, 240)
            } else { EmptyNote(icon: "film", title: L("اشتراكك ما بيه أفلام ومسلسلات", "Your subscription has no films or series")).padding(.top, 240) }
        }
    }
}

/// The followed team's match, only while it is on or about a day away.
private struct HomeMatch: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    private var soon: (Team, Match)? {
        var best: (Team, Match)?
        for team in app.user.teams {
            guard let match = FootballStore.shared.next(team) else { continue }
            let near = match.state == .live || (match.state == .before && match.date.timeIntervalSinceNow < 30 * 3600)
            if near, best.map({ match.date < $0.1.date }) ?? true { best = (team, match) }
        }
        return best
    }
    var body: some View {
        Group {
            if let found = soon {
                let team: Team = found.0, match: Match = found.1
                VStack(spacing: 12) {
                    Text(match.state == .live ? L("مباراة فريقك الآن", "Your team is playing") : L("مباراة فريقك", "Your team's match")).font(.ta(.title3, .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).accessibilityAddTraits(.isHeader)
                    MatchCard(match: match, team: team).id(match.id)
                }
            } else { Color.clear.frame(height: 0) }
        }
        .task(id: "\(app.user.teams.map(\.id))\(phase == .active)") {
            guard phase == .active, !app.user.teams.isEmpty else { return }
            await app.prepareBook()
            while !Task.isCancelled { for team in app.user.teams { await FootballStore.shared.refresh(team) }; try? await Task.sleep(for: .seconds(60)) }
        }
    }
}

private struct ScrollTop: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
private struct PillFace: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content.font(.ta(.subheadline, .semibold)).foregroundStyle(on ? .black : .white).padding(.horizontal, 17).frame(height: 36)
            .glass(Capsule(), tint: on ? .white : nil, interactive: true, clear: !on)
            .overlay(Capsule().strokeBorder(.white.opacity(on ? 0 : 0.28))).contentShape(Capsule())
    }
}

/// Who is watching, and the way to other profiles and the settings.
private struct ProfileMenu: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var settings = false
    @State private var room = false
    @State private var editing: Profile?
    var body: some View {
        Menu {
            if app.profiles.count > 1 {
                Section { ForEach(app.profiles) { p in Button { Task { await app.select(p) } } label: { Label(p.name, systemImage: p.id == app.profile.id ? "checkmark" : p.locked ? "lock" : "person") } } }
            }
            Button(L("تعديل بروفايلي", "Edit my profile"), systemImage: "pencil") { editing = app.profile }
            Button(app.profiles.count > 1 ? L("كل البروفايلات", "All profiles") : L("إضافة بروفايل", "Add a profile"), systemImage: "person.2.crop.square.stack") { player.close(); app.choosing = true }
            Button(L("مشاهدة مع الأصدقاء", "Watch together"), systemImage: "person.2.wave.2") { room = true }
            Button(L("الإعدادات", "Settings"), systemImage: "gearshape") { settings = true }
        } label: {
            HStack(spacing: 10) {
                ProfileAvatar(profile: app.profile, size: 38)
                Text(app.profile.name).font(.ta(.title3, .bold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.ta(.footnote, .bold))
            }
            .foregroundStyle(.white).contentShape(Rectangle())
        }
        .accessibilityLabel(L("بروفايل \(app.profile.name) والإعدادات", "\(app.profile.name)'s profile and settings"))
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(item: $editing) { ProfileEditor(profile: $0, isNew: false) }
        .sheet(isPresented: $room) { RoomSheet() }
    }
}

/// Live channels and every section of the subscription.
private struct MoreSheet: View {
    enum Choice { case scope(HomeScope), live }
    let pick: (Choice) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var series = false
    var body: some View {
        let movies = app.movies.snapshot, shows = app.shows.snapshot
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 8) {
                    if !app.live.snapshot.items.isEmpty {
                        line(L("القنوات المباشرة", "Live channels"), "dot.radiowaves.left.and.right", app.live.snapshot.items.count) { pick(.live) }
                    }
                    HStack(spacing: 9) {
                        Chip(title: L("الأفلام", "Films"), selected: !series) { withAnimation(.smooth) { series = false } }
                        Chip(title: L("المسلسلات", "Series"), selected: series) { withAnimation(.smooth) { series = true } }
                        Spacer()
                    }
                    .padding(.vertical, 8)
                    if series { ForEach(shows.categories) { c in line(c.name, "play.rectangle.on.rectangle", shows.byCategory[c.id]?.count ?? 0) { pick(.scope(.showSection(c))) } } }
                    else { ForEach(movies.categories) { c in line(c.name, "film", movies.byCategory[c.id]?.count ?? 0) { pick(.scope(.movieSection(c))) } } }
                }
                .padding(18)
            }
            .navigationTitle(L("التصنيفات", "Categories")).toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
        }
        .foregroundStyle(TA.text).glassSheet()
    }
    private func line(_ title: String, _ icon: String, _ count: Int, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 13) {
                Image(systemName: icon).foregroundStyle(TA.accent).frame(width: 26)
                Text(title).font(.ta(.callout, .semibold)).lineLimit(1)
                Spacer()
                Text(count, format: .number).font(.ta(.footnote)).foregroundStyle(TA.muted)
                Image(systemName: "chevron.forward").font(.ta(.caption, .bold)).foregroundStyle(TA.muted)
            }
            .padding(.horizontal, 16).frame(minHeight: 54).background(TA.row, in: RoundedRectangle(cornerRadius: 18, style: .continuous)).contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

/// One row, opened in full.
struct ShelfGrid: View {
    let shelf: HomeShelf
    let fresh: Set<String>
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 170), spacing: 10)], spacing: 10) { ForEach(shelf.items) { f in FeatureLink(feature: f) { PosterTile(feature: f) } } }.padding(16)
        }
        .background { Color.black.ignoresSafeArea() }
        .environment(\.freshTitles, fresh)
        .navigationTitle(shelf.title).toolbarTitleDisplayMode(.inline)
    }
}

// MARK: Pictures

private struct FreshKey: EnvironmentKey { static let defaultValue = Set<String>() }
extension EnvironmentValues {
    /// Titles that arrived lately.
    var freshTitles: Set<String> { get { self[FreshKey.self] } set { self[FreshKey.self] = newValue } }
}
extension Feature {
    var clean: String { Titles.clean(title) }
    var genre: String? { if case .show(let s) = self { s.genre } else { nil } }
    var wide: String? { if case .show(let s) = self { s.backdrop ?? s.poster } else { picture } }
}

struct FeatureLink<Face: View>: View {
    let feature: Feature
    @ViewBuilder let face: Face
    @Environment(AppModel.self) private var app
    var body: some View {
        Group {
            switch feature {
            case .movie(let m): NavigationLink(value: m) { face }
            case .show(let s): NavigationLink(value: s) { face }
            }
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            let on = app.isFavorite(feature.kind, feature.number)
            Button(on ? L("إزالة من قائمتي", "Remove from my list") : L("أضف لقائمتي", "Add to my list"), systemImage: on ? "checkmark" : "plus") { app.toggleFavorite(feature.kind, feature.number) }
        }
    }
}
extension Feature {
    var kind: FavoriteKind { if case .movie = self { .movie } else { .show } }
    var number: Int { switch self { case .movie(let m): m.id; case .show(let s): s.id } }
}

struct PosterTile: View {
    let feature: Feature
    @Environment(\.freshTitles) private var fresh
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Color.clear.aspectRatio(2 / 3, contentMode: .fit)
            .overlay { PosterFace(feature: feature) }
            .clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.07)))
            .overlay(alignment: .topTrailing) {
                if fresh.contains(feature.id) {
                    HStack(spacing: 3) { Text(L("جديد", "New")); Image(systemName: "plus").font(.system(size: 11, weight: .black)).foregroundStyle(TA.accent) }
                        .font(.ta(.caption, .bold)).foregroundStyle(.white).shadow(color: .black, radius: 4).padding(8)
                }
            }
            .overlay(alignment: .bottomLeading) {
                let facts = VideoFacts(name: feature.title)
                if facts.isSharp { Text(verbatim: facts.badges.prefix(2).joined(separator: " ")).font(.system(size: 10, weight: .heavy)).foregroundStyle(.white).padding(.horizontal, 6).frame(height: 19).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.35))).padding(7) }
            }
            .contentShape(shape).accessibilityElement(children: .ignore).accessibilityLabel(feature.clean)
    }
}
/// The poster, or the name on a plain card when the panel has no picture.
private struct PosterFace: View {
    let feature: Feature
    var body: some View {
        if let link = feature.picture { RemoteImage(link: link) } else {
            ZStack { LinearGradient(colors: [Color(white: 0.17), Color(white: 0.07)], startPoint: .top, endPoint: .bottom); Text(feature.clean).font(.ta(.subheadline, .bold)).foregroundStyle(.white).multilineTextAlignment(.center).padding(8) }
        }
    }
}
private struct RankedPoster: View {
    let feature: Feature
    let rank: Int
    var body: some View {
        HStack(alignment: .bottom, spacing: -16) {
            Text(verbatim: "\(rank)").font(.system(size: 118, weight: .black, design: .rounded)).kerning(-8).foregroundStyle(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.18)], startPoint: .top, endPoint: .bottom))
                .frame(height: 104).accessibilityHidden(true)
            PosterTile(feature: feature).frame(width: 124).shadow(color: .black.opacity(0.7), radius: 10)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(L("المرتبة \(rank)، \(feature.clean)", "Number \(rank), \(feature.clean)"))
    }
}

/// A picture that first tries a sharper copy, then the one the panel gave.
struct SharpImage: View {
    let link: String?
    let wide: Bool
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            Color.black
            if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) }
        }
        .task(id: link) {
            image = nil
            for candidate in [Titles.sharper(link, wide: wide), link] {
                guard let url = candidate.flatMap(URL.init(string:)) else { continue }
                if let found = await ImageLoader.shared.image(url, maxPixel: 1500) { if !Task.isCancelled { withAnimation(.easeOut(duration: 0.35)) { image = found } }; return }
                if Task.isCancelled { return }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: The opening picture

/// Details the lists don't carry, fetched only for what is on show.
private struct HeroFacts { var genres: [String] = []; var picture: String?; var wide = false; var video = VideoFacts() }

struct HomeHero: View {
    let features: [Feature]
    var turning = true
    private let height: CGFloat = 640
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityVoiceOverEnabled) private var voice
    @State private var current: String?
    @State private var facts: [String: HeroFacts] = [:]
    @State private var opening = false

    var body: some View {
        let shown = features.first { $0.id == current } ?? features[0]
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) { ForEach(features) { f in picture(f).containerRelativeFrame(.horizontal) } }.scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging).scrollPosition(id: $current)
        .frame(height: height)
        .overlay {
            LinearGradient(stops: [.init(color: .black.opacity(0.12), location: 0), .init(color: .black.opacity(0.12), location: 0.42), .init(color: .black.opacity(0.72), location: 0.66), .init(color: .black, location: 0.85)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
        }
        // Pulling down stretches the picture instead of showing a gap.
        .visualEffect { view, geo in view.scaleEffect(1 + max(0, geo.frame(in: .scrollView(axis: .vertical)).minY) / 640, anchor: .bottom) }
        .overlay(alignment: .bottom) { caption(shown) }
        .task(id: shown.id) { await learn(shown); if let i = features.firstIndex(of: shown) { await learn(features[(i + 1) % features.count]) } }
        .task(id: "\(shown.id)\(turning)") {
            guard turning, !still, !voice, features.count > 1, (try? await Task.sleep(for: .seconds(8))) != nil, player.item == nil else { return }
            let i = features.firstIndex(of: shown) ?? 0
            withAnimation(.smooth(duration: 0.9)) { current = features[(i + 1) % features.count].id }
        }
    }
    private func picture(_ f: Feature) -> some View {
        let known = facts[f.id]
        return FeatureLink(feature: f) {
            Color.clear.overlay(alignment: .top) { SharpImage(link: known?.picture ?? f.picture, wide: known?.wide ?? false).frame(height: height * 0.9) }.frame(height: height).clipped().contentShape(Rectangle())
        }
        .accessibilityLabel(f.clean)
    }
    private func learn(_ f: Feature) async {
        guard facts[f.id] == nil else { return }
        switch f {
        case .movie(let m):
            guard let info = try? await app.client?.movieInfo(m.id) else { return }
            facts[f.id] = HeroFacts(genres: Titles.genres(info.genre, arabic: arabic), picture: info.backdrop ?? m.poster, wide: info.backdrop != nil, video: info.video.merged(VideoFacts(name: m.name)))
            player.expect(info.video, for: m.playItem())
        case .show(let s): facts[f.id] = HeroFacts(genres: Titles.genres(s.genre, arabic: arabic), picture: s.backdrop ?? s.poster, wide: s.backdrop != nil)
        }
    }

    private func caption(_ f: Feature) -> some View {
        let genres = facts[f.id]?.genres ?? []
        return VStack(spacing: 14) {
            VStack(spacing: 9) {
                Text(f.clean).font(.ta(.largeTitle, .bold)).lineLimit(2).minimumScaleFactor(0.65).multilineTextAlignment(.center)
                Text(genres.isEmpty ? section(f) : genres.joined(separator: "  •  ")).font(.ta(.subheadline)).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
                QualityRow(facts: facts[f.id]?.video ?? VideoFacts(name: f.title))
            }
            .id(f.id).transition(.opacity).allowsHitTesting(false)
            GlassGroup(spacing: 8) {
                HStack(spacing: 14) {
                    FeatureLink(feature: f) { round("info.circle") }.accessibilityLabel(L("التفاصيل", "Details"))
                    Button { Task { await play(f) } } label: {
                        HStack(spacing: 10) { if opening { ProgressView().tint(.black) } else { Image(systemName: "play.fill") }; Text(L("شاهد الآن", "Watch now")) }
                            .font(.ta(.headline, .bold)).foregroundStyle(.black).frame(width: 178, height: 46).glass(Capsule(), tint: .white.opacity(0.94), interactive: true).contentShape(Capsule())
                    }
                    .buttonStyle(.plain).disabled(opening)
                    let on = app.isFavorite(f.kind, f.number)
                    Button { withAnimation(.bouncy) { app.toggleFavorite(f.kind, f.number) } } label: { round(on ? "checkmark" : "plus") }
                        .buttonStyle(.plain).sensoryFeedback(.selection, trigger: on).accessibilityLabel(on ? L("إزالة من قائمتي", "Remove from my list") : L("أضف لقائمتي", "Add to my list"))
                }
            }
            HStack(spacing: 7) { ForEach(features) { x in Capsule().fill(.white.opacity(x.id == f.id ? 1 : 0.3)).frame(width: x.id == f.id ? 20 : 6, height: 6) } }.accessibilityHidden(true)
        }
        .foregroundStyle(.white).padding(.horizontal, 26).animation(.smooth(duration: 0.4), value: f.id)
    }
    private func round(_ icon: String) -> some View { Image(systemName: icon).font(.system(size: 19, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: 46, height: 46).glass(Circle(), interactive: true).contentShape(Circle()) }
    private func section(_ f: Feature) -> String {
        switch f {
        case .movie: app.movies.snapshot.categories.first { $0.id == f.categoryID }?.name ?? L("فيلم", "Film")
        case .show: app.shows.snapshot.categories.first { $0.id == f.categoryID }?.name ?? L("مسلسل", "Series")
        }
    }
    private func play(_ f: Feature) async {
        switch f {
        case .movie(let m): player.play(m.playItem(), app: app)
        case .show(let s):
            opening = true
            defer { opening = false }
            guard let info = try? await app.client?.showInfo(s.id) else { return }
            let items = info.seasons.flatMap(\.episodes).map(s.playItem)
            if let next = app.nextUp(s, items) { player.play(next, queue: items, app: app) }
        }
    }
}
