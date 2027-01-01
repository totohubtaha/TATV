import SwiftUI

/// A poster that opens the title, with quick actions on a long press.
struct MovieLink: View {
    let movie: Movie
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    var body: some View {
        NavigationLink(value: movie) { PosterTile(feature: .movie(movie)) }.buttonStyle(PressStyle())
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
        NavigationLink(value: show) { PosterTile(feature: .show(show)) }.buttonStyle(PressStyle())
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
    }
}
