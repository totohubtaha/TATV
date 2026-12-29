import SwiftUI
import WidgetKit

/// Shows what the widgets look like with this profile's own content, and how to add them.
struct WidgetsPage: View {
    @Environment(AppModel.self) private var app
    @Environment(AppLock.self) private var lock
    var body: some View {
        let board = WidgetSync.shared.board, accent = WidgetTone.color(board.accent)
        ScrollView {
            VStack(spacing: 18) {
                Text(L("اضغط مطولًا على شاشة جوالك، ثم «تعديل»، ثم «إضافة ويدجت»، وابحث عن TA TV.", "Touch and hold your Home Screen, tap Edit, then Add Widget, and search for TA TV."))
                    .font(.ta(.subheadline)).multilineTextAlignment(.center).foregroundStyle(TA.muted)
                if lock.enabled || app.profile.locked {
                    Label(L("القفل مفعّل، فالويدجت ما يعرض أسماء ما تشاهده.", "Lock is on, so widgets don't show what you watch."), systemImage: "lock.fill").font(.ta(.footnote)).foregroundStyle(TA.star)
                }
                tile(L("تابع المشاهدة", "Continue watching"), 160) { WatchingFace(board: board, family: .systemMedium) } ground: { WidgetGround(accent: accent) }
                tile(L("قنواتك", "Your channels"), 160) { ChannelsFace(board: board, family: .systemMedium) } ground: { WidgetGround(accent: accent) }
                tile(L("الاختصارات", "Shortcuts"), 160) { ShortcutsFace(board: board) } ground: { WidgetGround(accent: accent) }
                HStack(alignment: .top, spacing: 14) {
                    tile(L("أيامك المتتالية", "Your streak"), 165) { StreakFace(board: board, family: .systemSmall) } ground: { WidgetGround(accent: .orange) }
                    tile(L("آخر ما شاهدت", "Last watched"), 165) { WatchingFace(board: board, family: .systemSmall) } ground: {
                        if let image = board.watching.first?.image { TileImage(data: image).overlay { LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom) } } else { WidgetGround(accent: accent) }
                    }
                }
                Text(L("بعض شهادات التوقيع تمنع الويدجت من قراءة بيانات التطبيق. إذا بقيت الويدجت فارغة عندك، استخدم ويدجت الاختصارات، فهو يشتغل دائمًا.",
                       "Some signing certificates stop widgets from reading the app's data. If yours stay empty, use the shortcuts widget, which always works.")).font(.ta(.footnote)).foregroundStyle(TA.muted)
            }
            .padding(18).frame(maxWidth: 480).frame(maxWidth: .infinity)
        }
        .foregroundStyle(TA.text).screenBackground()
        .navigationTitle(L("الويدجت", "Widgets")).toolbarTitleDisplayMode(.inline)
        .task { WidgetSync.shared.update(app, locked: lock.enabled) }
    }
    private func tile(_ title: String, _ height: CGFloat, @ViewBuilder face: () -> some View, @ViewBuilder ground: () -> some View) -> some View {
        VStack(spacing: 7) {
            face().foregroundStyle(.white).padding(16).frame(maxWidth: .infinity).frame(height: height)
                .background { Color.clear.overlay { ground() } }.clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.14)))
                .allowsHitTesting(false)
            Text(title).font(.ta(.caption)).foregroundStyle(TA.muted)
        }
    }
}
