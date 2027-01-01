import UIKit
import VLCKitSPM

#if canImport(VLCKit)
import VLCKit
#endif

/// VLCKit 4: plays what AVPlayer cannot, such as MKV, AVI and raw transport streams.
@MainActor
final class VLCEngine: NSObject, PlayerEngine {
    /// The view VLC draws into. VLC asks it for the Picture in Picture hooks from its own threads.
    final class Surface: UIView, VLCPictureInPictureDrawable {
        nonisolated let controls = PiPControls()
        var onWindow: ((any VLCPictureInPictureWindowControlling) -> Void)?

        nonisolated func mediaController() -> (any VLCPictureInPictureMediaControlling)! {
            controls
        }
        nonisolated func pictureInPictureReady() -> (((any VLCPictureInPictureWindowControlling)?) -> Void)! {
            { [weak self] window in
                guard let window else { return }
                DispatchQueue.main.async { self?.onWindow?(window) }
            }
        }
    }

    final class PiPControls: NSObject, VLCPictureInPictureMediaControlling, @unchecked Sendable {
        weak var player: VLCMediaPlayer?
        func play() { player?.play() }
        func pause() { player?.pause() }
        func seek(by offset: Int64, completion: (() -> Void)!) {
            guard let player else { completion?(); return }
            player.jump(withOffset: Int32(clamping: offset), completion: completion ?? {})
        }
        func mediaLength() -> Int64 { player?.media?.length.value?.int64Value ?? 0 }
        func mediaTime() -> Int64 { player?.time.value?.int64Value ?? 0 }
        func isMediaSeekable() -> Bool { player?.isSeekable ?? false }
        func isMediaPlaying() -> Bool { player?.isPlaying ?? false }
    }

    private let surface = Surface()
    private let player = VLCMediaPlayer()
    private var window: (any VLCPictureInPictureWindowControlling)?
    private var started = false
    private var live = false
    private var position = 0.0
    private var duration = 0.0
    /// Where to start, until VLC is ready to jump there. Its own start option leaves the clock counting from zero.
    private var startAt = 0.0
    private var askedAt: Date?

    var view: UIView { surface }
    var onEvent: ((EngineEvent) -> Void)?
    var videoSize: CGSize { player.videoSize }
    var canPictureInPicture: Bool { window != nil }

    override init() {
        super.init()
        surface.controls.player = player
        surface.onWindow = { [weak self] window in
            self?.window = window
            window.stateChangeEventHandler = { [weak self] active in
                DispatchQueue.main.async {
                    self?.onEvent?(.pictureInPicture(active))
                    if !active { self?.onEvent?(.restore) }
                }
            }
        }
        player.drawable = surface
        player.delegate = self
        // The default is once a second, too coarse to follow a room or to pause on a new picture.
        player.timeChangeUpdateInterval = 0.25
    }

    func load(_ url: URL, startAt: Double, live: Bool) {
        self.live = live
        guard let media = VLCMedia(url: url) else { onEvent?(.failed("")); return }
        media.addOption(":network-caching=\(live ? 1500 : 2500)")
        media.addOption(":http-user-agent=\(XtreamClient.userAgent)")
        media.addOption(":http-reconnect")
        self.startAt = live ? 0 : startAt
        askedAt = nil
        player.media = media
        player.play()
    }

    func facts() async -> VideoFacts {
        var out = VideoFacts()
        (out.width, out.height) = (Int(player.videoSize.width), Int(player.videoSize.height))
        return out
    }

    func play() { player.play(); window?.invalidatePlaybackState() }
    func pause() { player.pause(); window?.invalidatePlaybackState() }
    func seek(to seconds: Double) {
        player.time = VLCTime(int: Int32(clamping: Int(seconds * 1000)))
        window?.invalidatePlaybackState()
    }
    func setRate(_ rate: Float) { player.rate = rate }

    private func options(_ tracks: [VLCMediaPlayer.Track]) -> [TrackOption] {
        tracks.map { TrackOption(id: $0.trackId, name: $0.trackName, selected: $0.isSelected) }
    }
    var audioTracks: [TrackOption] { options(player.audioTracks) }
    var textTracks: [TrackOption] { options(player.textTracks) }
    func selectAudio(_ id: String) { player.audioTracks.first { $0.trackId == id }?.isSelectedExclusively = true }
    func selectText(_ id: String?) {
        if let id { player.textTracks.first { $0.trackId == id }?.isSelectedExclusively = true } else { player.deselectAllTextTracks() }
    }
    func startPictureInPicture() { window?.startPictureInPicture() }
    func stopPictureInPicture() { window?.stopPictureInPicture() }

    func stop() {
        onEvent = nil
        player.delegate = nil
        window?.stopPictureInPicture()
        window = nil
        player.stop()
        player.drawable = nil
    }

    fileprivate func changed(to state: VLCMediaPlayerState) {
        switch state {
        case .playing:
            started = true
            onEvent?(.playing)
        case .paused: onEvent?(.paused)
        case .opening, .buffering:
            // VLC reports buffering while it keeps playing, so only show it before playback starts.
            if !player.isPlaying { onEvent?(.buffering) }
        case .error: onEvent?(.failed(""))
        case .stopped:
            let finished = started && !live && (duration <= 0 || duration - position < 30)
            onEvent?(finished ? .ended : .failed(""))
        default: break
        }
        window?.invalidatePlaybackState()
    }
    fileprivate func tick() {
        position = (player.time.value?.doubleValue ?? 0) / 1000
        duration = (player.media?.length.value?.doubleValue ?? 0) / 1000
        // The clock moving is the most reliable proof that the stream is running.
        if !started, position > 0 { started = true; onEvent?(.playing) }
        if startAt > 1 {
            // Times from before the jump would overwrite the saved place, so they are held back.
            if askedAt == nil, player.isSeekable || position > 5 { askedAt = .now; seek(to: startAt) }
            let arrived = askedAt != nil && position > startAt - 15 && (position > 1 || startAt < 5)
            let late = askedAt.map { Date().timeIntervalSince($0) > 15 } ?? (position > 8)
            if !arrived && !late { return }
            startAt = 0
        }
        onEvent?(.time(position, duration: live ? 0 : duration))
    }
}

extension VLCEngine: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.changed(to: newState) } }
    }
    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.tick() } }
    }
}
