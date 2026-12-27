import SwiftUI

/// What the category bar can be set to.
enum BrowseFilter: Hashable { case all, favorites, category(String) }

struct CategoryBar: View {
    let categories: [MediaCategory]
    @Binding var filter: BrowseFilter
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                GlassGroup(spacing: 6) {
                    LazyHStack(spacing: 9) {
                        chip(L("الكل", "All"), .all)
                        chip(L("المفضلة", "Favourites"), .favorites)
                        ForEach(categories) { chip($0.name, .category($0.id)) }
                    }
                    .padding(.horizontal, 18).padding(.vertical, 4)
                }
            }
            .frame(height: 50)
            .onChange(of: filter) { withAnimation { proxy.scrollTo(filter, anchor: .center) } }
        }
        .sensoryFeedback(.selection, trigger: filter)
    }
    private func chip(_ title: String, _ value: BrowseFilter) -> some View {
        Chip(title: title, selected: filter == value) { withAnimation(.smooth(duration: 0.25)) { filter = value } }.id(value)
    }
}

extension CatalogSnapshot {
    func filtered(_ filter: BrowseFilter, favorites: [Int]) -> [T] {
        switch filter {
        case .all: items
        case .favorites: favorites.compactMap { byID[$0] }
        case .category(let id): byCategory[id] ?? []
        }
    }
}

struct BrowseStatus: View {
    let state: LoadState
    let filter: BrowseFilter
    @Environment(AppModel.self) private var app
    var body: some View {
        switch state {
        case .loading, .idle: ProgressView().controlSize(.large).padding(.top, 120).frame(maxWidth: .infinity)
        case .failed(let text):
            EmptyNote(icon: "wifi.exclamationmark", title: L("ما قدرنا نجيب القائمة", "Couldn't load this list"), text: text,
                      action: (L("حاول مرة ثانية", "Try again"), { Task { await app.refresh() } })).padding(.top, 60)
        case .ready:
            if filter == .favorites {
                EmptyNote(icon: "heart", title: L("ما عندك مفضلة هنا بعد", "No favourites here yet"), text: L("اضغط القلب على أي عنصر ويظهر هنا.", "Tap the heart on anything and it shows up here.")).padding(.top, 60)
            } else {
                EmptyNote(icon: "tray", title: L("لا يوجد محتوى في اشتراكك هنا", "Your subscription has nothing here")).padding(.top, 60)
            }
        }
    }
}

struct LiveView: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var filter = BrowseFilter.all

    var body: some View {
        let channels = app.live.snapshot.filtered(filter, favorites: app.user.channels)
        NavigationStack {
            ScrollView {
                CategoryBar(categories: app.live.snapshot.categories, filter: $filter)
                if channels.isEmpty { BrowseStatus(state: app.live.state, filter: filter) }
                LazyVStack(spacing: 10) {
                    ForEach(channels) { channel in ChannelRow(channel: channel) { player.play(channel.playItem, queue: channels.map(\.playItem), app: app) } }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .refreshable { await app.live.refreshNow(app) }
            .screenBackground()
            .navigationTitle(L("البث المباشر", "Live TV"))
            .mediaDestinations()
        }
    }
}

struct ChannelRow: View {
    let channel: Channel
    let play: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var guide: [EPGEntry] = []

    var body: some View {
        let active = player.item?.id == channel.playItem.id
        let now = guide.first { $0.start <= .now && $0.end > .now }
        HStack(spacing: 0) {
            Button(action: play) {
                HStack(spacing: 13) {
                    ChannelLogo(link: channel.logo)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(channel.name).font(.callout.weight(.semibold)).foregroundStyle(active ? TA.accent : TA.text).lineLimit(1)
                            if active { Image(systemName: "waveform").font(.caption).foregroundStyle(TA.accent).symbolEffect(.variableColor.iterative) }
                        }
                        if let now {
                            Text(now.title).font(.caption).foregroundStyle(TA.muted).lineLimit(1)
                            ProgressStrip(value: now.progress(at: .now))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            NavigationLink(value: channel) {
                Image(systemName: "list.bullet.rectangle").foregroundStyle(TA.muted).frame(width: 44, height: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(L("دليل البرامج", "Programme guide"))
            FavoriteButton(kind: .channel, id: channel.id, plain: true)
        }
        .padding(.vertical, 9).padding(.leading, 11).padding(.trailing, 4)
        // Rows are plain surfaces: glass is kept for controls, as the system does, so long lists stay fast.
        .background(Color.white.opacity(active ? 0.11 : 0.055), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(active ? TA.accent.opacity(0.5) : TA.line))
        .task {
            // Skip rows that only fly past while scrolling.
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { guide = await app.guide(for: channel.id) }
        }
    }
}

extension Catalog {
    /// Runs in its own task, because SwiftUI may cancel a pull-to-refresh when the list redraws.
    func refreshNow(_ app: AppModel) async {
        guard let client = app.client else { return }
        await Task { await load(client, force: true) }.value
    }
}

private let posterColumns = [GridItem(.adaptive(minimum: 104, maximum: 170), spacing: 12, alignment: .top)]

struct MoviesView: View {
    @Environment(AppModel.self) private var app
    @State private var filter = BrowseFilter.all
    var body: some View {
        let movies = app.movies.snapshot.filtered(filter, favorites: app.user.movies)
        NavigationStack {
            ScrollView {
                CategoryBar(categories: app.movies.snapshot.categories, filter: $filter)
                if movies.isEmpty { BrowseStatus(state: app.movies.state, filter: filter) }
                LazyVGrid(columns: posterColumns, spacing: 16) {
                    ForEach(movies) { movie in
                        NavigationLink(value: movie) { PosterCard(title: movie.name, link: movie.poster, rating: movie.rating) }.buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .refreshable { await app.movies.refreshNow(app) }
            .screenBackground()
            .navigationTitle(L("الأفلام", "Movies"))
            .mediaDestinations()
        }
    }
}

struct ShowsView: View {
    @Environment(AppModel.self) private var app
    @State private var filter = BrowseFilter.all
    var body: some View {
        let shows = app.shows.snapshot.filtered(filter, favorites: app.user.shows)
        NavigationStack {
            ScrollView {
                CategoryBar(categories: app.shows.snapshot.categories, filter: $filter)
                if shows.isEmpty { BrowseStatus(state: app.shows.state, filter: filter) }
                LazyVGrid(columns: posterColumns, spacing: 16) {
                    ForEach(shows) { show in
                        NavigationLink(value: show) { PosterCard(title: show.name, link: show.poster, rating: show.rating) }.buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .refreshable { await app.shows.refreshNow(app) }
            .screenBackground()
            .navigationTitle(L("المسلسلات", "Series"))
            .mediaDestinations()
        }
    }
}

struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var text = ""
    @State private var channels: [Channel] = []
    @State private var movies: [Movie] = []
    @State private var shows: [Show] = []
    @State private var searched = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 14) {
                    if searched.isEmpty {
                        EmptyNote(icon: "magnifyingglass", title: L("ابحث في كل اشتراكك", "Search your whole subscription"), text: L("قنوات وأفلام ومسلسلات", "Channels, movies and series")).padding(.top, 90)
                    } else if channels.isEmpty && movies.isEmpty && shows.isEmpty {
                        EmptyNote(icon: "magnifyingglass", title: L("ما لقينا شيئًا باسم «\(searched)»", "Nothing found for “\(searched)”")).padding(.top, 90)
                    }
                    if !channels.isEmpty {
                        SectionTitle(title: L("القنوات", "Channels"))
                        ForEach(channels.prefix(8)) { c in
                            ChannelRow(channel: c) { player.play(c.playItem, queue: channels.map(\.playItem), app: app) }.padding(.horizontal, 16)
                        }
                    }
                    if !movies.isEmpty {
                        SectionTitle(title: L("الأفلام", "Movies"))
                        LazyVGrid(columns: posterColumns, spacing: 16) {
                            ForEach(movies.prefix(30)) { m in NavigationLink(value: m) { PosterCard(title: m.name, link: m.poster, rating: m.rating) }.buttonStyle(PressStyle()) }
                        }
                        .padding(.horizontal, 16)
                    }
                    if !shows.isEmpty {
                        SectionTitle(title: L("المسلسلات", "Series"))
                        LazyVGrid(columns: posterColumns, spacing: 16) {
                            ForEach(shows.prefix(30)) { s in NavigationLink(value: s) { PosterCard(title: s.name, link: s.poster, rating: s.rating) }.buttonStyle(PressStyle()) }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.immediately)
            .screenBackground()
            .navigationTitle(L("بحث", "Search"))
            .searchable(text: $text, prompt: L("قناة، فيلم أو مسلسل", "Channel, movie or series"))
            .mediaDestinations()
            .task(id: text) {
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { return }
                let (a, b, c, query) = (app.live.snapshot, app.movies.snapshot, app.shows.snapshot, text)
                let found = await Task.detached(priority: .userInitiated) { (a.search(query), b.search(query), c.search(query)) }.value
                if Task.isCancelled { return }
                (channels, movies, shows) = found
                searched = query.trimmingCharacters(in: .whitespaces)
            }
        }
    }
}
