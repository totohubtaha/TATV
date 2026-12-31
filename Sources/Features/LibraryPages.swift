import SwiftUI

/// Pages pushed from the home tab.
enum LibraryRoute: Hashable { case movies, shows, favorites, downloads, matches }

struct FavoritesPage: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let movies = app.user.movies.compactMap { app.movies.snapshot.byID[$0] }, shows = app.user.shows.compactMap { app.shows.snapshot.byID[$0] }
        ScrollView {
            if movies.isEmpty, shows.isEmpty { EmptyNote(icon: "heart", title: L("قائمتك فارغة", "Your list is empty"), text: L("اضغط القلب على أي فيلم أو مسلسل ويظهر هنا.", "Tap the heart on a movie or series and it shows here.")).padding(.top, 90) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 170), spacing: 12, alignment: .top)], spacing: 16) {
                ForEach(movies) { MovieLink(movie: $0) }
                ForEach(shows) { ShowLink(show: $0) }
            }
            .padding(16)
        }
        .screenBackground().navigationTitle(L("قائمتي", "My list")).toolbarTitleDisplayMode(.inline)
    }
}
