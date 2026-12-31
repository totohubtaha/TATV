import SwiftUI

/// A film or series shown full width at the top of the home screen.
enum Feature: Identifiable, Hashable {
    case movie(Movie), show(Show), match(Match)
    var id: String { switch self { case .movie(let m): "m\(m.id)"; case .show(let s): "s\(s.id)"; case .match(let g): "g\(g.id)" } }
    var title: String { switch self { case .movie(let m): m.name; case .show(let s): s.name; case .match(let g): "\(g.home.title(arabic: AppLanguage.current == .arabic)) × \(g.away.title(arabic: AppLanguage.current == .arabic))" } }
    var picture: String? { switch self { case .movie(let m): m.poster; case .show(let s): s.poster ?? s.backdrop; case .match: nil } }
    var rating: Double { switch self { case .movie(let m): m.rating; case .show(let s): s.rating; case .match: 0 } }
    var categoryID: String { switch self { case .movie(let m): m.categoryID; case .show(let s): s.categoryID; case .match: "" } }

    /// Two films, then a series, and so on.
    static func pick(_ movies: [Movie], _ shows: [Show]) -> [Feature] {
        var films = movies.filter { $0.poster != nil }.prefix(8).map(Feature.movie), series = shows.filter { $0.poster != nil }.prefix(3).map(Feature.show), out: [Feature] = []
        while out.count < 8, !films.isEmpty || !series.isEmpty {
            for _ in 0..<2 where !films.isEmpty { out.append(films.removeFirst()) }
            if !series.isEmpty { out.append(series.removeFirst()) }
        }
        return Array(out.prefix(8))
    }
}

/// The opening picture: it fills the screen's width, runs under the glass bar and melts into the page.
struct Showcase: View {
    let features: [Feature]
    /// False while something covers the page, so it doesn't turn unseen.
    var turning = true
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityVoiceOverEnabled) private var voice
    @State private var current: String?
    @State private var plots: [String: String] = [:]

    var body: some View {
        let shown = features.first { $0.id == current } ?? features.first
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(features) { feature in
                    page(feature).containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $current)
        // Nearly the whole screen, with the next row just showing.
        .containerRelativeFrame(.vertical) { height, _ in max(580, height * 0.86) }
        .mask(LinearGradient(stops: [.init(color: .black, location: 0.55), .init(color: .black.opacity(0.7), location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        // Pulling down stretches the picture instead of showing a gap.
        .visualEffect { view, geo in view.scaleEffect(1 + max(0, geo.frame(in: .scrollView(axis: .vertical)).minY) / max(geo.size.height, 1), anchor: .bottom) }
        .overlay(alignment: .bottom) { if let shown { caption(shown) } }
        #if DEBUG
        .task(id: features.map(\.id)) {
            // Turns to the match for its screenshot.
            if UserDefaults.standard.bool(forKey: "testMatch"), let match = features.first(where: { $0.id.hasPrefix("g") }) { current = match.id }
        }
        #endif
        .task(id: shown?.id) {
            guard let shown, plots[shown.id] == nil else { return }
            switch shown {
            case .match: return
            case .show(let s): plots[shown.id] = s.plot ?? ""
            case .movie(let m):
                // Skip pages that only fly past.
                guard (try? await Task.sleep(for: .milliseconds(400))) != nil, let info = try? await app.client?.movieInfo(m.id) else { return }
                withAnimation(.smooth) { plots[shown.id] = info.plot ?? "" }
            }
        }
        .task(id: "\(current ?? "")\(turning)") {
            guard turning, !still, !voice, features.count > 1, (try? await Task.sleep(for: .seconds(8))) != nil, player.item == nil else { return }
            let i = features.firstIndex { $0.id == (current ?? features[0].id) } ?? 0
            withAnimation(.smooth(duration: 0.9)) { current = features[(i + 1) % features.count].id }
        }
    }

    private func page(_ feature: Feature) -> some View {
        link(feature) {
            Color.clear.overlay { if case .match(let game) = feature { MatchPoster(match: game) } else { RemoteImage(link: feature.picture, maxPixel: 1400) } }.clipped()
                .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom).frame(height: 150) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scrollTransition(axis: .horizontal) { view, phase in view.scaleEffect(1 + abs(phase.value) * 0.12).opacity(1 - abs(phase.value) * 0.6) }
        .accessibilityLabel(feature.title)
    }
    @ViewBuilder private func link(_ feature: Feature, @ViewBuilder _ label: () -> some View) -> some View {
        switch feature {
        case .movie(let m): NavigationLink(value: m, label: label)
        case .show(let s): NavigationLink(value: s, label: label)
        case .match: label()
        }
    }

    private func caption(_ feature: Feature) -> some View {
        VStack(spacing: 14) {
            if case .match(let game) = feature { MatchCaption(match: game).id(feature.id).transition(.opacity) } else {
            VStack(spacing: 7) {
                Text(feature.title).font(.ta(.largeTitle, .bold)).lineLimit(2).minimumScaleFactor(0.7)
                let plot = plots[feature.id] ?? ""
                Text(plot.isEmpty ? kind(feature) : plot).font(.ta(.subheadline, .medium)).foregroundStyle(TA.text.opacity(0.82)).lineLimit(2)
            }
            .multilineTextAlignment(.center).shadow(color: .black.opacity(0.8), radius: 12)
            .id(feature.id).transition(.opacity).allowsHitTesting(false)
            Group {
                switch feature {
                case .movie(let m): Button { player.play(m.playItem(), app: app) } label: { ShowcaseLabel(title: L("شاهد الآن", "Watch now"), icon: "play.fill") }
                case .show(let s): NavigationLink(value: s) { ShowcaseLabel(title: L("شاهد الآن", "Watch now"), icon: "play.fill") }
                case .match: EmptyView()
                }
            }
            .buttonStyle(.plain).frame(width: 168)
            }
            HStack(spacing: 6) {
                ForEach(features) { f in Capsule().fill(.white.opacity(f.id == feature.id ? 1 : 0.4)).frame(width: f.id == feature.id ? 20 : 6.5, height: 6.5) }
            }
            .padding(.top, 8).opacity(features.count > 1 ? 1 : 0).accessibilityHidden(true)
        }
        .foregroundStyle(TA.text).padding(.horizontal, 24).padding(.bottom, 6)
        .animation(.smooth(duration: 0.4), value: feature.id)
    }
    private func kind(_ feature: Feature) -> String {
        switch feature {
        case .movie(let m): app.movies.snapshot.categories.first { $0.id == m.categoryID }?.name ?? L("فيلم", "Film")
        case .show(let s): app.shows.snapshot.categories.first { $0.id == s.categoryID }?.name ?? L("مسلسل", "Series")
        case .match: ""
        }
    }
}

/// The bright play button over large pictures.
struct ShowcaseLabel: View {
    let title: String
    let icon: String
    var body: some View {
        HStack(spacing: 8) { Image(systemName: icon); Text(title).lineLimit(1).minimumScaleFactor(0.8) }
            .font(.ta(.headline)).foregroundStyle(.black)
            .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 46)
            .glass(Capsule(), tint: .white, interactive: true)
            .contentShape(Capsule())
    }
}

/// A wide picture with its title on a strip of clear glass.
struct WideCard: View {
    let title: String
    var subtitle = ""
    let link: String?
    var progress: Double?
    var width: CGFloat = 272
    var body: some View {
        Color.clear.frame(width: width, height: width * 9 / 16)
            .overlay { RemoteImage(link: link, maxPixel: 900) }
            .overlay(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 9) {
                        if progress != nil { Image(systemName: "play.fill").font(.ta(.footnote)) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(title).font(.ta(.footnote, .bold)).lineLimit(1)
                            if !subtitle.isEmpty { Text(subtitle).font(.ta(.caption2)).foregroundStyle(TA.text.opacity(0.75)).lineLimit(1) }
                        }
                        Spacer(minLength: 0)
                    }
                    if let progress { ProgressStrip(value: progress) }
                }
                .padding(.horizontal, 13).padding(.vertical, 9)
                .glass(RoundedRectangle(cornerRadius: 17, style: .continuous), tint: .black.opacity(0.3), clear: true)
                .padding(7)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(TA.line))
            .foregroundStyle(TA.text)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .accessibilityElement(children: .combine)
    }
}

/// Everything behind a shelf's title. Without a category it is the newest titles.
struct ShelfRoute: Hashable {
    enum Kind { case movies, shows }
    let kind: Kind
    let title: String
    var category: String?
}

struct ShelfPage: View {
    let route: ShelfRoute
    @Environment(AppModel.self) private var app
    @State private var movies: [Movie] = []
    @State private var shows: [Show] = []
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 12)], spacing: 16) {
                ForEach(movies) { MovieLink(movie: $0) }
                ForEach(shows) { ShowLink(show: $0) }
            }
            .padding(16)
        }
        .screenBackground()
        .navigationTitle(route.title).toolbarTitleDisplayMode(.inline)
        .task {
            let (route, films, series) = (route, app.movies.snapshot, app.shows.snapshot)
            (movies, shows) = await Task.detached(priority: .userInitiated) {
                route.kind == .movies
                    ? (route.category.map { films.byCategory[$0] ?? [] } ?? Array(films.items.sorted { $0.added > $1.added }.prefix(300)), [])
                    : ([], route.category.map { series.byCategory[$0] ?? [] } ?? Array(series.items.sorted { $0.added > $1.added }.prefix(300)))
            }.value
        }
    }
}
