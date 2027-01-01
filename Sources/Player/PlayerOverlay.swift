import AVKit
import MediaPlayer
import SwiftUI

struct VideoSurface: UIViewRepresentable {
    let host: VideoHostView
    func makeUIView(context: Context) -> VideoHostView { host }
    func updateUIView(_ view: VideoHostView, context: Context) {}
}

/// One video surface for every size. It never leaves the hierarchy, so playback and Picture in Picture survive resizing.
struct PlayerOverlay: View {
    @Environment(PlayerSession.self) private var player
    @Environment(WatchRoom.self) private var room
    @State private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            if player.item != nil {
                let mini = player.presentation == .mini
                let miniSize = CGSize(width: 208, height: 117)
                let full = CGSize(width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
                                  height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
                let split = room.active && room.chatOpen && player.presentation == .full
                let tall = full.height > full.width
                let side = min(360, full.width * 0.42)
                // The video keeps the top (portrait) or the left (landscape) while chat takes the rest.
                let video = !split ? full : tall ? CGSize(width: full.width, height: full.height * 0.42) : CGSize(width: full.width - side, height: full.height)
                let chat = tall ? CGSize(width: full.width, height: full.height - video.height) : CGSize(width: side, height: full.height)
                let insets = !split ? geo.safeAreaInsets : tall ? EdgeInsets(top: geo.safeAreaInsets.top, leading: 0, bottom: 8, trailing: 0)
                    : EdgeInsets(top: geo.safeAreaInsets.top, leading: geo.safeAreaInsets.leading, bottom: 18, trailing: 8)
                ZStack {
                    if player.presentation == .full { Color.black.opacity(1 - Double(min(drag, 300)) / 420).ignoresSafeArea() }
                    ZStack {
                        VideoSurface(host: player.host)
                        if player.presentation == .full { PlayerControls(insets: insets, drag: $drag) }
                        if mini { MiniControls() }
                        if room.active, player.presentation != .hidden { ReactionsLayer() }
                    }
                    .frame(width: mini ? miniSize.width : video.width, height: mini ? miniSize.height : video.height)
                    .clipShape(RoundedRectangle(cornerRadius: mini ? 22 : drag > 0 ? 34 : 0, style: .continuous))
                    .shadow(color: .black.opacity(mini ? 0.5 : 0), radius: 18, y: 8)
                    .scaleEffect(mini ? 1 : 1 - min(drag, 400) / 1600)
                    .offset(y: mini ? 0 : drag)
                    .position(mini ? CGPoint(x: geo.size.width - miniSize.width / 2 - 14, y: geo.size.height - miniSize.height / 2 - 66)
                                   : CGPoint(x: video.width / 2 - geo.safeAreaInsets.leading, y: video.height / 2 - geo.safeAreaInsets.top))
                    if split {
                        ChatPanel(compact: true)
                            .padding(.top, tall ? 8 : max(geo.safeAreaInsets.top, 12)).padding(.bottom, geo.safeAreaInsets.bottom)
                            .padding(.trailing, tall ? 0 : geo.safeAreaInsets.trailing)
                            .frame(width: chat.width, height: chat.height)
                            .background(TA.ground)
                            .position(x: full.width - chat.width / 2 - geo.safeAreaInsets.leading, y: full.height - chat.height / 2 - geo.safeAreaInsets.top)
                            .transition(.move(edge: tall ? .bottom : .trailing).combined(with: .opacity))
                    }
                }
                .opacity(player.presentation == .hidden ? 0.011 : 1)
                .allowsHitTesting(player.presentation != .hidden)
                .accessibilityHidden(player.presentation == .hidden)
                .transition(.opacity)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .animation(.smooth(duration: 0.35), value: player.presentation)
        .animation(.smooth(duration: 0.3), value: room.chatOpen)
        .animation(.smooth(duration: 0.25), value: player.item == nil)
        .statusBarHidden(player.presentation == .full)
        .persistentSystemOverlays(player.presentation == .full ? .hidden : .automatic)
        .onChange(of: player.presentation) { drag = 0; if player.presentation != .full { Rotation.portrait() } }
    }
}

@MainActor
enum Rotation {
    static func request(_ mask: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
    }
    static func portrait() { request(.portrait) }
}

private struct MiniControls: View {
    @Environment(PlayerSession.self) private var player
    var body: some View {
        ZStack {
            Color.black.opacity(0.18).contentShape(Rectangle()).onTapGesture { player.presentation = .full }
                .accessibilityLabel(L("تكبير المشغل", "Expand player")).accessibilityAddTraits(.isButton)
            GlassGroup {
                HStack(spacing: 14) {
                    button(player.isPlaying ? "pause.fill" : "play.fill", player.isPlaying ? L("إيقاف مؤقت", "Pause") : L("تشغيل", "Play")) { player.toggle() }
                    button("xmark", L("إغلاق", "Close")) { player.close() }
                }
            }
        }
    }
    private func button(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.ta(.headline)).foregroundStyle(.white).frame(width: 46, height: 46).glass(Circle(), interactive: true).contentShape(Circle()) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }
}

struct PlayerControls: View {
    let insets: EdgeInsets
    @Binding var drag: CGFloat
    @Environment(PlayerSession.self) private var player
    @Environment(AppModel.self) private var app
    @State private var visible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrub: Double?
    @State private var mode: DragMode?
    @State private var level: (icon: String, value: Double)?
    @State private var startLevel = 0.0
    @State private var skipHint = 0.0
    @State private var hintTask: Task<Void, Never>?
    @State private var speeding = false
    @State private var channels = false
    @State private var roomSheet = false
    @State private var recordSheet = false
    @State private var flagged = 0
    private var recorder: Recorder { .shared }
    @Environment(WatchRoom.self) private var room
    private enum DragMode { case brightness, volume, dismiss, ignore }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                gestures(geo.size)
                if visible || player.phase == .failed {
                    LinearGradient(colors: [.black.opacity(0.55), .clear, .clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
                    GlassGroup(spacing: 8) {
                        VStack(spacing: 0) {
                            top
                            if recorder.isRecording(player.item) { recordingBar.padding(.top, 12) }
                            if player.liveReturn != nil { backToLive.padding(.top, 12) }
                            Spacer()
                            if player.phase != .failed { bottom }
                        }
                        .padding(.top, max(insets.top, 16)).padding(.bottom, max(insets.bottom, 18))
                        .padding(.leading, max(insets.leading, 16)).padding(.trailing, max(insets.trailing, 16))
                    }
                    .transition(.opacity)
                    if player.phase == .failed { failure } else if player.followsHost { hostNote.transition(.opacity) } else { center.transition(.opacity) }
                } else if player.phase == .loading { ProgressView().controlSize(.large).tint(.white) }
                hints
            }
        }
        .foregroundStyle(.white)
        .animation(.easeInOut(duration: 0.2), value: visible)
        .onAppear { scheduleHide() }
        .onChange(of: player.phase) { if player.phase == .playing { scheduleHide() } else if player.phase != .loading { visible = true } }
        .onChange(of: player.item?.id) { visible = true; scheduleHide() }
        .sheet(isPresented: $channels) { ChannelDrawer() }
        .sheet(isPresented: $roomSheet) { RoomSheet() }
        .sheet(isPresented: $recordSheet) { if let item = player.item { RecordSheet(channel: item) } }
        .sensoryFeedback(.success, trigger: flagged)
        .onDisappear { hideTask?.cancel() }
    }

    // MARK: Bars

    private var top: some View {
        HStack(spacing: 10) {
            round("chevron.down", L("تصغير", "Minimise")) { player.presentation = .mini }
            VStack(alignment: .leading, spacing: 1) {
                Text(player.item.map { $0.isLive ? $0.title : Titles.clean($0.title) } ?? "").font(.ta(.headline)).lineLimit(1)
                if let sub = player.item?.subtitle, !sub.isEmpty { Text(sub).font(.ta(.caption)).foregroundStyle(.white.opacity(0.75)).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).shadow(radius: 6)
            .overlay(alignment: .bottomLeading) { QualityRow(facts: player.video).fixedSize().offset(y: 28) }
            HStack(spacing: 0) {
                bare(room.active ? "bubble.left.and.bubble.right.fill" : "person.2", room.active ? L("الشات", "Chat") : L("مشاهدة مع الأصدقاء", "Watch together")) {
                    if room.active { room.chatOpen.toggle() } else { roomSheet = true }
                }
                .overlay(alignment: .topTrailing) {
                    if room.unread > 0 { Text(verbatim: "\(min(room.unread, 99))").font(.ta(.caption2, .bold)).padding(.horizontal, 5).background(TA.live, in: Capsule()).offset(x: -2, y: 5).allowsHitTesting(false) }
                }
                bare("pip.enter", L("نافذة عائمة", "Picture in Picture")) { player.togglePictureInPicture() }
                if player.engineKind == .apple { RoutePicker().frame(width: 44, height: 46).accessibilityLabel("AirPlay") }
                more
            }
            .padding(.horizontal, 4).glass(Capsule(), interactive: true)
        }
    }

    /// What can be done with the recording under way, without leaving the picture.
    private var recordingBar: some View {
        HStack(spacing: 10) {
            Button { recordSheet = true } label: {
                HStack(spacing: 8) {
                    Circle().fill(TA.live).frame(width: 9, height: 9)
                    Text(clock(recorder.seconds)).font(.ta(.subheadline, .bold)).monospacedDigit()
                }
                .padding(.horizontal, 15).frame(height: 40).glass(Capsule(), tint: TA.live.opacity(0.25), interactive: true).contentShape(Capsule())
            }
            .accessibilityLabel(L("يسجّل \(clock(recorder.seconds))", "Recording \(clock(recorder.seconds))"))
            pill(L("إعادة 30 ث", "Replay 30s"), "gobackward.30") { player.replay() }.disabled(recorder.seconds < 10)
            pill(flagged > 0 ? L("انحفظت", "Saved") : L("علامة هدف", "Mark"), flagged > 0 ? "checkmark" : "flag.fill") {
                recorder.mark()
                flagged += 1
                scheduleHide()
                Task { try? await Task.sleep(for: .seconds(2)); flagged = 0 }
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain)
    }
    private var backToLive: some View {
        HStack {
            pill(L("رجوع للمباشر", "Back to live"), "dot.radiowaves.left.and.right") { player.returnToLive() }
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain)
    }
    private func pill(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.ta(.footnote, .semibold)).lineLimit(1).padding(.horizontal, 13).frame(height: 40).glass(Capsule(), interactive: true).contentShape(Capsule())
        }
    }

    private var more: some View {
        Menu {
            if room.active { Button(L("إدارة الغرفة", "Manage room"), systemImage: "person.2") { roomSheet = true } }
            if player.item?.isLive == false, !player.followsHost {
                Menu(L("السرعة", "Speed"), systemImage: "gauge.with.needle") {
                    ForEach([0.5, 0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { value in
                        Toggle("\(value.formatted())×", isOn: Binding(get: { player.rate == value }, set: { _ in player.setRate(value) }))
                    }
                }
            }
            let audio = player.engine?.audioTracks ?? [], text = player.engine?.textTracks ?? []
            if audio.count > 1 {
                Menu(L("الصوت", "Audio"), systemImage: "speaker.wave.2") {
                    ForEach(audio) { t in Toggle(t.name, isOn: Binding(get: { t.selected }, set: { _ in player.engine?.selectAudio(t.id) })) }
                }
            }
            if !text.isEmpty {
                Menu(L("الترجمة", "Subtitles"), systemImage: "captions.bubble") {
                    Toggle(L("بدون", "Off"), isOn: Binding(get: { !text.contains(where: \.selected) }, set: { _ in player.engine?.selectText(nil) }))
                    ForEach(text) { t in Toggle(t.name, isOn: Binding(get: { t.selected }, set: { _ in player.engine?.selectText(t.id) })) }
                }
            }
            Toggle(L("ملء الشاشة", "Fill screen"), systemImage: "arrow.up.left.and.arrow.down.right", isOn: Binding(get: { player.fill }, set: { player.fill = $0 }))
            Menu(L("مؤقت النوم", "Sleep timer"), systemImage: "moon") {
                ForEach([15, 30, 60, 90], id: \.self) { m in Button(L("بعد \(m) دقيقة", "In \(m) minutes")) { player.setSleep(minutes: m) } }
                if player.sleepAt != nil { Button(L("إلغاء المؤقت", "Cancel timer"), role: .destructive) { player.setSleep(minutes: nil) } }
            }
            Divider()
            Button(L("إغلاق المشغل", "Close player"), systemImage: "xmark", role: .destructive) { player.close() }
        } label: { Image(systemName: "ellipsis").font(.ta(.body, .semibold)).frame(width: 44, height: 46).contentShape(Rectangle()) }
            .accessibilityLabel(L("خيارات", "Options"))
    }

    private var center: some View {
        let live = player.item?.isLive == true
        return GlassGroup(spacing: 24) {
            HStack(spacing: 30) {
                if live {
                    round("backward.end.fill", L("القناة السابقة", "Previous channel"), 58) { player.step(-1) }.disabled(!player.hasPrevious)
                } else { round("gobackward.10", L("رجوع 10 ثوانٍ", "Back 10 seconds"), 58) { player.skip(-10); scheduleHide() } }
                Button { player.toggle(); scheduleHide() } label: {
                    Group {
                        if player.phase == .loading { ProgressView().controlSize(.large).tint(.white) } else {
                            Image(systemName: player.phase == .ended ? "arrow.counterclockwise" : player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 34)).contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .frame(width: 82, height: 82).glass(Circle(), interactive: true).contentShape(Circle())
                }
                .buttonStyle(.plain).accessibilityLabel(player.isPlaying ? L("إيقاف مؤقت", "Pause") : L("تشغيل", "Play"))
                if live {
                    round("forward.end.fill", L("القناة التالية", "Next channel"), 58) { player.step(1) }.disabled(!player.hasNext)
                } else { round("goforward.10", L("تقديم 10 ثوانٍ", "Forward 10 seconds"), 58) { player.skip(10); scheduleHide() } }
            }
        }
    }

    private var hostNote: some View {
        HStack(spacing: 10) {
            if player.phase == .loading { ProgressView().tint(.white) } else { Image(systemName: "crown.fill").foregroundStyle(TA.star) }
            Text(L("صاحب الغرفة يتحكم بالتشغيل", "The host controls playback")).font(.ta(.subheadline, .semibold))
        }
        .padding(.horizontal, 18).frame(height: 46).glass(Capsule()).allowsHitTesting(false)
    }

    private var bottom: some View {
        HStack(spacing: 12) {
            if player.item?.isLive == true {
                HStack(spacing: 7) {
                    Circle().fill(TA.live).frame(width: 8, height: 8)
                    Text(L("مباشر", "LIVE")).font(.ta(.subheadline, .bold))
                }
                .padding(.horizontal, 16).frame(height: 46).glass(Capsule())
                Spacer()
                let on = recorder.isRecording(player.item)
                Button { recordSheet = true } label: {
                    Image(systemName: "record.circle").font(.ta(.title3, .semibold)).foregroundStyle(on ? TA.live : .white).symbolEffect(.pulse, isActive: on)
                        .frame(width: 46, height: 46).glass(Circle(), interactive: true).contentShape(Circle())
                }
                .buttonStyle(.plain).accessibilityLabel(on ? L("التسجيل شغال", "Recording") : L("تسجيل", "Record"))
                if player.queue.count > 1, !player.followsHost { round("list.bullet", L("القنوات", "Channels")) { channels = true } }
            } else {
                HStack(spacing: 12) {
                    Text(clock(scrub ?? player.position)).font(.ta(.footnote, .semibold)).monospacedDigit()
                    Slider(value: Binding(get: { min(scrub ?? player.position, max(player.duration, 1)) }, set: { scrub = $0 }), in: 0...max(player.duration, 1)) { editing in
                        if editing { hideTask?.cancel() } else {
                            if let scrub { player.seek(to: scrub) }
                            scrub = nil
                            scheduleHide()
                        }
                    }
                    .tint(TA.accent).disabled(player.duration <= 0 || player.followsHost)
                    .accessibilityLabel(L("موضع التشغيل", "Playback position"))
                    Text(clock(player.duration)).font(.ta(.footnote, .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.75))
                }
                .padding(.horizontal, 18).frame(height: 56).glass(Capsule(), interactive: true)
                if let marks = recorder.recording(for: player.item)?.marks, !marks.isEmpty, !player.followsHost {
                    Menu {
                        ForEach(Array(marks.enumerated()), id: \.offset) { i, at in Button(L("علامة \(i + 1) · \(clock(at))", "Mark \(i + 1) · \(clock(at))"), systemImage: "flag") { player.seek(to: at) } }
                    } label: { Image(systemName: "flag.fill").font(.ta(.body, .semibold)).frame(width: 46, height: 46).glass(Circle(), interactive: true).contentShape(Circle()) }
                        .accessibilityLabel(L("العلامات", "Marks"))
                }
                if player.item?.kind == .episode, player.hasNext, !player.followsHost { round("forward.end.fill", L("الحلقة التالية", "Next episode")) { player.step(1) } }
            }
            if UIDevice.current.userInterfaceIdiom == .phone {
                round("rotate.right", L("تدوير الشاشة", "Rotate")) { Rotation.request(landscape ? .portrait : .landscapeRight) }
            }
        }
    }
    private var landscape: Bool { player.host.bounds.width > player.host.bounds.height }

    private var failure: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle").font(.ta(.largeTitle)).foregroundStyle(TA.star)
            Text(L("تعذّر تشغيل هذا البث", "This stream couldn't be played")).font(.ta(.headline))
            Text(L("قد يكون متوقفًا من المصدر، أو وصل حسابك لحد الأجهزة.", "It may be down, or your account has reached its device limit."))
                .font(.ta(.subheadline)).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
            Button { player.retry() } label: { PrimaryLabel(title: L("حاول مرة ثانية", "Try again"), icon: "arrow.clockwise") }.buttonStyle(.plain)
        }
        .padding(24).frame(maxWidth: 340).glass(RoundedRectangle(cornerRadius: 30, style: .continuous)).padding(20)
    }

    private func round(_ icon: String, _ label: String, _ size: CGFloat = 46, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(size > 50 ? .title2 : .body.weight(.semibold)).frame(width: size, height: size).glass(Circle(), interactive: true).contentShape(Circle()) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }
    private func bare(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.ta(.body, .semibold)).frame(width: 44, height: 46).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(label)
    }

    // MARK: Gestures

    @ViewBuilder private var hints: some View {
        if let next = player.upNext {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("الحلقة التالية", "Up next")).font(.ta(.caption, .semibold)).foregroundStyle(.white.opacity(0.7))
                Text(next.item.title).font(.ta(.headline)).lineLimit(1)
                Text(next.item.subtitle).font(.ta(.subheadline)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                HStack(spacing: 10) {
                    Button { player.playNext() } label: {
                        HStack(spacing: 7) { Image(systemName: "play.fill"); Text(L("شغّل", "Play")); Text(timerInterval: min(.now, next.at)...next.at, showsHours: false).monospacedDigit() }
                            .font(.ta(.subheadline, .bold)).foregroundStyle(.black).padding(.horizontal, 18).frame(height: 44).glass(Capsule(), tint: .white.opacity(0.92), interactive: true).contentShape(Capsule())
                    }
                    Button { player.cancelNext() } label: { Text(L("إلغاء", "Cancel")).font(.ta(.subheadline, .semibold)).padding(.horizontal, 18).frame(height: 44).glass(Capsule(), interactive: true).contentShape(Capsule()) }
                }
                .buttonStyle(.plain)
            }
            .environment(\.layoutDirection, AppLanguage.current == .arabic ? .rightToLeft : .leftToRight)
            .padding(18).glassCard(26, tint: .black.opacity(0.35))
            .frame(maxWidth: 320).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, max(insets.trailing, 16)).padding(.bottom, max(insets.bottom, 18) + 76).transition(.opacity)
        }
        if let level {
            HStack(spacing: 12) {
                Image(systemName: level.icon)
                ProgressStrip(value: level.value).frame(width: 120)
            }
            .padding(.horizontal, 20).frame(height: 46).glass(Capsule())
            .frame(maxHeight: .infinity, alignment: .top).padding(.top, max(insets.top, 16) + 60).allowsHitTesting(false)
        }
        if skipHint != 0 {
            Text(verbatim: "\(skipHint > 0 ? "+" : "−")\(Int(abs(skipHint)))").font(.ta(.title2, .bold)).monospacedDigit()
                .frame(width: 84, height: 84).glass(Circle())
                .frame(maxWidth: .infinity, alignment: skipHint > 0 ? .trailing : .leading).padding(.horizontal, 50).allowsHitTesting(false)
        }
        if speeding {
            Label { Text(verbatim: "2×") } icon: { Image(systemName: "forward.fill") }.font(.ta(.headline)).padding(.horizontal, 18).frame(height: 42).glass(Capsule())
                .frame(maxHeight: .infinity, alignment: .top).padding(.top, max(insets.top, 16) + 60).allowsHitTesting(false)
        }
    }

    private func gestures(_ size: CGSize) -> some View {
        Color.clear.contentShape(Rectangle())
            .gesture(
                SpatialTapGesture(count: 2).onEnded { tap in
                    guard player.item?.isLive == false, !player.followsHost else { player.fill.toggle(); return }
                    let forward = tap.location.x > size.width / 2
                    player.skip(forward ? 10 : -10)
                    skipHint = (skipHint > 0) == forward && skipHint != 0 ? skipHint + (forward ? 10 : -10) : (forward ? 10 : -10)
                    hintTask?.cancel()
                    hintTask = Task { try? await Task.sleep(for: .milliseconds(700)); if !Task.isCancelled { skipHint = 0 } }
                }
                .exclusively(before: TapGesture().onEnded { visible.toggle(); if visible { scheduleHide() } })
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 18).onChanged { value in
                    if mode == nil {
                        let edge = value.startLocation.y < 40 || value.startLocation.y > size.height - 40
                        let vertical = abs(value.translation.height) > abs(value.translation.width)
                        let x = value.startLocation.x / size.width
                        mode = edge || !vertical ? .ignore : x < 0.3 ? .brightness : x > 0.7 ? .volume : value.translation.height > 0 ? .dismiss : .ignore
                        startLevel = mode == .brightness ? UIScreen.main.brightness : Double(AVAudioSession.sharedInstance().outputVolume)
                    }
                    let changed = min(max(startLevel - value.translation.height / (size.height * 0.7), 0), 1)
                    switch mode {
                    case .brightness: UIScreen.main.brightness = changed; level = ("sun.max.fill", changed)
                    case .volume: SystemVolume.set(Float(changed)); level = (changed == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", changed)
                    case .dismiss: drag = max(0, value.translation.height)
                    default: break
                    }
                }
                .onEnded { value in
                    if mode == .dismiss {
                        if value.translation.height > 110 { player.presentation = .mini } else { withAnimation(.spring) { drag = 0 } }
                    }
                    mode = nil
                    withAnimation { level = nil }
                }
            )
            .simultaneousGesture(MagnifyGesture().onEnded { player.fill = $0.magnification > 1 })
            .onLongPressGesture(minimumDuration: 0.45, perform: {
                if player.item?.isLive == false, player.isPlaying, !player.followsHost { speeding = true; player.engine?.setRate(2) }
            }, onPressingChanged: { pressing in
                if !pressing, speeding { speeding = false; player.engine?.setRate(player.rate) }
            })
            .sensoryFeedback(.impact, trigger: speeding)
            .accessibilityLabel(L("إظهار أدوات التحكم", "Show controls")).accessibilityAddTraits(.isButton)
            .accessibilityAction { visible = true; scheduleHide() }
            .background { VolumeHost().frame(width: 1, height: 1).opacity(0.02) }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard !UIAccessibility.isVoiceOverRunning else { return }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "testControls") { return }
        #endif
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled, player.isPlaying, scrub == nil { visible = false }
        }
    }
}

private struct ChannelDrawer: View {
    @Environment(PlayerSession.self) private var player
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(player.queue) { item in
                        let active = item.id == player.item?.id
                        Button { player.play(item, queue: player.queue, app: app); dismiss() } label: {
                            HStack(spacing: 12) {
                                ChannelLogo(link: item.artwork, size: 46)
                                Text(item.title).fontWeight(active ? .bold : .regular).foregroundStyle(active ? TA.accent : TA.text).lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 18).padding(.vertical, 5).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle()).id(item.id)
                    }
                }
                .padding(.vertical, 22)
            }
            .onAppear { if let id = player.item?.id { proxy.scrollTo(id, anchor: .center) } }
        }
        .environment(\.layoutDirection, AppLanguage.current == .arabic ? .rightToLeft : .leftToRight)
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}

struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(TA.accent)
        v.prioritizesVideoDevices = true
        return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}

/// iOS only lets an app change the system volume through MPVolumeView's slider.
@MainActor
enum SystemVolume {
    static let view = MPVolumeView(frame: .init(x: 0, y: 0, width: 1, height: 1))
    static func set(_ value: Float) { view.subviews.lazy.compactMap { $0 as? UISlider }.first?.value = value }
}
private struct VolumeHost: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let box = UIView()
        box.clipsToBounds = true
        box.addSubview(SystemVolume.view)
        return box
    }
    func updateUIView(_ v: UIView, context: Context) {}
}
