import AVFoundation
import Combine
import SwiftUI

/// One of the channels playing side by side. Only the one on stage has sound.
@MainActor @Observable
final class MultiTile: Identifiable {
    enum Phase { case loading, playing, failed }
    let channel: Channel
    private(set) var phase = Phase.loading
    @ObservationIgnored let player = AVPlayer()
    @ObservationIgnored private var bag = Set<AnyCancellable>()
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private let url: URL?
    nonisolated let id: Int

    init(_ channel: Channel, client: XtreamClient, formats: [String]) {
        self.channel = channel
        id = channel.id
        url = client.sources(for: channel.playItem, formats: formats).first { $0.engine == .apple }?.url
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] status in
            if status == .playing, self?.player.currentItem?.status == .readyToPlay { self?.phase = .playing; self?.watchdog?.cancel() }
        }.store(in: &bag)
        start()
    }
    func start() {
        phase = .loading
        guard let url else { phase = .failed; return }
        let item = AVPlayerItem(asset: AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: XtreamClient.userAgent]))
        item.preferredForwardBufferDuration = 4
        // Four full-resolution pictures would be wasted on small tiles.
        item.preferredMaximumResolution = CGSize(width: 1280, height: 720)
        item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self, weak item] status in
            if status == .failed, item === self?.player.currentItem { self?.fail() }
        }.store(in: &bag)
        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.fail() }.store(in: &bag)
        player.replaceCurrentItem(with: item)
        player.play()
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled, self?.phase == .loading { self?.fail() }
        }
    }
    private func fail() { watchdog?.cancel(); phase = .failed; player.replaceCurrentItem(with: nil) }
    func stop() {
        watchdog?.cancel()
        bag.removeAll()
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

private struct TileSurface: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> AppleEngine.LayerView {
        let view = AppleEngine.LayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }
    func updateUIView(_ view: AppleEngine.LayerView, context: Context) {}
}

struct MultiView: View {
    /// Used by the automated run to fill the screen straight away.
    var demo = false
    static let most = 4
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @Environment(\.scenePhase) private var phase
    @State private var tiles: [MultiTile] = []
    /// Tile identifiers from the stage down. Positions follow this, so a swap moves the pictures instead of restarting them.
    @State private var order: [Int] = []
    @State private var picking = false
    @State private var swaps = 0

    var body: some View {
        GeometryReader { geo in
            let slots = Self.slots(count: min(tiles.count + 1, Self.most), in: geo.size)
            ZStack(alignment: .topLeading) {
                ForEach(tiles) { tile in
                    if let place = order.firstIndex(of: tile.id), slots.indices.contains(place) { face(tile, stage: place == 0).frame(width: slots[place].width, height: slots[place].height).position(x: slots[place].midX, y: slots[place].midY).zIndex(place == 0 ? 1 : 0) }
                }
                if tiles.count < Self.most, let slot = slots.last {
                    Button { picking = true } label: {
                        VStack(spacing: 8) { Image(systemName: "plus").font(.title.weight(.semibold)); Text(tiles.isEmpty ? L("اختر أول قناة", "Pick a channel") : L("أضف قناة", "Add a channel")).font(.ta(.subheadline, .semibold)) }
                            .foregroundStyle(TA.text).frame(width: slot.width, height: slot.height).glassCard(24, interactive: true).contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    .buttonStyle(PressStyle()).position(x: slot.midX, y: slot.midY)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(12)
        .screenBackground()
        .navigationTitle(L("4 قنوات معًا", "Four channels")).toolbarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            if let limit = app.info?.maxConnections, limit > 0, limit < Self.most {
                Text(limit == 1 ? L("اشتراكك يسمح باتصال واحد، فغالبًا تشتغل قناة وحدة فقط.", "Your subscription allows one connection, so probably only one channel will play.")
                     : L("اشتراكك يسمح بـ \(limit) قنوات بنفس الوقت.", "Your subscription allows \(limit) channels at once.")).font(.ta(.footnote)).multilineTextAlignment(.center).padding(.horizontal, 16).padding(.vertical, 10).glassCard(20).padding(.bottom, 8)
            }
        }
        .sensoryFeedback(.impact, trigger: swaps)
        .sheet(isPresented: $picking) { ChannelPicker(taken: Set(order)) { add($0) } }
        .onAppear { player.close(); try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback); try? AVAudioSession.sharedInstance().setActive(true) }
        .onDisappear { for tile in tiles { tile.stop() }; tiles = []; order = [] }
        .onChange(of: phase) { if phase == .active { for tile in tiles where tile.phase == .playing { tile.player.play() } } }
        #if DEBUG
        .task {
            guard demo else { return }
            for channel in app.live.snapshot.items.prefix(3) { add(channel) }
            try? await Task.sleep(for: .seconds(7))
            if let last = order.last { promote(last) }
            try? await Task.sleep(for: .seconds(2))
            NSLog("TEST multi tiles=%d playing=%d audible=%d", tiles.count, tiles.filter { $0.phase == .playing }.count, tiles.filter { !$0.player.isMuted }.count)
        }
        #endif
    }

    private func face(_ tile: MultiTile, stage: Bool) -> some View {
        ZStack {
            Color.black
            TileSurface(player: tile.player)
            switch tile.phase {
            case .loading: ProgressView()
            case .failed:
                Button { tile.start() } label: { VStack(spacing: 6) { Image(systemName: "arrow.clockwise"); Text(L("ما اشتغلت، جرّب ثانية", "Didn't start, try again")).font(.ta(.caption)) }.foregroundStyle(TA.text).padding(12) }.buttonStyle(.plain)
            case .playing: EmptyView()
            }
        }
        .overlay(alignment: .topLeading) {
            Label(tile.channel.name, systemImage: stage ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.ta(.caption2, .semibold)).lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 6).glass(Capsule()).padding(8).foregroundStyle(TA.text).allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(stage ? TA.accent : TA.line, lineWidth: stage ? 2 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture { if tile.phase != .failed { stage ? open(tile) : promote(tile.id) } }
        .contextMenu {
            Button(L("ملء الشاشة", "Full screen"), systemImage: "arrow.up.left.and.arrow.down.right") { open(tile) }
            Button(L("إزالة", "Remove"), systemImage: "trash", role: .destructive) { remove(tile) }
        }
        .accessibilityElement(children: tile.phase == .failed ? .contain : .combine).accessibilityAddTraits(.isButton)
        .accessibilityHint(stage ? L("يفتحها بملء الشاشة", "Opens it full screen") : L("يكبّرها ويشغّل صوتها", "Enlarges it with sound"))
        .accessibilityAction(named: L("إزالة", "Remove")) { remove(tile) }
    }

    /// The stage is as large as 16:9 allows. The others share the space under it, or beside it in landscape.
    static func slots(count: Int, in size: CGSize) -> [CGRect] {
        let gap: CGFloat = 10
        guard count > 0, size.width > 0, size.height > 0 else { return [] }
        guard count > 1 else { let h = min(size.width * 9 / 16, size.height); return [CGRect(x: 0, y: 0, width: size.width, height: h)] }
        if size.width > size.height {
            let side = min(size.width * 0.3, ((size.height - gap * 2) / 3) * 16 / 9), h = side * 9 / 16, big = size.width - side - gap
            return [CGRect(x: 0, y: 0, width: big, height: min(size.height, big * 9 / 16))] + (0..<count - 1).map { CGRect(x: big + gap, y: CGFloat($0) * (h + gap), width: side, height: h) }
        }
        let top = size.width * 9 / 16, w = (size.width - gap) / 2, h = w * 9 / 16
        return [CGRect(x: 0, y: 0, width: size.width, height: top)] + (0..<count - 1).map { i in
            // An odd last tile gets the whole row.
            let wide = i == count - 2 && i % 2 == 0
            return CGRect(x: CGFloat(i % 2) * (w + gap), y: top + gap + CGFloat(i / 2) * (h + gap), width: wide ? size.width : w, height: wide ? min(top, max(h, size.height - top - gap - CGFloat(i / 2) * (h + gap))) : h)
        }
    }

    private func add(_ channel: Channel) {
        guard tiles.count < Self.most, !order.contains(channel.id), let client = app.client else { return }
        withAnimation(.spring(duration: 0.45)) { tiles.append(MultiTile(channel, client: client, formats: app.info?.formats ?? [])); order.append(channel.id) }
        sound()
    }
    private func promote(_ id: Int) {
        guard let i = order.firstIndex(of: id), i > 0 else { return }
        swaps += 1
        withAnimation(.spring(duration: 0.5, bounce: 0.18)) { order.swapAt(0, i) }
        sound()
    }
    private func remove(_ tile: MultiTile) {
        tile.stop()
        withAnimation(.spring(duration: 0.4)) { tiles.removeAll { $0.id == tile.id }; order.removeAll { $0 == tile.id } }
        sound()
    }
    private func sound() { for tile in tiles { tile.player.isMuted = tile.id != order.first } }
    /// The others stop first, so the full-screen player isn't refused for using too many connections.
    private func open(_ tile: MultiTile) {
        let queue = order.compactMap { id in tiles.first { $0.id == id }?.channel.playItem }
        for t in tiles { t.stop() }
        withAnimation { tiles = []; order = [] }
        player.play(tile.channel.playItem, queue: queue, app: app)
    }
}

private struct ChannelPicker: View {
    let taken: Set<Int>
    let pick: (Channel) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var found: [Channel] = []
    var body: some View {
        NavigationStack {
            List {
                ForEach(found.filter { !taken.contains($0.id) }) { channel in
                    Button { pick(channel); dismiss() } label: {
                        HStack(spacing: 12) { ChannelLogo(name: channel.name, link: channel.logo, size: 44); Text(channel.name).lineLimit(1); Spacer(); Image(systemName: "plus.circle.fill").foregroundStyle(TA.accent) }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .listRowBackground(TA.row)
            }
            .glassForm()
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: L("ابحث عن قناة", "Find a channel"))
            .navigationTitle(L("أضف قناة", "Add a channel")).toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } } }
        }
        .foregroundStyle(TA.text).glassSheet()
        .task(id: text) {
            if !text.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
            if Task.isCancelled { return }
            let live = app.live.snapshot, query = text.trimmingCharacters(in: .whitespaces)
            if query.isEmpty {
                var seen = Set<Int>()
                let own = app.user.channels.compactMap { live.byID[$0] } + app.recentChannels
                let sections = await Task.detached(priority: .userInitiated) { Network.sections(live) }.value
                let known = Network.allCases.flatMap { (sections[$0] ?? []).prefix(20) }
                found = (own + known + live.items.prefix(60)).filter { seen.insert($0.id).inserted }
            } else {
                let hits = await Task.detached(priority: .userInitiated) { live.search(query, limit: 80) }.value
                if !Task.isCancelled { found = hits }
            }
        }
    }
}
