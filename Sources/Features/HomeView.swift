import SwiftUI

struct HomeView: View {
    @Binding var tab: AppTab
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @Environment(WatchRoom.self) private var room
    @State private var settings = false
    @State private var roomSheet = false
    @State private var editing: Profile?
    @State private var latestMovies: [Movie] = []
    @State private var topMovies: [Movie] = []
    @State private var latestShows: [Show] = []

    var body: some View {
        NavigationStack {
            ScrollViewReader { page in
            ScrollView {
                LazyVStack(spacing: 16) {
                    jump
                    if !latestMovies.isEmpty { Billboard(movies: Array(latestMovies.filter { $0.poster != nil }.prefix(8))) }
                    MatchBlock().id("match")
                    FunShelf()
                    if !app.continueWatching.isEmpty { continueRow }
                    if !app.downloads.isEmpty {
                        NavigationLink { DownloadsView() } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.down.circle.fill").font(.ta(.title2)).foregroundStyle(TA.accent)
                                Text(L("التنزيلات", "Downloads")).font(.ta(.headline))
                                Spacer()
                                Text(app.downloads.count, format: .number).foregroundStyle(TA.muted)
                                Image(systemName: "chevron.forward").font(.ta(.footnote, .bold)).foregroundStyle(TA.muted)
                            }
                            .foregroundStyle(TA.text).padding(.horizontal, 18).frame(minHeight: 60)
                            .glassCard(24, interactive: true)
                        }
                        .buttonStyle(PressStyle()).padding(.horizontal, 18).padding(.top, 8)
                    }
                    myList
                    TopTen(movies: topMovies)
                    channelRow(L("قنواتك المفضلة", "Favourite channels"), app.user.channels.compactMap { app.live.snapshot.byID[$0] })
                    channelRow(L("شاهدتها مؤخرًا", "Recently watched"), app.recentChannels)
                    movieShelf(L("أحدث الأفلام", "New movies"), latestMovies)
                    showShelf(L("أحدث المسلسلات", "New series"), latestShows)
                    ForEach(app.movies.snapshot.categories.prefix(12)) { c in movieShelf(c.name, Array((app.movies.snapshot.byCategory[c.id] ?? []).prefix(20))) }
                    ForEach(app.shows.snapshot.categories.prefix(8)) { c in showShelf(c.name, Array((app.shows.snapshot.byCategory[c.id] ?? []).prefix(20))) }
                    status
                }
                .padding(.bottom, 24)
            }
            .refreshable { await Task { async let a: Void = app.refresh(); async let b: Void = FootballStore.shared.refresh(force: true); _ = await (a, b) }.value }
            #if DEBUG
            .task(id: latestMovies.isEmpty) {
                guard !latestMovies.isEmpty, UserDefaults.standard.bool(forKey: "testScroll"), (try? await Task.sleep(for: .seconds(9))) != nil else { return }
                page.scrollTo("match", anchor: .center)
            }
            #endif
            }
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
            .screenBackground()
            .toolbar {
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
                        Button(L("تعديل بروفايلي", "Edit my profile"), systemImage: "pencil") { editing = app.profile }
                        Button(app.profiles.count > 1 ? L("كل البروفايلات", "All profiles") : L("إضافة بروفايل", "Add a profile"), systemImage: "person.2.crop.square.stack") { player.close(); app.choosing = true }
                        Button(L("الإعدادات", "Settings"), systemImage: "gearshape") { settings = true }
                    } label: { ProfileAvatar(profile: app.profile, size: 32) }
                        .accessibilityLabel(L("بروفايل \(app.profile.name) والإعدادات", "\(app.profile.name)'s profile and settings"))
                }
            }
            .toolbarTitleDisplayMode(.inline)
            .mediaDestinations()
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(item: $editing) { ProfileEditor(profile: $0, isNew: false) }
        .sheet(isPresented: $roomSheet) { RoomSheet() }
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

    private var jump: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 9) {
                Chip(title: L("أفلام", "Movies"), selected: false) { tab = .movies }
                Chip(title: L("مسلسلات", "Series"), selected: false) { tab = .shows }
                Chip(title: L("مباشر", "Live"), selected: false) { tab = .live }
                Spacer()
            }
        }
        .padding(.horizontal, 18).padding(.top, 4)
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
                                    .overlay { Image(systemName: "play.fill").font(.ta(.title3)).frame(width: 46, height: 46).glass(Circle()) }
                                    .overlay(alignment: .bottom) { ProgressStrip(value: entry.progress).padding(9) }
                                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                Text(entry.item.title).font(.ta(.footnote, .semibold)).lineLimit(1)
                                Text(entry.item.subtitle.isEmpty ? L("باقي \(clock(entry.duration - entry.position))", "\(clock(entry.duration - entry.position)) left") : entry.item.subtitle)
                                    .font(.ta(.caption)).foregroundStyle(TA.muted).lineLimit(1)
                            }
                            .frame(width: 190).foregroundStyle(TA.text)
                        }
                        .buttonStyle(PressStyle())
                        .rowDepth(0.7)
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
                                ChannelLogo(name: channel.name, link: channel.logo, size: 74)
                                Text(channel.name).font(.ta(.caption)).foregroundStyle(TA.text).lineLimit(1).frame(width: 78)
                            }
                        }
                        .buttonStyle(PressStyle()).rowDepth(0.7)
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
                ForEach(movies) { MovieLink(movie: $0).frame(width: 122).rowDepth() }
                ForEach(shows) { ShowLink(show: $0).frame(width: 122).rowDepth() }
            }
        }
    }
    @ViewBuilder private func movieShelf(_ title: String, _ movies: [Movie]) -> some View {
        if !movies.isEmpty { row(title) { ForEach(movies) { MovieLink(movie: $0).frame(width: 122).rowDepth() } } }
    }
    @ViewBuilder private func showShelf(_ title: String, _ shows: [Show]) -> some View {
        if !shows.isEmpty { row(title) { ForEach(shows) { ShowLink(show: $0).frame(width: 122).rowDepth() } } }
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

/// The large carousel at the top: cards turn like pages of a cube, over a blurred copy of the current poster.
struct Billboard: View {
    let movies: [Movie]
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var current: Int?

    var body: some View {
        let shown = movies.first { $0.id == current } ?? movies.first
        VStack(spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(movies) { movie in
                        NavigationLink(value: movie) { card(movie) }.buttonStyle(.plain)
                            .containerRelativeFrame(.horizontal) { width, _ in min(width, 460) }
                            .rowDepth(1.25)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $current)
            .safeAreaPadding(.horizontal, 38)
            .frame(height: 500)
            .scrollClipDisabled()
            HStack(spacing: 6) {
                ForEach(movies) { m in
                    Capsule().fill(m.id == shown?.id ? TA.accent : .white.opacity(0.25)).frame(width: m.id == shown?.id ? 20 : 6, height: 6)
                }
            }
            .animation(.smooth, value: current).accessibilityHidden(true)
        }
        .background {
            RemoteImage(link: shown?.poster).blur(radius: 60).opacity(0.45).padding(-40).allowsHitTesting(false)
                .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .top, endPoint: .bottom))
        }
    }

    private func card(_ movie: Movie) -> some View {
        DepthCard(link: movie.poster) {
            VStack(spacing: 12) {
                Text(movie.name).font(.ta(.title, .bold)).lineLimit(2).multilineTextAlignment(.center).shadow(radius: 8)
                HStack(spacing: 8) {
                    if movie.rating > 0 {
                        Image(systemName: "star.fill").foregroundStyle(TA.star)
                        Text(movie.rating, format: .number.precision(.fractionLength(1)))
                    }
                    if let category = app.movies.snapshot.categories.first(where: { $0.id == movie.categoryID }) { Text(category.name).lineLimit(1) }
                }
                .font(.ta(.subheadline, .semibold)).foregroundStyle(TA.text.opacity(0.85))
                GlassGroup {
                    HStack(spacing: 12) {
                        Button { player.play(movie.playItem(), app: app) } label: { PrimaryLabel(title: L("تشغيل", "Play"), icon: "play.fill") }
                        FavoriteButton(kind: .movie, id: movie.id)
                    }
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(TA.text).padding(16)
            .glass(RoundedRectangle(cornerRadius: 26, style: .continuous), tint: TA.ground.opacity(0.35), clear: true)
            .padding(10)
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
            .navigationDestination(for: SportRoute.self) { _ in MatchesView() }
            .navigationDestination(for: Network.self) { NetworkView(network: $0) }
            .navigationDestination(for: FunRoute.self) { route in
                switch route { case .night: NightView(); case .recap: RecapView(); case .mine: MyChannelsView(); case .multi: MultiView() }
            }
    }
}
