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
