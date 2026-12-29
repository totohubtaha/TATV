import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// Owns the one active stream. It stays alive while the interface is full screen, minimised or in Picture in Picture.
@MainActor @Observable
final class PlayerSession {
    enum Presentation { case hidden, full, mini }
    enum Phase: Equatable { case loading, playing, paused, ended, failed }

    private(set) var item: PlayItem?
    private(set) var queue: [PlayItem] = []
    private(set) var phase: Phase = .loading
    private(set) var position = 0.0
    private(set) var duration = 0.0
    private(set) var inPictureInPicture = false
    private(set) var engineKind: EngineKind = .apple
    private(set) var rate: Float = 1
    private(set) var sleepAt: Date?
    /// In a watch room only the host decides; this device repeats what the host does.
    var followsHost = false
    private(set) var interrupted = false
    /// True once the clock has moved a few times. Pausing earlier can leave the screen black.
    @ObservationIgnored private(set) var hasPicture = false
    @ObservationIgnored private var ticks = 0
    var presentation: Presentation = .hidden
    var fill = false { didSet { host.fill = fill } }

    @ObservationIgnored let host = VideoHostView()
    @ObservationIgnored private(set) var engine: (any PlayerEngine)?
    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var sources: [PlaySource] = []
    @ObservationIgnored private var sourceIndex = 0
    @ObservationIgnored private var cycles = 0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var hasPlayed = false
    @ObservationIgnored private var resumeAt = 0.0
    @ObservationIgnored private var lastSaved = Date.distantPast
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var wantsPlayback = true

    init() {
        wireRemote()
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.leavingApp() }
        }
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let began = raw == AVAudioSession.InterruptionType.began.rawValue
            MainActor.assumeIsolated {
                self?.interrupted = began
                if began { self?.pause() }
            }
        }
    }

    var index: Int? { item.flatMap { current in queue.firstIndex { $0.id == current.id } } }
    var hasNext: Bool { queue.count > 1 && (item?.isLive == true || (index ?? queue.count) + 1 < queue.count) }
    var hasPrevious: Bool { queue.count > 1 && (item?.isLive == true || (index ?? 0) > 0) }
    var isPlaying: Bool { phase == .playing }

    // MARK: Control

    func play(_ item: PlayItem, queue: [PlayItem] = [], app: AppModel, fromStart: Bool = false, keepSize: Bool = false, startAt: Double? = nil) {
        guard let client = app.client else { return }
        saveProgress(force: true)
        self.app = app
        self.item = item
        self.queue = queue.isEmpty ? [item] : queue
        let saved = app.history(for: item.id)
        resumeAt = fromStart || item.isLive || saved?.isFinished == true ? 0 : max((saved?.position ?? 0) - 3, 0)
        if let startAt { resumeAt = startAt }
        position = resumeAt
        duration = saved?.duration ?? 0
        rate = 1
        cycles = 0
        sources = client.sources(for: item, formats: app.info?.formats ?? [], preferVLC: UserDefaults.standard.bool(forKey: "preferVLC"))
        if let file = DownloadStore.shared.localFile(for: item, account: client.account.id) {
            let native = ["mp4", "m4v", "mov"].contains(file.pathExtension.lowercased())
            sources = (native ? [PlaySource(url: file, engine: .apple)] : []) + [PlaySource(url: file, engine: .vlc)]
        }
        if item.isLive { app.record(item, position: 0, duration: 0) }
        if !(keepSize && presentation == .mini) { presentation = .full }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        start(0)
        loadArtwork()
    }

    func step(_ offset: Int) {
        guard !followsHost, let app, let index, queue.count > 1 else { return }
        var next = index + offset
        if item?.isLive == true { next = (next + queue.count) % queue.count }
        guard queue.indices.contains(next) else { return }
        play(queue[next], queue: queue, app: app, keepSize: true)
    }

    func retry() { cycles = 0; resumeAt = item?.isLive == true ? 0 : position; start(0) }

    /// The viewer's own play button. A follower may only retry a stream that failed.
    func toggle() {
        if followsHost, phase != .failed { return }
        isPlaying ? pause() : resume()
    }
    func pause() { wantsPlayback = false; engine?.pause() }
    func resume() {
        wantsPlayback = true
        switch phase {
        case .failed: retry()
        case .ended: resumeAt = 0; start(sourceIndex)
        // A paused live stream has gone stale, so join it again.
        case .paused where item?.isLive == true && engineKind == .vlc: start(sourceIndex)
        default: engine?.play()
        }
    }
    func seek(to seconds: Double) {
        let target = min(max(seconds, 0), max(duration - 1, 0))
        position = target
        engine?.seek(to: target)
        updateNowPlaying()
    }
    func skip(_ seconds: Double) { if !followsHost, item?.isLive == false, duration > 0 { seek(to: position + seconds) } }
    func setRate(_ value: Float) { rate = value; engine?.setRate(value); updateNowPlaying() }
    func togglePictureInPicture() {
        inPictureInPicture ? engine?.stopPictureInPicture() : engine?.startPictureInPicture()
    }

    func close() {
        saveProgress(force: true)
        generation += 1
        watchdog?.cancel()
        artworkTask?.cancel()
        setSleep(minutes: nil)
        engine?.stop()
        engine = nil
        host.show(nil)
        item = nil
        queue = []
        inPictureInPicture = false
        fill = false
        presentation = .hidden
        UIApplication.shared.isIdleTimerDisabled = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func setSleep(minutes: Int?) {
        sleepTask?.cancel()
        sleepAt = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
        guard let minutes else { return }
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(minutes * 60))
            if !Task.isCancelled { self?.close() }
        }
    }

    private func leavingApp() {
        saveProgress(force: true)
        // AVPlayer starts Picture in Picture on its own; VLC has to be asked.
        let auto = UserDefaults.standard.object(forKey: "autoPiP") as? Bool ?? true
        if auto, engineKind == .vlc, isPlaying, presentation == .full, !inPictureInPicture { engine?.startPictureInPicture() }
    }

    // MARK: Loading and recovery

    private func start(_ index: Int) {
        guard sources.indices.contains(index), let item else { phase = .failed; return }
        generation += 1
        let token = generation
        let previous = engineKind
        let hadEngine = engine != nil
        engine?.stop()
        if inPictureInPicture { inPictureInPicture = false; presentation = .full }
        sourceIndex = index
        hasPlayed = false
        hasPicture = false
        ticks = 0
        wantsPlayback = true
        phase = .loading
        let source = sources[index]
        engineKind = source.engine
        let next: any PlayerEngine = source.engine == .apple ? AppleEngine() : VLCEngine()
        engine = next
        host.show(next)
        next.onEvent = { [weak self] event in
            guard let self, self.generation == token else { return }
            self.handle(event)
        }
        let at = resumeAt
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            // Many accounts allow a single connection, so let the old one close first.
            if hadEngine { try? await Task.sleep(for: .milliseconds(previous == .vlc ? 350 : 120)) }
            guard !Task.isCancelled, self?.generation == token else { return }
            next.load(source.url, startAt: at, live: item.isLive)
            try? await Task.sleep(for: .seconds(source.engine == .apple ? 12 : 20))
            guard !Task.isCancelled, let self, self.generation == token, !self.hasPlayed else { return }
            self.recover()
        }
    }

    private func recover() {
        guard let item else { return }
        if !item.isLive, hasPlayed { resumeAt = position }
        // A live stream that was running just dropped: rejoin with the same source first.
        if hasPlayed, cycles < 3 {
            cycles += 1
            delayedStart(sourceIndex, after: .seconds(1))
        } else if sourceIndex + 1 < sources.count {
            start(sourceIndex + 1)
        } else if item.isLive, cycles < 2 {
            cycles += 1
            delayedStart(0, after: .seconds(2))
        } else {
            generation += 1
            watchdog?.cancel()
            engine?.stop()
            engine = nil
            host.show(nil)
            phase = .failed
            // Without this, a failure while minimised would leave a silent empty window.
            if inPictureInPicture { inPictureInPicture = false; presentation = .full }
        }
    }
    private func delayedStart(_ index: Int, after delay: Duration) {
        phase = .loading
        generation += 1
        let token = generation
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.start(index)
        }
    }

    private func handle(_ event: EngineEvent) {
        switch event {
        case .playing:
            if !hasPlayed { hasPlayed = true; if rate != 1 { engine?.setRate(rate) } }
            phase = .playing
            host.refresh()
            updateNowPlaying()
        case .paused:
            phase = .paused
            saveProgress(force: true)
            updateNowPlaying()
        case .buffering: if phase != .loading { phase = .loading }
        case .time(let time, let length):
            if hasPlayed, time > 0, time != position { ticks += 1; hasPicture = ticks >= 3 }
            // The first ticks after a resume can still report zero.
            if hasPlayed || time > 0 { position = time }
            if length > 0 { duration = length }
            if hasPlayed, phase == .loading, wantsPlayback, engineKind == .vlc { phase = .playing }
            if hasPlayed, time > 60 { cycles = 0 }
            saveProgress(force: false)
        case .ended:
            if item?.isLive == true { recover(); return }
            position = duration
            saveProgress(force: true)
            if hasNext, !followsHost, item?.kind == .episode, UserDefaults.standard.object(forKey: "autoNext") as? Bool ?? true { step(1) } else { phase = .ended }
        case .failed: recover()
        case .pictureInPicture(let active):
            inPictureInPicture = active
            if active { presentation = .hidden } else if presentation == .hidden, item != nil { presentation = .mini }
        case .restore: presentation = .full
        }
    }

    private func saveProgress(force: Bool) {
        guard let item, let app, !item.isLive, duration > 0, position > 5, force || Date().timeIntervalSince(lastSaved) > 10 else { return }
        lastSaved = .now
        app.record(item, position: position, duration: duration)
    }

    // MARK: Lock screen

    private func wireRemote() {
        let remote = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (PlayerSession, MPRemoteCommandEvent) -> Void) {
            command.addTarget { [weak self] event in
                DispatchQueue.main.async { MainActor.assumeIsolated { if let self, self.item != nil { action(self, event) } } }
                return .success
            }
        }
        on(remote.playCommand) { s, _ in if !s.followsHost { s.resume() } }
        on(remote.pauseCommand) { s, _ in if !s.followsHost { s.pause() } }
        on(remote.togglePlayPauseCommand) { s, _ in s.toggle() }
        on(remote.nextTrackCommand) { s, _ in s.step(1) }
        on(remote.previousTrackCommand) { s, _ in s.step(-1) }
        remote.skipForwardCommand.preferredIntervals = [10]
        remote.skipBackwardCommand.preferredIntervals = [10]
        on(remote.skipForwardCommand) { s, _ in s.skip(10) }
        on(remote.skipBackwardCommand) { s, _ in s.skip(-10) }
        on(remote.changePlaybackPositionCommand) { s, e in
            if !s.followsHost, let e = e as? MPChangePlaybackPositionCommandEvent { s.seek(to: e.positionTime) }
        }
    }
    private func updateNowPlaying() {
        guard let item else { return }
        let remote = MPRemoteCommandCenter.shared()
        remote.nextTrackCommand.isEnabled = item.isLive && hasNext
        remote.previousTrackCommand.isEnabled = item.isLive && hasPrevious
        remote.skipForwardCommand.isEnabled = !item.isLive
        remote.skipBackwardCommand.isEnabled = !item.isLive
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyTitle] = item.title
        info[MPMediaItemPropertyArtist] = item.subtitle.isEmpty ? "TA TV" : item.subtitle
        info[MPNowPlayingInfoPropertyIsLiveStream] = item.isLive
        info[MPMediaItemPropertyPlaybackDuration] = item.isLive ? nil : duration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(rate) : 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
    private func loadArtwork() {
        artworkTask?.cancel()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        guard let link = item?.artwork, let url = URL(string: link) else { return }
        artworkTask = Task { [weak self] in
            guard let image = await ImageLoader.shared.image(url, maxPixel: 600), !Task.isCancelled else { return }
            let art = MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyArtwork: art]
            self?.updateNowPlaying()
        }
    }
}

/// Holds whichever engine view is active, and crops it when the viewer asks to fill the screen.
final class VideoHostView: UIView {
    private weak var engine: (any PlayerEngine)?
    private var content: UIView?
    var fill = false { didSet { UIView.animate(withDuration: 0.25) { self.applyScale() } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ engine: (any PlayerEngine)?) {
        content?.removeFromSuperview()
        self.engine = engine
        content = engine?.view
        if let content { addSubview(content); setNeedsLayout() }
    }
    func refresh() { applyScale() }

    override func layoutSubviews() {
        super.layoutSubviews()
        content?.transform = .identity
        content?.frame = bounds
        applyScale()
    }
    private func applyScale() {
        guard let content else { return }
        let size = engine?.videoSize ?? .zero
        guard fill, size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { content.transform = .identity; return }
        let video = size.width / size.height, screen = bounds.width / bounds.height
        let scale = max(video / screen, screen / video)
        content.transform = CGAffineTransform(scaleX: scale, y: scale)
    }
}
