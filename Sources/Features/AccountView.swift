import SwiftUI

/// Pages pushed from the home and account tabs.
enum LibraryRoute: Hashable { case movies, shows, favorites, downloads }

struct AccountView: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @Environment(WatchRoom.self) private var room
    @State private var settings = false
    @State private var roomSheet = false
    @State private var teams = false
    @State private var editing: Profile?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Button { editing = app.profile } label: {
                        VStack(spacing: 10) {
                            ProfileAvatar(profile: app.profile, size: 96)
                            Text(app.profile.name).font(.ta(.title2, .bold))
                            Text(L("تعديل البروفايل", "Edit profile")).font(.ta(.footnote)).foregroundStyle(TA.muted)
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle()).padding(.vertical, 10)
                    FunShelf().padding(.horizontal, -16)
                    group {
                        Button { teams = true } label: { line("soccerball", L("فرقي ودورياتي", "My teams and leagues"), app.user.teams.count) }
                        NavigationLink(value: LibraryRoute.favorites) { line("heart.fill", L("قائمتي", "My list"), app.user.movies.count + app.user.shows.count) }
                        NavigationLink(value: LibraryRoute.downloads) { line("arrow.down.circle.fill", L("التنزيلات", "Downloads"), app.downloads.count) }
                    }
                    group {
                        Button { roomSheet = true } label: { line("person.2.fill", L("مشاهدة مع الأصدقاء", "Watch together")) }
                        Button { player.close(); app.choosing = true } label: { line("person.2.crop.square.stack.fill", app.profiles.count > 1 ? L("تبديل البروفايل", "Switch profile") : L("إضافة بروفايل", "Add a profile")) }
                        Button { settings = true } label: { line("gearshape.fill", L("الإعدادات", "Settings")) }
                    }
                }
                .buttonStyle(.plain).padding(.horizontal, 16).padding(.bottom, 24)
            }
            .foregroundStyle(TA.text).screenBackground()
            .navigationTitle(L("حسابي", "My account")).toolbarTitleDisplayMode(.inline)
            .mediaDestinations()
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(isPresented: $roomSheet) { RoomSheet() }
        .sheet(isPresented: $teams) { TeamPicker() }
        .sheet(item: $editing) { ProfileEditor(profile: $0, isNew: false) }
    }
    private func group(@ViewBuilder _ content: () -> some View) -> some View { VStack(spacing: 0) { content() }.padding(.vertical, 5).glassCard(26) }
    private func line(_ icon: String, _ title: String, _ count: Int = 0) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).foregroundStyle(TA.accent).frame(width: 28)
            Text(title).font(.ta(.callout, .semibold))
            Spacer()
            if count > 0 { Text(count, format: .number).font(.ta(.subheadline)).foregroundStyle(TA.muted) }
            Image(systemName: "chevron.forward").font(.ta(.caption, .bold)).foregroundStyle(TA.muted)
        }
        .padding(.horizontal, 18).frame(minHeight: 52).contentShape(Rectangle())
    }
}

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
