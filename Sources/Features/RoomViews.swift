import SwiftUI

/// Start, join and manage a room.
struct RoomSheet: View {
    @Environment(WatchRoom.self) private var room
    @Environment(PlayerSession.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var leaving = false
    @FocusState private var typing: Bool

    var body: some View {
        @Bindable var room = room
        NavigationStack {
            Group {
                if let current = room.code { inside(current) } else {
                    Form {
                        Group {
                        if let note = room.note { Label(note, systemImage: "info.circle.fill").foregroundStyle(TA.star) }
                        Section {
                            TextField(L("مثلًا: سارة", "For example: Sara"), text: $room.name).focused($typing)
                        } header: { FormHead(L("اسمك في الغرفة", "Your name in the room")) }
                        Section {
                            Button { typing = false; room.create() } label: { Label(L("أنشئ غرفة", "Create a room"), systemImage: "person.2.fill") }
                        } footer: { Text(L("أنت تتحكم بالتشغيل، والباقي يتابعون معك.", "You control playback and everyone follows along.")).font(.ta(.footnote)) }
                        Section {
                            TextField(text: $code, prompt: Text(verbatim: "ABCD-EFGH-JKLM")) { Text(L("كود الغرفة", "Room code")) }
                                .textInputAutocapitalization(.characters).autocorrectionDisabled().monospaced()
                                .environment(\.layoutDirection, .leftToRight)
                            Button { typing = false; room.join(code) } label: { Label(L("انضم", "Join"), systemImage: "arrow.right.circle.fill") }
                                .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty)
                        } header: { FormHead(L("عندك كود؟", "Have a code?")) } footer: {
                            Text(L("كل شخص يشاهد من اشتراكه هو. الرسائل مشفّرة بكود الغرفة وتمر عبر وسيط عام، وتختفي عند الخروج.",
                                   "Everyone watches from their own subscription. Messages are encrypted with the room code, travel through a public relay, and disappear when you leave.")).font(.ta(.footnote)) }
                }
                .listRowBackground(TA.row)
            }
                }
            }
            .glassForm()
            .navigationTitle(L("مشاهدة مع الأصدقاء", "Watch together")).toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
        }
        .glassSheet()
        .environment(\.layoutDirection, AppLanguage.current == .arabic ? .rightToLeft : .leftToRight)
    }

    private func inside(_ current: String) -> some View {
        VStack(spacing: 0) {
            Form {
                Group {
                Section {
                    HStack {
                        Text(RoomCode.pretty(current)).font(.title3.bold().monospaced()).textSelection(.enabled).minimumScaleFactor(0.7).lineLimit(1)
                        Spacer()
                        ShareLink(item: L("تعال نشاهد سوا على \(Brand.name)! كود الغرفة: \(RoomCode.pretty(current))", "Watch with me on \(Brand.name)! Room code: \(RoomCode.pretty(current))")) {
                            Label(L("دعوة", "Invite"), systemImage: "square.and.arrow.up")
                        }
                    }
                    RoomStatus()
                    if room.isHost, player.item == nil { Text(L("اختر فيلمًا أو قناة وتبدأ عند الجميع.", "Pick a movie or channel and it starts for everyone.")).font(.ta(.subheadline)).foregroundStyle(TA.muted) }
                }
                Section {
                    ForEach(room.members) { member in
                        HStack {
                            Text(member.name)
                            if member.id == room.me { Text(L("أنت", "You")).foregroundStyle(TA.muted) }
                            Spacer()
                            if room.isHost, member.id != room.me {
                                Button(L("إخراج", "Remove"), role: .destructive) { room.remove(member) }.buttonStyle(.borderless)
                            }
                        }
                    }
                } header: { FormHead(L("الموجودون (\(room.members.count))", "In the room (\(room.members.count))")) }
                Section {
                    Button(room.isHost ? L("إنهاء الغرفة للجميع", "End room for everyone") : L("مغادرة الغرفة", "Leave room"), role: .destructive) { leaving = true }
                }
                }
                .listRowBackground(TA.row)
            }
            .glassForm().frame(maxHeight: 420)
            ChatPanel(compact: false)
        }
        .confirmationDialog(room.isHost ? L("إنهاء الغرفة للجميع؟", "End the room for everyone?") : L("مغادرة الغرفة؟", "Leave the room?"), isPresented: $leaving, titleVisibility: .visible) {
            Button(room.isHost ? L("إنهاء", "End") : L("مغادرة", "Leave"), role: .destructive) { room.leave() }
        }
    }
}

struct RoomStatus: View {
    @Environment(WatchRoom.self) private var room
    var body: some View {
        if !room.connected {
            Label { Text(L("جارٍ الاتصال بالغرفة…", "Connecting to the room…")) } icon: { ProgressView() }.font(.ta(.subheadline)).foregroundStyle(TA.muted)
        } else if let note = room.note {
            Label(note, systemImage: "info.circle").font(.ta(.subheadline)).foregroundStyle(TA.star)
        } else if !room.joined {
            Label { Text(L("نبحث عن صاحب الغرفة…", "Looking for the host…")) } icon: { ProgressView() }.font(.ta(.subheadline)).foregroundStyle(TA.muted)
        }
    }
}

struct ChatPanel: View {
    /// Compact is the version that sits beside or below the video.
    let compact: Bool
    @Environment(WatchRoom.self) private var room
    @State private var draft = ""

    var body: some View {
        VStack(spacing: 8) {
            if compact {
                HStack {
                    Label("\(room.members.count)", systemImage: "person.2.fill").font(.ta(.subheadline, .semibold))
                    Spacer()
                    Button { room.chatOpen = false } label: { Image(systemName: "xmark").font(.ta(.subheadline, .semibold)).frame(width: 44, height: 36).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel(L("إخفاء الشات", "Hide chat"))
                }
                .padding(.leading, 14)
                RoomStatus().padding(.horizontal, 14)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if room.lines.isEmpty { Text(L("اكتب أول رسالة 👋", "Say hello 👋")).font(.ta(.subheadline)).foregroundStyle(TA.muted).frame(maxWidth: .infinity).padding(.top, 24) }
                    ForEach(room.lines) { row($0) }
                }
                .padding(.horizontal, 14)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            HStack(spacing: 0) {
                ForEach(WatchRoom.emojis, id: \.self) { emoji in
                    Button { room.react(emoji) } label: { Text(emoji).font(.ta(.title2)).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }.buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 8)
            HStack(spacing: 8) {
                TextField(L("رسالة…", "Message…"), text: $draft).submitLabel(.send).onSubmit(send)
                    .padding(.horizontal, 16).frame(minHeight: 46).glass(Capsule(), interactive: true)
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.ta(.headline)).foregroundStyle(TA.accentInk).frame(width: 46, height: 46).glass(Circle(), tint: TA.accent, interactive: true).contentShape(Circle())
                }
                .buttonStyle(.plain).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityLabel(L("إرسال", "Send"))
            }
            .padding(.horizontal, 12).padding(.bottom, 10)
        }
        .foregroundStyle(TA.text)
        .environment(\.layoutDirection, AppLanguage.current == .arabic ? .rightToLeft : .leftToRight)
    }

    private func send() { room.say(draft); draft = "" }

    @ViewBuilder private func row(_ line: WatchRoom.Line) -> some View {
        if line.notice {
            Text(line.text).font(.ta(.caption)).foregroundStyle(TA.muted).frame(maxWidth: .infinity)
        } else {
            let mine = line.from == room.me
            VStack(alignment: .leading, spacing: 2) {
                if !mine { Text(line.name).font(.ta(.caption, .bold)).foregroundStyle(TA.accent) }
                Text(line.text).font(.ta(.subheadline)).foregroundStyle(mine ? TA.accentInk : TA.text)
            }
            .padding(.horizontal, 13).padding(.vertical, 8)
            .glassCard(18, tint: mine ? TA.accent : nil)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

struct ReactionsLayer: View {
    @Environment(WatchRoom.self) private var room
    var body: some View {
        GeometryReader { geo in
            ForEach(room.reactions) { FloatingEmoji(reaction: $0, size: geo.size) }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct FloatingEmoji: View {
    let reaction: WatchRoom.Reaction
    let size: CGSize
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Text(reaction.emoji).font(.system(size: 42))
            .position(x: size.width * reaction.lane, y: up && !still ? size.height * 0.15 : size.height * 0.85)
            .opacity(up ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 2.4)) { up = true } }
    }
}
