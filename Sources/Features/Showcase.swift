import SwiftUI

/// A film or series shown full width at the top of the home screen.
enum Feature: Identifiable, Hashable {
    case movie(Movie), show(Show)
    var id: String { switch self { case .movie(let m): "m\(m.id)"; case .show(let s): "s\(s.id)" } }
    var title: String { switch self { case .movie(let m): m.name; case .show(let s): s.name } }
    var picture: String? { switch self { case .movie(let m): m.poster; case .show(let s): s.poster ?? s.backdrop } }
    var rating: Double { switch self { case .movie(let m): m.rating; case .show(let s): s.rating } }
    var categoryID: String { switch self { case .movie(let m): m.categoryID; case .show(let s): s.categoryID } }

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
    static let height: CGFloat = 600
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityVoiceOverEnabled) private var voice
    @State private var current: String?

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
        .frame(height: Self.height)
        .mask(LinearGradient(stops: [.init(color: .black, location: 0.62), .init(color: .black.opacity(0.75), location: 0.78), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        // Pulling down stretches the picture instead of showing a gap.
        .visualEffect { view, geo in view.scaleEffect(1 + max(0, geo.frame(in: .scrollView(axis: .vertical)).minY) / Self.height, anchor: .bottom) }
        .overlay(alignment: .bottom) { if let shown { caption(shown) } }
        .task(id: "\(current ?? "")\(turning)") {
            guard turning, !still, !voice, features.count > 1, (try? await Task.sleep(for: .seconds(8))) != nil, player.item == nil else { return }
            let i = features.firstIndex { $0.id == (current ?? features[0].id) } ?? 0
            withAnimation(.smooth(duration: 0.9)) { current = features[(i + 1) % features.count].id }
        }
    }

    private func page(_ feature: Feature) -> some View {
        link(feature) {
            Color.clear.overlay { RemoteImage(link: feature.picture, maxPixel: 1400) }.clipped()
                .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom).frame(height: 130) }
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
        }
    }

    private func caption(_ feature: Feature) -> some View {
        VStack(spacing: 13) {
            VStack(spacing: 7) {
                Text(feature.title).font(.ta(.largeTitle, .bold)).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                HStack(spacing: 7) {
                    Text(kind(feature)).lineLimit(1)
                    if feature.rating > 0 {
                        Text(verbatim: "·"); Image(systemName: "star.fill").font(.ta(.caption)).foregroundStyle(TA.star)
                        Text(feature.rating, format: .number.precision(.fractionLength(1)))
                    }
                }
                .font(.ta(.subheadline, .medium)).foregroundStyle(TA.text.opacity(0.85))
            }
            .shadow(color: .black.opacity(0.7), radius: 12)
            .id(feature.id).transition(.opacity)
            .allowsHitTesting(false)
            GlassGroup {
                HStack(spacing: 12) {
                    switch feature {
                    case .movie(let m):
                        Button { player.play(m.playItem(), app: app) } label: { ShowcaseLabel(title: L("تشغيل", "Play"), icon: "play.fill") }.buttonStyle(.plain)
                        FavoriteButton(kind: .movie, id: m.id)
                    case .show(let s):
                        NavigationLink(value: s) { ShowcaseLabel(title: L("الحلقات", "Episodes"), icon: "play.rectangle.on.rectangle.fill") }.buttonStyle(.plain)
                        FavoriteButton(kind: .show, id: s.id)
                    }
                }
            }
            .frame(maxWidth: 300)
            HStack(spacing: 6) {
                ForEach(features) { f in
                    Capsule().fill(.white.opacity(f.id == feature.id ? 0.95 : 0.3)).frame(width: f.id == feature.id ? 18 : 6, height: 6)
                }
            }
            .accessibilityHidden(true)
        }
        .foregroundStyle(TA.text).padding(.horizontal, 28).padding(.bottom, 8)
        .animation(.smooth(duration: 0.4), value: feature.id)
    }
    private func kind(_ feature: Feature) -> String {
        switch feature {
        case .movie(let m): app.movies.snapshot.categories.first { $0.id == m.categoryID }?.name ?? L("فيلم", "Film")
        case .show(let s): app.shows.snapshot.categories.first { $0.id == s.categoryID }?.name ?? L("مسلسل", "Series")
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
            .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 50)
            .glass(Capsule(), tint: .white.opacity(0.92), interactive: true)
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
                .padding(13).padding(.top, 24)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom))
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(TA.line))
            .foregroundStyle(TA.text)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .accessibilityElement(children: .combine)
    }
}

/// The large page title with the room and profile buttons beside it.
struct PageHead: View {
    let title: String
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @Environment(WatchRoom.self) private var room
    @State private var settings = false
    @State private var roomSheet = false
    @State private var editing: Profile?
    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.ta(.largeTitle, .bold)).foregroundStyle(TA.text).shadow(color: .black.opacity(0.5), radius: 8).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { roomSheet = true } label: {
                Image(systemName: "person.2.fill").font(.ta(.subheadline, .semibold)).foregroundStyle(room.active ? TA.accent : TA.text).frame(width: 42, height: 42).glass(Circle(), interactive: true).contentShape(Circle())
            }
            .buttonStyle(.plain).accessibilityLabel(L("مشاهدة مع الأصدقاء", "Watch together"))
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
            } label: { ProfileAvatar(profile: app.profile, size: 42) }
                .accessibilityLabel(L("بروفايل \(app.profile.name) والإعدادات", "\(app.profile.name)'s profile and settings"))
        }
        .padding(.horizontal, 20).padding(.vertical, 6)
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(item: $editing) { ProfileEditor(profile: $0, isNew: false) }
        .sheet(isPresented: $roomSheet) { RoomSheet() }
    }
}
