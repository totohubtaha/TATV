import SwiftUI

private var arabic: Bool { AppLanguage.current == .arabic }

extension Genre {
    var title: String {
        switch self {
        case .sport: L("رياضة", "Sports"); case .news: L("أخبار", "News"); case .kids: L("أطفال", "Kids"); case .films: L("أفلام ومسلسلات", "Films and series")
        case .docs: L("وثائقي", "Documentaries"); case .music: L("موسيقى", "Music"); case .faith: L("دينية", "Religious")
        }
    }
    var icon: String {
        switch self { case .sport: "soccerball"; case .news: "newspaper.fill"; case .kids: "balloon.2.fill"; case .films: "film.fill"; case .docs: "globe.europe.africa.fill"; case .music: "music.note"; case .faith: "book.closed.fill" }
    }
}
extension Tongue {
    var title: String {
        switch self {
        case .arabic: L("عربي", "Arabic"); case .kurdish: L("كردي", "Kurdish"); case .english: L("إنكليزي", "English"); case .turkish: L("تركي", "Turkish"); case .persian: L("فارسي", "Persian"); case .french: L("فرنسي", "French")
        case .german: L("ألماني", "German"); case .spanish: L("إسباني", "Spanish"); case .italian: L("إيطالي", "Italian"); case .portuguese: L("برتغالي", "Portuguese"); case .indian: L("هندي", "Indian")
        }
    }
}
extension ChannelFilter.Order {
    var title: String { switch self { case .mine: L("ترتيب الاشتراك", "Subscription order"); case .watched: L("الأكثر مشاهدة عندك", "You watch most"); case .name: L("الاسم", "Name") } }
}

/// A page of channels.
enum ChannelShelf: Hashable {
    case all, search, favorites, genre(Genre), category(MediaCategory)
    var title: String {
        switch self { case .all, .search: L("كل القنوات", "All channels"); case .favorites: L("المفضلة", "Favourites"); case .genre(let g): g.title; case .category(let c): c.name }
    }
    @MainActor func pick(_ entries: [ChannelEntry], _ app: AppModel) -> [ChannelEntry] {
        switch self {
        case .all, .search: return entries
        case .favorites:
            let place = Dictionary(app.user.channels.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a })
            let mine = entries.compactMap { e in e.variants.compactMap { place[$0.id] }.min().map { (e, $0) } }
            return app.user.filter.order == .mine ? mine.sorted { $0.1 < $1.1 }.map(\.0) : mine.map(\.0)
        case .genre(let g): return entries.filter { $0.genre == g }
        case .category(let c): return entries.filter { $0.categoryID == c.id }
        }
    }
}

/// The filtered list, worked out away from the interface because lists can hold tens of thousands of channels.
private struct Sifted: ViewModifier {
    @Binding var entries: [ChannelEntry]?
    @Environment(AppModel.self) private var app
    private struct Key: Equatable { let list: UUID, filter: ChannelFilter }
    func body(content: Content) -> some View {
        content.task(id: Key(list: app.live.revision, filter: app.user.filter)) {
            await app.prepareBook()
            if app.live.snapshot.items.isEmpty { entries = nil; return }
            let (book, filter, plays) = (app.book, app.user.filter, app.user.plays)
            let made = await Task.detached(priority: .userInitiated) { book.entries(filter, plays: plays) }.value
            if !Task.isCancelled { withAnimation(entries == nil ? nil : .smooth(duration: 0.25)) { entries = made } }
        }
    }
}

struct LiveView: View {
    @State private var path = NavigationPath()
    var body: some View { NavigationStack(path: $path) { LivePage(path: $path).mediaDestinations() } }
}

/// The channels page itself, which needs the stack it stands in.
struct LivePage: View {
    @Binding var path: NavigationPath
    @Environment(AppModel.self) private var app
    @State private var entries: [ChannelEntry]?
    @State private var filtering = false

    var body: some View {
        Group {
            ScrollView {
                LazyVStack(spacing: 24) {
                    if let entries {
                        types(entries)
                        TeamBlock()
                        NowRow(entries: entries)
                        shelves(entries)
                        if entries.isEmpty { NothingLeft() }
                    } else if app.live.state == .ready, !app.live.snapshot.items.isEmpty { ProgressView().controlSize(.large).padding(.top, 120) } else { BrowseStatus(state: app.live.state, filter: .all) }
                }
                .padding(.vertical, 10)
            }
            .refreshable { await app.live.refreshNow(app) }
            .screenBackground()
            .navigationTitle(L("القنوات", "Channels"))
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink(value: ChannelShelf.search) { Image(systemName: "magnifyingglass") }.accessibilityLabel(L("بحث في القنوات", "Search channels"))
                    FilterButton(open: $filtering)
                }
            }
            .navigationDestination(for: ChannelShelf.self) { ShelfPage(shelf: $0, path: $path) }
            .navigationDestination(for: Team.self) { TeamPage(team: $0) }
        }
        .modifier(Sifted(entries: $entries))
        .sheet(isPresented: $filtering) { FilterSheet(shelf: .all) }
        #if DEBUG
        .onAppear {
            switch UserDefaults.standard.string(forKey: "testShelf") { case "sport": path.append(ChannelShelf.genre(.sport)); case "filter": filtering = true; default: break }
        }
        #endif
    }

    private func types(_ entries: [ChannelEntry]) -> some View {
        let present = Set(entries.lazy.compactMap(\.genre))
        return ScrollView(.horizontal, showsIndicators: false) {
            GlassGroup(spacing: 4) {
                HStack(spacing: 9) {
                    link(L("الكل", "All"), "square.grid.2x2.fill", .all)
                    ForEach(Genre.allCases.filter(present.contains)) { link($0.title, $0.icon, .genre($0)) }
                }
                .padding(.horizontal, 18).padding(.vertical, 3)
            }
        }
    }
    private func link(_ title: String, _ icon: String, _ shelf: ChannelShelf) -> some View {
        NavigationLink(value: shelf) {
            HStack(spacing: 7) { Image(systemName: icon).foregroundStyle(TA.accent); Text(title) }
                .font(.ta(.subheadline, .semibold)).foregroundStyle(TA.text).padding(.horizontal, 15).frame(minHeight: 42)
                .glass(Capsule(), interactive: true).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// Favourites, each type, and then the subscription's own sections for everything without a type.
    @ViewBuilder private func shelves(_ entries: [ChannelEntry]) -> some View {
        row(.favorites, ChannelShelf.favorites.pick(entries, app))
        let types = Dictionary(grouping: entries.filter { $0.genre != nil }) { $0.genre! }
        ForEach(Genre.allCases) { row(.genre($0), types[$0] ?? []) }
        let rest = Dictionary(grouping: entries.filter { $0.genre == nil }, by: \.categoryID)
        ForEach(app.book.categories) { c in row(.category(c), rest[c.id] ?? []) }
    }
    @ViewBuilder private func row(_ shelf: ChannelShelf, _ list: [ChannelEntry]) -> some View {
        if !list.isEmpty {
            VStack(spacing: 11) {
                NavigationLink(value: shelf) {
                    HStack(spacing: 7) {
                        Text(shelf.title).font(.ta(.title3, .bold)).foregroundStyle(TA.text).lineLimit(1)
                        Text(list.count, format: .number).font(.ta(.subheadline)).foregroundStyle(TA.muted)
                        Image(systemName: "chevron.forward").font(.ta(.footnote, .bold)).foregroundStyle(TA.muted)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 11) { ForEach(list.prefix(15)) { EntryTile(entry: $0, queue: list).frame(width: 118) } }.padding(.horizontal, 18)
                }
            }
        }
    }
}

private struct FilterButton: View {
    @Binding var open: Bool
    @Environment(AppModel.self) private var app
    var body: some View {
        let count = app.user.filter.count
        Button { open = true } label: { Image(systemName: count > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease").foregroundStyle(count > 0 ? TA.accent : TA.text) }
            .accessibilityLabel(count > 0 ? L("الفلترة، \(count) مفعّلة", "Filters, \(count) on") : L("الفلترة", "Filters"))
    }
}

/// Shown when the filters leave nothing, with the way out.
private struct NothingLeft: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if app.user.filter.count > 0 {
            EmptyNote(icon: "line.3.horizontal.decrease", title: L("ما في قنوات تطابق الفلترة", "No channels match your filters"), action: (L("امسح الفلترة", "Clear filters"), { clearFilter(app) }))
        } else { EmptyNote(icon: "tv", title: L("ما في قنوات هنا", "No channels here")) }
    }
}
@MainActor private func clearFilter(_ app: AppModel) {
    var fresh = ChannelFilter()
    (fresh.merge, fresh.order) = (app.user.filter.merge, app.user.filter.order)
    app.setFilter(fresh)
}

/// Large cards of what is being shown at this moment, from the channels someone watches first.
private struct NowRow: View {
    let entries: [ChannelEntry]
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    private struct Showing: Identifiable { let entry: ChannelEntry, now: EPGEntry; var id: Int { entry.id } }
    @State private var found: [Showing] = []
    var body: some View {
        VStack(spacing: 11) {
            if !found.isEmpty {
                SectionTitle(title: L("يعرض الآن", "On now"))
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) { ForEach(found) { card($0.entry, $0.now) } }.padding(.horizontal, 18)
                }
            }
        }
        .task(id: entries.count) { await load() }
    }
    private func card(_ entry: ChannelEntry, _ now: EPGEntry) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return Button { play(entry, found.map(\.entry), app, player) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 5) { Circle().fill(TA.live).frame(width: 7, height: 7); Text(L("مباشر", "Live")) }.font(.ta(.caption, .bold)).padding(.horizontal, 10).frame(height: 26).background(.black.opacity(0.45), in: Capsule())
                    Spacer()
                    QualityMarks(entry: entry, most: 1)
                }
                Spacer(minLength: 0)
                HStack(spacing: 11) {
                    ChannelLogo(link: entry.logo, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(now.title).font(.ta(.callout, .bold)).lineLimit(1)
                        Text(L("\(entry.title) · ينتهي \(hour(now.end))", "\(entry.title) · until \(hour(now.end))")).font(.ta(.caption)).foregroundStyle(TA.text.opacity(0.75)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                ProgressStrip(value: now.progress(at: .now))
            }
            .padding(14).frame(width: 286, height: 164)
            .background { LogoGlow(link: entry.logo) }
            .clipShape(shape).overlay(shape.strokeBorder(TA.line)).foregroundStyle(TA.text).contentShape(shape)
        }
        .buttonStyle(PressStyle()).accessibilityElement(children: .combine)
    }
    private func load() async {
        let mine = Set(app.user.channels), recent = Set(app.recentChannels.map(\.id))
        let order: (ChannelEntry) -> Int = { $0.has(mine) ? 0 : $0.has(recent) ? 1 : $0.genre == .sport ? 2 : $0.genre == .news || $0.genre == .films ? 3 : 4 }
        let tried = entries.enumerated().sorted { (order($0.element), $0.offset) < (order($1.element), $1.offset) }.prefix(24).map(\.element)
        var out: [Showing] = []
        for start in stride(from: 0, to: tried.count, by: 4) where out.count < 8 {
            if Task.isCancelled { return }
            let part = tried[start..<min(start + 4, tried.count)]
            let guides = await withTaskGroup(of: (Int, EPGEntry?).self) { group in
                for entry in part { group.addTask { (entry.id, await app.guide(for: entry.id).first { $0.start <= .now && $0.end > .now }) } }
                return await group.reduce(into: [Int: EPGEntry]()) { if let now = $1.1 { $0[$1.0] = now } }
            }
            out += part.compactMap { e in guides[e.id].map { Showing(entry: e, now: $0) } }
        }
        if !Task.isCancelled { withAnimation(.smooth) { found = Array(out.prefix(8)) } }
    }
}

/// The logo, enlarged and blurred, colours the card behind it.
private struct LogoGlow: View {
    let link: String?
    var body: some View {
        ZStack {
            TA.raised
            RemoteImage(link: link, maxPixel: 120, placeholder: "tv").scaleEffect(1.5).blur(radius: 34).saturation(1.3).opacity(0.7)
            LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
        }
    }
}

func hour(_ date: Date) -> String { date.formatted(.dateTime.hour().minute().locale(AppLanguage.current.locale)) }

/// Plays a channel in the quality used last, with the rest of its list behind it for zapping.
@MainActor func play(_ entry: ChannelEntry, _ list: [ChannelEntry], _ app: AppModel, _ player: PlayerSession, as variant: Channel? = nil) {
    let chosen = (variant ?? app.preferred(entry)).playItem
    var queue = list.map { $0.id == entry.id ? chosen : $0.best.playItem }
    if !queue.contains(chosen) { queue.insert(chosen, at: 0) }
    player.play(chosen, queue: queue, app: app)
}

private struct QualityMarks: View {
    let entry: ChannelEntry
    var most = 3
    var body: some View {
        HStack(spacing: 4) {
            ForEach(entry.qualities.prefix(most), id: \.self) { q in
                Text(verbatim: q.title).font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(q == .uhd ? TA.accentInk : TA.text.opacity(0.85))
                    .padding(.horizontal, 6).frame(height: 18).background(q == .uhd ? TA.accent : .white.opacity(0.12), in: Capsule())
            }
        }
        .fixedSize()
    }
}

/// What a long press offers for a channel.
private struct EntryMenu: View {
    let entry: ChannelEntry
    let queue: [ChannelEntry]
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    var body: some View {
        if entry.variants.count > 1 {
            Section(L("الجودة", "Quality")) {
                ForEach(entry.variants) { v in Button(v.channel.name, systemImage: "play.fill") { play(entry, queue, app, player, as: v.channel) } }
            }
        }
        Button(app.isFavorite(entry) ? L("إزالة من المفضلة", "Remove from favourites") : L("إضافة للمفضلة", "Add to favourites"), systemImage: app.isFavorite(entry) ? "heart.slash" : "heart") { app.toggleFavorite(entry) }
    }
}

struct EntryTile: View {
    let entry: ChannelEntry
    let queue: [ChannelEntry]
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    var body: some View {
        let active = player.item?.isLive == true && entry.has([player.item?.streamID ?? 0])
        Button { play(entry, queue, app, player) } label: {
            VStack(spacing: 8) {
                ChannelLogo(link: entry.logo, size: 62)
                Text(entry.title).font(.ta(.caption, .semibold)).foregroundStyle(active ? TA.accent : TA.text).lineLimit(1)
                Group { if entry.qualities.isEmpty { Color.clear } else { QualityMarks(entry: entry) } }.frame(height: 18)
            }
            .padding(.vertical, 13).padding(.horizontal, 7).frame(maxWidth: .infinity)
            .glassCard(24, tint: active ? TA.accent.opacity(0.25) : nil, interactive: true)
            .overlay(alignment: .topTrailing) { if app.isFavorite(entry) { Image(systemName: "heart.fill").font(.ta(.caption2)).foregroundStyle(TA.accent).padding(10).accessibilityLabel(L("مفضلة", "Favourite")) } }
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(PressStyle()).contextMenu { EntryMenu(entry: entry, queue: queue) }
        .accessibilityElement(children: .combine)
    }
}

/// A channel with what it shows now, when that ends, and its qualities.
struct EntryRow: View {
    let entry: ChannelEntry
    let queue: [ChannelEntry]
    /// Opens a channel's guide.
    let guidePage: (Channel) -> Void
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var guide: [EPGEntry] = []
    var body: some View {
        let active = player.item?.isLive == true && entry.has([player.item?.streamID ?? 0])
        let now = guide.first { $0.start <= .now && $0.end > .now }
        HStack(spacing: 0) {
            Button { play(entry, queue, app, player) } label: {
                HStack(spacing: 13) {
                    ChannelLogo(link: entry.logo)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(entry.title).font(.ta(.callout, .semibold)).foregroundStyle(active ? TA.accent : TA.text).lineLimit(1)
                            if active { Image(systemName: "waveform").font(.ta(.caption)).foregroundStyle(TA.accent).symbolEffect(.variableColor.iterative) }
                        }
                        if let now {
                            HStack(spacing: 5) {
                                Text(now.title).lineLimit(1)
                                Text(verbatim: "·")
                                Text(L("ينتهي \(hour(now.end))", "until \(hour(now.end))")).fixedSize()
                            }
                            .font(.ta(.caption)).foregroundStyle(TA.muted)
                            ProgressStrip(value: now.progress(at: .now))
                        }
                        if !entry.qualities.isEmpty { QualityMarks(entry: entry) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                EntryMenu(entry: entry, queue: queue)
                Button(L("دليل البرامج والتسجيل", "Guide and recording"), systemImage: "list.bullet.rectangle") { guidePage(app.preferred(entry)) }
            } label: { Image(systemName: "ellipsis").foregroundStyle(TA.muted).frame(width: 40, height: 46).contentShape(Rectangle()) }
                .accessibilityLabel(L("خيارات \(entry.title)", "Options for \(entry.title)"))
            let on = app.isFavorite(entry)
            Button { withAnimation(.bouncy) { app.toggleFavorite(entry) } } label: {
                Image(systemName: on ? "heart.fill" : "heart").font(.ta(.title3)).foregroundStyle(on ? TA.accent : TA.text).contentTransition(.symbolEffect(.replace)).frame(width: 44, height: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain).sensoryFeedback(.selection, trigger: on)
            .accessibilityLabel(on ? L("إزالة من المفضلة", "Remove from favourites") : L("إضافة للمفضلة", "Add to favourites"))
        }
        .padding(.vertical, 9).padding(.leading, 11).padding(.trailing, 4)
        .overlay(alignment: .topLeading) { if entry.variants.contains(where: { Recorder.shared.isRecording($0.channel.playItem) }) { Circle().fill(TA.live).frame(width: 11, height: 11).padding(7).accessibilityLabel(L("يسجّل", "Recording")) } }
        .glassCard(24, tint: active ? TA.accent.opacity(0.25) : nil, interactive: true)
        .task {
            // Skip rows that only fly past while scrolling.
            guard (try? await Task.sleep(for: .milliseconds(450))) != nil else { return }
            guide = await app.guide(for: app.preferred(entry).id)
        }
    }
}

/// All channels of one type or section, as rows or squares.
struct ShelfPage: View {
    let shelf: ChannelShelf
    @Binding var path: NavigationPath
    @Environment(AppModel.self) private var app
    @State private var entries: [ChannelEntry]?
    @State private var filtering = false
    @State private var text = ""
    @State private var searching = false

    var body: some View {
        let list = entries.map { shelf.pick($0, app) } ?? []
        let words = foldForSearch(text).split(separator: " ").map(String.init)
        let shown = words.isEmpty ? list : list.filter { e in let key = foldForSearch(e.title); return words.allSatisfy(key.contains) }
        ScrollView {
            LazyVStack(spacing: 10) {
                chips
                HStack {
                    Text(L("\(shown.count) قناة · \(app.user.filter.order.title)", "\(shown.count) channels · \(app.user.filter.order.title)")).font(.ta(.footnote)).foregroundStyle(TA.muted)
                    Spacer()
                }
                .padding(.horizontal, 4)
                if entries == nil { ProgressView().controlSize(.large).padding(.top, 100) } else if shown.isEmpty {
                    if !words.isEmpty { EmptyNote(icon: "magnifyingglass", title: L("ما لقينا قناة باسم «\(text)»", "No channel called “\(text)”")) } else { NothingLeft() }
                }
                if app.user.tiles {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 160), spacing: 11)], spacing: 11) { ForEach(shown) { EntryTile(entry: $0, queue: shown) } }
                } else { ForEach(shown) { EntryRow(entry: $0, queue: shown) { path.append($0) } } }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .scrollDismissesKeyboard(.immediately)
        .screenBackground()
        .navigationTitle(shelf.title).toolbarTitleDisplayMode(.inline)
        .searchable(text: $text, isPresented: $searching, prompt: L("ابحث عن قناة", "Find a channel"))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { withAnimation(.smooth) { app.setTiles(!app.user.tiles) } } label: { Image(systemName: app.user.tiles ? "list.bullet" : "square.grid.2x2") }
                    .accessibilityLabel(app.user.tiles ? L("عرض كقائمة", "Show as a list") : L("عرض كمربعات", "Show as squares"))
                FilterButton(open: $filtering)
            }
        }
        .modifier(Sifted(entries: $entries))
        .sheet(isPresented: $filtering) { FilterSheet(shelf: shelf) }
        .onAppear { if shelf == .search, text.isEmpty { searching = true } }
    }

    /// What is switched on, each with a tap to remove it.
    @ViewBuilder private var chips: some View {
        let f = app.user.filter
        if f.count > 0 {
            ScrollView(.horizontal, showsIndicators: false) {
                GlassGroup(spacing: 4) {
                    HStack(spacing: 8) {
                        ForEach(f.qualities.sorted(), id: \.self) { q in chip(q.title) { $0.qualities.remove(q) } }
                        ForEach(Tongue.allCases.filter(f.tongues.contains)) { t in chip(t.title) { $0.tongues.remove(t) } }
                        ForEach(Genre.allCases.filter(f.genres.contains)) { g in chip(g.title) { $0.genres.remove(g) } }
                        if f.archive { chip(L("بيها أرشيف", "With catch-up")) { $0.archive = false } }
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }
    private func chip(_ title: String, _ remove: @escaping (inout ChannelFilter) -> Void) -> some View {
        Button { var f = app.user.filter; remove(&f); app.setFilter(f) } label: {
            HStack(spacing: 7) { Text(title); Image(systemName: "xmark").font(.ta(.caption2, .bold)).opacity(0.7) }
                .font(.ta(.footnote, .semibold)).foregroundStyle(TA.text).padding(.horizontal, 13).frame(height: 36).glass(Capsule(), tint: TA.accent.opacity(0.3), interactive: true).contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityLabel(L("إزالة \(title)", "Remove \(title)"))
    }
}

struct FilterSheet: View {
    let shelf: ChannelShelf
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ChannelFilter()
    @State private var left: Int?
    var body: some View {
        // Only choices that exist in this subscription are offered.
        let all = app.book.merged
        let qualities = Quality.allCases.filter { q in q != .unmarked && all.contains { $0.qualities.contains(q) } }
        let tongues = Tongue.allCases.filter { t in all.contains { $0.tongue == t } }
        let genres = Genre.allCases.filter { g in all.contains { $0.genre == g } }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if !qualities.isEmpty { group(L("الجودة", "Quality")) { ForEach(qualities, id: \.self) { q in pick(q.title, draft.qualities.contains(q)) { flip(&draft.qualities, q) } } } }
                    if !tongues.isEmpty { group(L("البلد أو اللغة", "Country or language")) { ForEach(tongues) { t in pick(t.title, draft.tongues.contains(t)) { flip(&draft.tongues, t) } } } }
                    if !hidesTypes, !genres.isEmpty { group(L("النوع", "Type")) { ForEach(genres) { g in pick(g.title, draft.genres.contains(g)) { flip(&draft.genres, g) } } } }
                    group(L("الترتيب", "Order")) { ForEach([ChannelFilter.Order.watched, .name, .mine], id: \.self) { o in pick(o.title, draft.order == o) { draft.order = o } } }
                    VStack(spacing: 0) {
                        Toggle(L("دمج القنوات المكررة", "Combine repeated channels"), isOn: $draft.merge).padding(16)
                        Divider().overlay(TA.line).padding(.horizontal, 16)
                        Toggle(L("بيها أرشيف فقط", "With catch-up only"), isOn: $draft.archive).padding(16)
                    }
                    .font(.ta(.callout, .medium)).background(TA.row, in: RoundedRectangle(cornerRadius: 22, style: .continuous)).padding(.horizontal, 18)
                }
                .padding(.vertical, 16)
            }
            .safeAreaInset(edge: .bottom) {
                Button { app.setFilter(draft); dismiss() } label: { PrimaryLabel(title: left.map { L("عرض \($0) قناة", "Show \($0) channels") } ?? L("عرض", "Show"), icon: "checkmark") }
                    .buttonStyle(.plain).padding(.horizontal, 24).padding(.vertical, 10)
            }
            .navigationTitle(L("الفلترة", "Filters")).toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إغلاق", "Close")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("مسح", "Clear")) { let (m, o) = (draft.merge, draft.order); draft = ChannelFilter(); (draft.merge, draft.order) = (m, o) }.disabled(draft.count == 0) }
            }
        }
        .foregroundStyle(TA.text).glassSheet()
        .onAppear { draft = app.user.filter }
        .task(id: Count(filter: draft, channels: app.book.single.count)) {
            let (book, filter) = (app.book, draft)
            let made = await Task.detached(priority: .userInitiated) { book.entries(filter) }.value
            if !Task.isCancelled { left = shelf.pick(made, app).count }
        }
        .sensoryFeedback(.selection, trigger: draft)
    }
    private struct Count: Equatable { let filter: ChannelFilter, channels: Int }
    private var hidesTypes: Bool { if case .genre = shelf { true } else { false } }
    private func flip<V: Hashable>(_ set: inout Set<V>, _ value: V) { if set.remove(value) == nil { set.insert(value) } }
    private func group(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title).font(.ta(.headline, .bold)).accessibilityAddTraits(.isHeader)
            WrapLayout(spacing: 9) { content() }
        }
        .padding(.horizontal, 18)
    }
    private func pick(_ title: String, _ on: Bool, _ run: @escaping () -> Void) -> some View {
        Button { withAnimation(.smooth(duration: 0.2)) { run() } } label: {
            Text(title).font(.ta(.subheadline, .semibold)).foregroundStyle(on ? TA.accentInk : TA.text).padding(.horizontal, 17).frame(minHeight: 42)
                .background(on ? TA.accent : .white.opacity(0.09), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Lays things out like words, moving to a new line when one is full. SwiftUI turns it around for Arabic.
struct WrapLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let spots = place(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? spots.map(\.maxX).max() ?? 0, height: spots.map(\.maxY).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, spot) in zip(subviews, place(bounds.width, subviews)) { view.place(at: CGPoint(x: bounds.minX + spot.minX, y: bounds.minY + spot.minY), proposal: ProposedViewSize(spot.size)) }
    }
    private func place(_ width: CGFloat, _ views: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        return views.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            defer { x += size.width + spacing; line = max(line, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}
