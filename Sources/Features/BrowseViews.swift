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
                NetworkShelf()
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
                    ChannelLogo(name: channel.name, link: channel.logo)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(channel.name).font(.ta(.callout, .semibold)).foregroundStyle(active ? TA.accent : TA.text).lineLimit(1)
                            if active { Image(systemName: "waveform").font(.ta(.caption)).foregroundStyle(TA.accent).symbolEffect(.variableColor.iterative) }
                        }
                        if let now {
                            Text(now.title).font(.ta(.caption)).foregroundStyle(TA.muted).lineLimit(1)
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
        .glassCard(24, tint: active ? TA.accent.opacity(0.25) : nil, interactive: true)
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

/// Sorting and filtering, in the system's own glass menu.
private struct ArrangeMenu: View {
    @Binding var options: ShelfOptions
    var body: some View {
        Menu {
            Picker(selection: $options.order) {
                Text(L("ترتيب الاشتراك", "Subscription order")).tag(ShelfOptions.Order.provider)
                Text(L("المضاف حديثًا", "Recently added")).tag(ShelfOptions.Order.newest)
                Text(L("الأعلى تقييمًا", "Top rated")).tag(ShelfOptions.Order.rating)
                Text(L("سنة الإنتاج", "Release year")).tag(ShelfOptions.Order.year)
                Text(L("الاسم", "Name")).tag(ShelfOptions.Order.name)
            } label: { Label(L("الترتيب", "Sort by"), systemImage: "arrow.up.arrow.down") }
                .pickerStyle(.menu)
            Picker(selection: $options.era) {
                Text(L("كل السنوات", "Any year")).tag(ShelfOptions.Era.any)
                Text(L("آخر سنتين", "Last two years")).tag(ShelfOptions.Era.recent)
                Text(L("2020 وأحدث", "2020 and newer")).tag(ShelfOptions.Era.twenties)
                Text(verbatim: "2010 – 2019").tag(ShelfOptions.Era.tens)
                Text(L("أقدم من 2010", "Before 2010")).tag(ShelfOptions.Era.older)
            } label: { Label(L("السنة", "Year"), systemImage: "calendar") }
                .pickerStyle(.menu)
            Picker(selection: $options.rating) {
                Text(L("كل التقييمات", "Any rating")).tag(0)
                ForEach([6, 7, 8], id: \.self) { Text(L("\($0) وأعلى", "\($0) and up")).tag($0) }
            } label: { Label(L("التقييم", "Rating"), systemImage: "star") }
                .pickerStyle(.menu)
            Toggle(L("اللي ما شفته فقط", "Not watched yet"), systemImage: "eye.slash", isOn: $options.unwatched)
            if options != ShelfOptions() {
                Divider()
                Button(L("مسح الترتيب والتصفية", "Reset"), systemImage: "arrow.counterclockwise", role: .destructive) { options = ShelfOptions() }
            }
        } label: { Image(systemName: options.isNarrowed ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") }
            .tint(options != ShelfOptions() ? TA.accent : TA.text)
            .accessibilityLabel(L("ترتيب وتصفية", "Sort and filter"))
    }
}

/// Every section with its size. Subscriptions can have hundreds, too many to swipe through.
private struct SectionPicker: View {
    let categories: [MediaCategory]
    let count: (String) -> Int
    @Binding var filter: BrowseFilter
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    var body: some View {
        let words = foldForSearch(text).split(separator: " ").map(String.init)
        let shown = categories.filter { c in let name = foldForSearch(c.name); return words.allSatisfy { name.contains($0) } }
        NavigationStack {
            List {
                if words.isEmpty { row(L("الكل", "All"), nil, .all); row(L("المفضلة", "Favourites"), nil, .favorites) }
                ForEach(shown) { row($0.name, count($0.id), .category($0.id)) }
                if shown.isEmpty { Text(L("ما لقينا قسمًا بهذا الاسم", "No section has that name")).foregroundStyle(TA.muted).listRowBackground(Color.clear) }
            }
            .scrollContentBackground(.hidden)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: L("ابحث عن قسم", "Find a section"))
            .navigationTitle(L("الأقسام", "Sections")).toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
        }
        .glassSheet()
    }
    private func row(_ title: String, _ count: Int?, _ value: BrowseFilter) -> some View {
        Button { filter = value; dismiss() } label: {
            HStack {
                Text(title).foregroundStyle(filter == value ? TA.accent : TA.text).fontWeight(filter == value ? .bold : .regular)
                Spacer()
                if let count { Text(count, format: .number).font(.ta(.footnote)).foregroundStyle(TA.muted) }
                if filter == value { Image(systemName: "checkmark").foregroundStyle(TA.accent) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).listRowBackground(TA.row)
    }
}

/// The films and the series pages: the same sections, sorting and filtering around different cards.
private struct TitleShelf<T: Title, Card: View>: View {
    let title: String
    let catalog: Catalog<T>
    let favorites: [Int]
    let watched: () -> Set<Int>
    let key: String
    @ViewBuilder let card: (T) -> Card
    @Environment(AppModel.self) private var app
    @State private var filter = BrowseFilter.all
    @State private var options = ShelfOptions()
    @State private var items: [T]?
    @State private var sections = false

    private struct Request: Hashable { let filter: BrowseFilter; let options: ShelfOptions; let count: Int; let favorites: [Int]; let ready: Bool }

    var body: some View {
        let snapshot = catalog.snapshot
        // The first list needs no work, so it shows at once.
        let shown = items ?? (options == ShelfOptions() ? snapshot.filtered(filter, favorites: favorites) : [])
        NavigationStack {
            ScrollView {
                CategoryBar(categories: snapshot.categories, filter: $filter)
                if options != ShelfOptions(), !shown.isEmpty {
                    Text(L("\(shown.count) نتيجة", "\(shown.count) results")).font(.ta(.footnote)).foregroundStyle(TA.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18)
                }
                if shown.isEmpty {
                    if options.isNarrowed, catalog.state == .ready, items != nil {
                        EmptyNote(icon: "line.3.horizontal.decrease.circle", title: L("ما في شي يطابق التصفية", "Nothing matches these filters"),
                                  text: L("بعض العناوين بدون سنة أو تقييم في اشتراكك.", "Some titles have no year or rating in your subscription."),
                                  action: (L("مسح التصفية", "Clear filters"), { options = ShelfOptions(order: options.order) })).padding(.top, 60)
                    } else { BrowseStatus(state: catalog.state, filter: filter) }
                }
                LazyVGrid(columns: posterColumns, spacing: 16) { ForEach(shown) { card($0).gridDepth() } }
                    .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .refreshable { await catalog.refreshNow(app) }
            .screenBackground()
            .navigationTitle(title)
            .mediaDestinations()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { sections = true } label: { Image(systemName: "square.grid.2x2") }.tint(TA.text).accessibilityLabel(L("الأقسام", "Sections")).disabled(snapshot.categories.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) { ArrangeMenu(options: $options) }
            }
            .sheet(isPresented: $sections) { SectionPicker(categories: snapshot.categories, count: { snapshot.byCategory[$0]?.count ?? 0 }, filter: $filter) }
        }
        .sensoryFeedback(.selection, trigger: options)
        .onAppear {
            #if DEBUG
            if let order = UserDefaults.standard.string(forKey: "testOrder").flatMap(ShelfOptions.Order.init(rawValue:)) { options = ShelfOptions(order: order, rating: 7); return }
            if UserDefaults.standard.bool(forKey: "testSections") { sections = true }
            #endif
            if let data = UserDefaults.standard.data(forKey: key), let saved = try? JSONDecoder().decode(ShelfOptions.self, from: data) { options = saved }
        }
        .onChange(of: options) { UserDefaults.standard.set(try? JSONEncoder().encode(options), forKey: key) }
        // Libraries can hold tens of thousands of titles, so sorting stays off the main thread.
        .task(id: Request(filter: filter, options: options, count: snapshot.items.count, favorites: filter == .favorites ? favorites : [], ready: catalog.state == .ready)) {
            let (filter, options, favorites) = (filter, options, favorites), seen = options.unwatched ? watched() : []
            let list = await Task.detached(priority: .userInitiated) { snapshot.filtered(filter, favorites: favorites).arranged(options, watched: seen) }.value
            if !Task.isCancelled { items = list }
        }
    }
}

struct MoviesView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        TitleShelf(title: L("الأفلام", "Movies"), catalog: app.movies, favorites: app.user.movies, watched: { Set(app.user.history.filter { $0.item.kind == .movie && $0.isFinished }.map(\.item.streamID)) }, key: "shelfMovies") { MovieLink(movie: $0) }
    }
}

struct ShowsView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        TitleShelf(title: L("المسلسلات", "Series"), catalog: app.shows, favorites: app.user.shows, watched: { Set(app.user.history.compactMap(\.item.showID)) }, key: "shelfShows") { ShowLink(show: $0) }
    }
}

struct SearchView: View {
    private enum Scope: Hashable { case all, movies, shows, channels }
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var text = ""
    @State private var channels: [Channel] = []
    @State private var movies: [Movie] = []
    @State private var shows: [Show] = []
    @State private var searched = ""
    /// True when nothing had that exact name and these are the nearest ones.
    @State private var close = false
    @State private var scope = Scope.all
    @State private var recent = UserDefaults.standard.stringArray(forKey: "recentSearches") ?? []

    var body: some View {
        let (c, m, s) = (scope == .all || scope == .channels ? channels : [], scope == .all || scope == .movies ? movies : [], scope == .all || scope == .shows ? shows : [])
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 14) {
                    if searched.isEmpty {
                        if recent.isEmpty {
                            EmptyNote(icon: "magnifyingglass", title: L("ابحث في كل اشتراكك", "Search your whole subscription"), text: L("قنوات وأفلام ومسلسلات", "Channels, movies and series")).padding(.top, 90)
                        } else { recents }
                    } else {
                        GlassGroup(spacing: 6) {
                            HStack(spacing: 8) {
                                chip(L("الكل", "All"), .all); chip(L("أفلام", "Movies"), .movies); chip(L("مسلسلات", "Series"), .shows); chip(L("قنوات", "Channels"), .channels)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                        }
                        if c.isEmpty && m.isEmpty && s.isEmpty {
                            EmptyNote(icon: "magnifyingglass", title: L("ما لقينا شيئًا باسم «\(searched)»", "Nothing found for “\(searched)”")).padding(.top, 60)
                        } else if close {
                            Label(L("ما في نتيجة بنفس الاسم، وهذي أقرب النتائج", "No exact match. These are the closest names"), systemImage: "sparkle.magnifyingglass").font(.ta(.footnote)).foregroundStyle(TA.muted).padding(.horizontal, 16)
                        }
                    }
                    if !m.isEmpty {
                        SectionTitle(title: L("الأفلام", "Movies"))
                        LazyVGrid(columns: posterColumns, spacing: 16) { ForEach(m.prefix(scope == .movies ? 60 : 12)) { MovieLink(movie: $0).gridDepth() } }.padding(.horizontal, 16)
                        if scope == .all, m.count > 12 { more(.movies) }
                    }
                    if !s.isEmpty {
                        SectionTitle(title: L("المسلسلات", "Series"))
                        LazyVGrid(columns: posterColumns, spacing: 16) { ForEach(s.prefix(scope == .shows ? 60 : 12)) { ShowLink(show: $0).gridDepth() } }.padding(.horizontal, 16)
                        if scope == .all, s.count > 12 { more(.shows) }
                    }
                    if !c.isEmpty {
                        SectionTitle(title: L("القنوات", "Channels"))
                        ForEach(c.prefix(scope == .channels ? 60 : 8)) { channel in
                            ChannelRow(channel: channel) { player.play(channel.playItem, queue: channels.map(\.playItem), app: app) }.padding(.horizontal, 16)
                        }
                        if scope == .all, c.count > 8 { more(.channels) }
                    }
                }
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.immediately)
            .screenBackground()
            .navigationTitle(L("بحث", "Search"))
            .searchable(text: $text, prompt: L("قناة، فيلم أو مسلسل", "Channel, movie or series"))
            .onSubmit(of: .search) { remember(text) }
            .mediaDestinations()
            #if DEBUG
            .onAppear { if let words = UserDefaults.standard.string(forKey: "testSearch") { text = words } }
            #endif
            .task(id: "\(text)|\(app.movies.snapshot.items.count)|\(app.shows.snapshot.items.count)|\(app.live.snapshot.items.count)") {
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { return }
                let (a, b, c, query) = (app.live.snapshot, app.movies.snapshot, app.shows.snapshot, text)
                let work = Task.detached(priority: .userInitiated) {
                    let exact = (a.search(query), b.search(query), c.search(query))
                    guard exact.0.isEmpty, exact.1.isEmpty, exact.2.isEmpty else { return (exact, false) }
                    return ((a.searchClose(query, limit: 12), b.searchClose(query), c.searchClose(query)), true)
                }
                let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                if Task.isCancelled { return }
                (channels, movies, shows) = found.0
                close = found.1
                let words = query.trimmingCharacters(in: .whitespaces)
                if words.isEmpty { scope = .all }
                searched = words
                // Someone who stops to look at results has searched for this, even without pressing the key.
                guard words.count > 2, !(channels.isEmpty && movies.isEmpty && shows.isEmpty), !close, (try? await Task.sleep(for: .seconds(3))) != nil else { return }
                remember(words)
            }
        }
    }

    private func chip(_ title: String, _ value: Scope) -> some View { Chip(title: title, selected: scope == value) { withAnimation(.smooth(duration: 0.25)) { scope = value } } }
    private func more(_ value: Scope) -> some View {
        Button { withAnimation(.smooth(duration: 0.25)) { scope = value } } label: {
            Text(L("عرض الكل", "Show all")).font(.ta(.subheadline, .semibold)).foregroundStyle(TA.text).padding(.horizontal, 20).frame(minHeight: 44).glass(Capsule(), interactive: true).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
    private var recents: some View {
        VStack(spacing: 10) {
            HStack {
                SectionTitle(title: L("آخر عمليات البحث", "Recent searches"))
                Button(L("مسح", "Clear")) { withAnimation { recent = [] }; UserDefaults.standard.removeObject(forKey: "recentSearches") }.font(.ta(.subheadline)).foregroundStyle(TA.muted).buttonStyle(.plain).padding(.trailing, 18)
            }
            ForEach(recent, id: \.self) { words in
                Button { text = words } label: {
                    HStack(spacing: 12) { Image(systemName: "clock.arrow.circlepath").foregroundStyle(TA.muted); Text(words).lineLimit(1); Spacer() }
                        .foregroundStyle(TA.text).padding(.horizontal, 18).frame(minHeight: 50).glassCard(20, interactive: true).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).padding(.horizontal, 16)
            }
        }
    }
    private func remember(_ words: String) {
        let words = words.trimmingCharacters(in: .whitespaces)
        guard words.count > 1 else { return }
        // Typing on replaces the shorter search it grew from.
        recent = Array(([words] + recent.filter { !words.hasPrefix($0) && $0 != words }).prefix(8))
        UserDefaults.standard.set(recent, forKey: "recentSearches")
    }
}
