import AVKit
import Combine

/// AVPlayer: best battery life, AirPlay and automatic Picture in Picture. Handles HLS and MP4.
@MainActor
final class AppleEngine: NSObject, PlayerEngine, AVPictureInPictureControllerDelegate {
    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    private let surface = LayerView()
    private let player = AVPlayer()
    private var pip: AVPictureInPictureController?
    private var bag = Set<AnyCancellable>()
    private var timeToken: Any?
    private var rate: Float = 1
    private var live = false
    private var audible: AVMediaSelectionGroup?
    private var legible: AVMediaSelectionGroup?

    var view: UIView { surface }
    var onEvent: ((EngineEvent) -> Void)?
    var videoSize: CGSize { player.currentItem?.presentationSize ?? .zero }
    var canPictureInPicture: Bool { pip?.isPictureInPicturePossible ?? false }

    override init() {
        super.init()
        surface.playerLayer.player = player
        surface.playerLayer.videoGravity = .resizeAspect
        player.allowsExternalPlayback = true
        if AVPictureInPictureController.isPictureInPictureSupported() {
            pip = AVPictureInPictureController(playerLayer: surface.playerLayer)
            pip?.delegate = self
            pip?.canStartPictureInPictureAutomaticallyFromInline = UserDefaults.standard.object(forKey: "autoPiP") as? Bool ?? true
        }
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] status in
            guard let self, self.player.currentItem?.status == .readyToPlay else { return }
            switch status {
            case .playing: self.onEvent?(.playing)
            case .paused: self.onEvent?(.paused)
            default: self.onEvent?(.buffering)
            }
        }.store(in: &bag)
        timeToken = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                let length = self.player.currentItem?.duration.seconds ?? 0
                self.onEvent?(.time(time.seconds.isFinite ? time.seconds : 0, duration: length.isFinite ? length : 0))
            }
        }
    }

    func load(_ url: URL, startAt: Double, live: Bool) {
        self.live = live
        let asset = AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: XtreamClient.userAgent])
        let item = AVPlayerItem(asset: asset)
        if live { item.preferredForwardBufferDuration = 4 }
        item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self, weak item] status in
            guard let self, let item, item === self.player.currentItem else { return }
            if status == .failed { self.onEvent?(.failed(item.error?.localizedDescription ?? "")) }
            if status == .readyToPlay {
                if self.player.timeControlStatus == .playing { self.onEvent?(.playing) }
                self.loadTracks(asset)
                if !live { self.checkPicture(asset) }
            }
        }.store(in: &bag)
        let center = NotificationCenter.default
        center.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.onEvent?(.ended) }.store(in: &bag)
        center.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.onEvent?(.failed("")) }.store(in: &bag)
        player.replaceCurrentItem(with: item)
        if startAt > 1 { player.seek(to: CMTime(seconds: startAt, preferredTimescale: 600)) }
        play()
    }

    func facts() async -> VideoFacts {
        var out = VideoFacts()
        guard let item = player.currentItem else { return out }
        (out.width, out.height) = (Int(item.presentationSize.width), Int(item.presentationSize.height))
        for track in item.tracks.compactMap(\.assetTrack) where track.mediaType == .video {
            for format in (try? await track.load(.formatDescriptions)) ?? [] {
                let type = CMFormatDescriptionGetMediaSubType(format), atoms = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any] ?? [:]
                let transfer = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String
                // 'dvh1' and 'dvhe'
                if type == 0x6476_6831 || type == 0x6476_6865 || atoms["dvcC"] != nil || atoms["dvvC"] != nil { out.range = .dolby }
                else if transfer == kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String { out.range = .hdr10 }
                else if transfer == kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String { out.range = .hlg }
            }
        }
        return out
    }
    /// Apple's player runs some 4K files as sound on a black screen, without reporting a failure. The other engine can show them.
    private func checkPicture(_ asset: AVURLAsset) {
        Task { [weak self] in
            guard let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty else { return }
            for track in tracks { if (try? await track.load(.isDecodable)) != false { return } }
            guard let self, self.player.currentItem?.asset === asset else { return }
            self.onEvent?(.failed("picture"))
        }
    }

    private func loadTracks(_ asset: AVURLAsset) {
        Task { [weak self] in
            let audio = try? await asset.loadMediaSelectionGroup(for: .audible)
            let text = try? await asset.loadMediaSelectionGroup(for: .legible)
            self?.audible = audio
            self?.legible = text
        }
    }
    private func options(_ group: AVMediaSelectionGroup?) -> [TrackOption] {
        guard let group, let item = player.currentItem else { return [] }
        let selected = item.currentMediaSelection.selectedMediaOption(in: group)
        return group.options.enumerated().map { TrackOption(id: String($0.offset), name: $0.element.displayName, selected: $0.element == selected) }
    }
    var audioTracks: [TrackOption] { options(audible) }
    var textTracks: [TrackOption] { options(legible) }
    func selectAudio(_ id: String) {
        guard let audible, let i = Int(id), audible.options.indices.contains(i) else { return }
        player.currentItem?.select(audible.options[i], in: audible)
    }
    func selectText(_ id: String?) {
        guard let legible else { return }
        let option = id.flatMap(Int.init).flatMap { legible.options.indices.contains($0) ? legible.options[$0] : nil }
        player.currentItem?.select(option, in: legible)
    }

    func play() { player.playImmediately(atRate: live ? 1 : rate) }
    func pause() { player.pause() }
    func seek(to seconds: Double) {
        let slack = CMTime(seconds: 0.5, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: slack, toleranceAfter: slack)
    }
    func setRate(_ value: Float) {
        rate = value
        if player.timeControlStatus != .paused { player.rate = value }
    }
    func startPictureInPicture() { pip?.startPictureInPicture() }
    func stopPictureInPicture() { pip?.stopPictureInPicture() }

    func stop() {
        onEvent = nil
        bag.removeAll()
        if let timeToken { player.removeTimeObserver(timeToken) }
        timeToken = nil
        pip?.stopPictureInPicture()
        pip?.delegate = nil
        pip = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        surface.playerLayer.player = nil
    }

    // MARK: Picture in Picture

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        Task { @MainActor in self.onEvent?(.pictureInPicture(true)) }
    }
    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        Task { @MainActor in self.onEvent?(.pictureInPicture(false)) }
    }
    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController,
                                                restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.onEvent?(.restore) }
            done(true)
        }
    }
}
