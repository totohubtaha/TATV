import SwiftUI

struct DownloadButton: View {
    let item: PlayItem
    var plain = false
    @Environment(AppModel.self) private var app
    @State private var asking = false
    private var store: DownloadStore { .shared }

    var body: some View {
        let entry = store.entry(for: item, account: app.current?.id)
        Button {
            if let entry, entry.state != .failed { asking = true } else if let client = app.client { store.start(item, client: client) }
        } label: {
            let face = Group {
                switch entry?.state {
                case .waiting, .running:
                    ZStack {
                        Circle().stroke(.white.opacity(0.2), lineWidth: 3)
                        Circle().trim(from: 0, to: max(entry?.progress ?? 0, 0.03)).stroke(TA.accent, style: .init(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                        Image(systemName: "stop.fill").font(.system(size: 9))
                    }
                    .frame(width: 24, height: 24)
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(TA.accent)
                case .failed: Image(systemName: "exclamationmark.arrow.circlepath").foregroundStyle(TA.live)
                case nil: Image(systemName: "arrow.down.circle")
                }
            }
            .font(.ta(.title3)).foregroundStyle(TA.text).frame(width: 46, height: 46).contentShape(Circle())
            if plain { face } else { face.glass(Circle(), interactive: true) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry?.state == .done ? L("تم التحميل", "Downloaded") : entry == nil ? L("تحميل", "Download") : entry?.state == .failed ? L("إعادة التحميل", "Retry download") : L("جارٍ التحميل", "Downloading"))
        .confirmationDialog(entry?.state == .done ? L("حذف الملف المحمّل؟", "Delete this download?") : L("إيقاف التحميل؟", "Stop this download?"), isPresented: $asking, titleVisibility: .visible) {
            Button(entry?.state == .done ? L("حذف", "Delete") : L("إيقاف", "Stop"), role: .destructive) { if let entry { store.remove(entry) } }
        }
    }
}

struct DownloadsView: View {
    var body: some View {
        DownloadsList().screenBackground()
            .navigationTitle(L("التنزيلات", "Downloads")).toolbarTitleDisplayMode(.inline)
    }
}

struct DownloadsList: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    var body: some View {
        let entries = app.downloads
        List {
            if entries.isEmpty {
                EmptyNote(icon: "arrow.down.circle", title: L("لا توجد تنزيلات", "No downloads"), text: L("اضغط زر التحميل في صفحة أي فيلم أو حلقة.", "Tap the download button on any movie or episode.")).listRowBackground(Color.clear)
            }
            ForEach(entries) { entry in
                HStack(spacing: 13) {
                    Color.clear.frame(width: 54, height: 78).overlay { RemoteImage(link: entry.item.artwork, maxPixel: 200) }.clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.item.title).font(.ta(.subheadline, .semibold)).lineLimit(2)
                        if !entry.item.subtitle.isEmpty { Text(entry.item.subtitle).font(.ta(.caption)).foregroundStyle(TA.muted) }
                        switch entry.state {
                        case .done: Text(entry.bytes.formatted(.byteCount(style: .file))).font(.ta(.caption)).foregroundStyle(TA.muted)
                        case .failed: Text(L("توقف التحميل. اضغط لإعادة المحاولة.", "Download stopped. Tap to retry.")).font(.ta(.caption)).foregroundStyle(TA.live)
                        case .waiting: Text(L("في الانتظار", "Waiting")).font(.ta(.caption)).foregroundStyle(TA.muted)
                        case .running: ProgressStrip(value: entry.progress); Text(entry.bytes.formatted(.byteCount(style: .file))).font(.ta(.caption)).foregroundStyle(TA.muted)
                        }
                    }
                    Spacer(minLength: 0)
                    if entry.state == .done { Image(systemName: "play.fill").foregroundStyle(TA.accent) }
                }
                .foregroundStyle(TA.text).contentShape(Rectangle())
                .onTapGesture {
                    if entry.state == .done { player.play(entry.item, app: app) } else if entry.state == .failed, let client = app.client { DownloadStore.shared.start(entry.item, client: client) }
                }
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
                .swipeActions { Button(L("حذف", "Delete"), role: .destructive) { DownloadStore.shared.remove(entry) } }
                .padding(11).glassCard(24, interactive: true)
                .listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 5, leading: 14, bottom: 5, trailing: 14))
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
    }
}

/// Choose which sections disappear from every list. Opening this screen needs Face ID or the passcode.
struct HiddenSectionsView: View {
    @Environment(AppModel.self) private var app
    @State private var allowed = false
    @State private var refused = false
    @State private var text = ""

    var body: some View {
        Group {
            if allowed {
                List {
                    group(L("القنوات", "Channels"), .channel, app.live.full.categories)
                    group(L("الأفلام", "Movies"), .movie, app.movies.full.categories)
                    group(L("المسلسلات", "Series"), .show, app.shows.full.categories)
                }
                .scrollContentBackground(.hidden)
                .searchable(text: $text, prompt: L("ابحث عن قسم", "Find a section"))
            } else if refused {
                EmptyNote(icon: "lock.fill", title: L("تحتاج تأكيد هويتك", "Confirm it's you"), action: (L("حاول مرة ثانية", "Try again"), { Task { await ask() } }))
            } else { ProgressView() }
        }
        .navigationTitle(L("الأقسام المخفية", "Hidden sections")).toolbarTitleDisplayMode(.inline)
        .task { if !allowed { await ask() } }
    }
    private func ask() async {
        refused = false
        allowed = AppLock.available ? await AppLock.confirm(L("لتعديل الأقسام المخفية", "Change hidden sections")) : true
        refused = !allowed
    }
    @ViewBuilder private func group(_ title: String, _ kind: FavoriteKind, _ categories: [MediaCategory]) -> some View {
        let shown = text.isEmpty ? categories : categories.filter { foldForSearch($0.name).contains(foldForSearch(text)) }
        if !shown.isEmpty {
            Section {
                ForEach(shown) { c in
                    Toggle(c.name, isOn: Binding(get: { !app.isHidden(kind, c.id) }, set: { app.setHidden(kind, c.id, !$0) })).listRowBackground(TA.row)
                }
            } header: { FormHead(title) }
        }
    }
}
