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
    /// Resolution and HDR of what is on screen.
    private(set) var video = VideoFacts()
    /// What the panel said about titles that were looked at, for the engine that can't tell HDR itself.
    @ObservationIgnored private var expected: [String: VideoFacts] = [:]
    @ObservationIgnored private var factsTask: Task<Void, Never>?
    /// In a watch room only the host decides; this device repeats what the host does.
    var followsHost = false
    private(set) var interrupted = false
    /// The live channel to go back to after watching a moment again from its recording.
    private(set) var liveReturn: PlayItem?
    /// The next episode, while it counts down.
    private(set) var upNext: (item: PlayItem, at: Date)?
    /// True for downloads and recordings, which need no connection.
    private(set) var playsFromPhone = false
    @ObservationIgnored private var relayed = false
    @ObservationIgnored private var liveQueue: [PlayItem] = []
    @ObservationIgnored private var nextTask: Task<Void, Never>?
    @ObservationIgnored private var stall: Task<Void, Never>?
    /// True once the clock has moved a few times. Pausing earlier can leave the screen black.
    @ObservationIgnored private(set) var hasPicture = false
    @ObservationIgnored private var ticks = 0
    /// Playing for a moment only to get a picture after a jump while paused.
    @ObservationIgnored private(set) var settling = false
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
        guard app.client != nil else { return }
        if Recorder.shared.blocks(item) {
            // The channel list may still be closing, and only one thing can be shown at a time.
            Task { try? await Task.sleep(for: .milliseconds(600)); Recorder.shared.conflict = item }
            return
        }
        saveProgress(force: true)
        cancelNext()
        liveReturn = nil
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
        findSources()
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

    func expect(_ facts: VideoFacts, for item: PlayItem) { if facts != VideoFacts() { expected[item.id] = facts } }
    /// Asked a few times, because adaptive streams start low and climb.
    private func learnPicture() {
        guard let item else { return }
        factsTask?.cancel()
        let token = generation, named = VideoFacts(name: item.title), client = app?.client
        var hint = (expected[item.id] ?? VideoFacts()).merged(named)
        let ask = expected[item.id] == nil && item.kind == .movie && engineKind == .vlc
        factsTask = Task { [weak self] in
            // VLC doesn't say whether a picture is HDR, but the panel often knows.
            if ask, let info = try? await client?.movieInfo(item.streamID) { self?.expect(info.video, for: item); hint = info.video.merged(named) }
            for wait in [1.0, 4, 10, 30] {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, let self, self.generation == token, let engine = self.engine else { return }
                var seen = await engine.facts()
                guard !Task.isCancelled, self.generation == token, seen.width > 0 else { continue }
                // A name may promise HDR for a file that Apple's player reads as plain.
                if self.engineKind == .vlc || item.isLive { seen = seen.merged(hint) } else { seen.sound = hint.sound }
                if seen != self.video { self.video = seen }
            }
        }
    }

    func retry() { cycles = 0; resumeAt = item?.isLive == true ? 0 : position; findSources(); start(0) }

    private func findSources() {
        guard let item, let app, let client = app.client else { return }
        relayed = false
        playsFromPhone = true
        if let recording = Recorder.shared.recording(for: item) {
            sources = [PlaySource(url: recording.file, engine: .vlc)]
        } else if let file = DownloadStore.shared.localFile(for: item, account: client.account.id) {
            let native = ["mp4", "m4v", "mov"].contains(file.pathExtension.lowercased())
            sources = (native ? [PlaySource(url: file, engine: .apple)] : []) + [PlaySource(url: file, engine: .vlc)]
        } else {
            playsFromPhone = false
            sources = client.sources(for: item, formats: app.info?.formats ?? [], preferVLC: UserDefaults.standard.bool(forKey: "preferVLC"))
            if let relay = Recorder.shared.relaySource(for: item) { relayed = true; sources = [PlaySource(url: relay, engine: .vlc)] }
        }
    }

    // MARK: Recording

    /// Lets go of the connection so that a recording can take it.
    func hold() {
        generation += 1
        watchdog?.cancel()
        clearStall()
        engine?.stop()
        engine = nil
        host.show(nil)
        if inPictureInPicture { inPictureInPicture = false; presentation = .full }
        phase = .loading
    }
    /// Opens the same channel again from wherever it can be watched now.
    func rejoin() { guard item != nil else { return }; cycles = 0; resumeAt = 0; findSources(); start(0) }
    func recordingEnded() { if relayed { Task { try? await Task.sleep(for: .milliseconds(700)); if relayed { rejoin() } } } }
    /// Plays the last moments of the channel being recorded, then returns to the live picture.
    func replay(_ seconds: Double = 30) {
        guard let live = item, live.isLive, let app, let recording = Recorder.shared.current, Recorder.shared.isRecording(live) else { return }
        let channels = queue
        play(recording.playItem, app: app, keepSize: true, startAt: max(1, Recorder.shared.seconds - seconds))
        liveReturn = live
        liveQueue = channels
    }
    func returnToLive() {
        guard let live = liveReturn, let app else { return }
        play(live, queue: liveQueue, app: app, keepSize: true)
    }

    // MARK: Next episode

    private func countDown() {
        guard let i = index, queue.indices.contains(i + 1) else { return }
        // Off screen there is nobody to press a button, so go straight on.
        guard presentation == .full, UIApplication.shared.applicationState == .active else { step(1); return }
        upNext = (queue[i + 1], .now.addingTimeInterval(8))
        nextTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { self?.playNext() }
        }
    }
    func playNext() { cancelNext(); step(1) }
    func cancelNext() { nextTask?.cancel(); nextTask = nil; if upNext != nil { upNext = nil } }

    /// The viewer's own play button. A follower may only retry a stream that failed.
    func toggle() {
        if followsHost, phase != .failed { return }
        isPlaying ? pause() : resume()
    }
    func pause() { settling = false; wantsPlayback = false; engine?.pause() }
    func resume() {
        settling = false
        cancelNext()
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
        cancelNext()
        position = target
        // After the end there is nothing left to move in, so open it again at the new place.
        if phase == .ended { resumeAt = target; start(sourceIndex); return }
        engine?.seek(to: target)
        // VLC drops the picture when it jumps while paused, so it runs briefly until there is a new one.
        if engineKind == .vlc, phase == .paused || settling {
            settling = true
            hasPicture = false
            ticks = -1
            engine?.play()
        }
        updateNowPlaying()
    }
    func skip(_ seconds: Double) { if !followsHost, item?.isLive == false, duration > 0 { seek(to: position + seconds) } }
    func setRate(_ value: Float) { rate = value; engine?.setRate(value); updateNowPlaying() }
    func togglePictureInPicture() {
        inPictureInPicture ? engine?.stopPictureInPicture() : engine?.startPictureInPicture()
    }

    func close() {
        saveProgress(force: true)
        cancelNext()
        clearStall()
        liveReturn = nil
        relayed = false
        generation += 1
        watchdog?.cancel()
        artworkTask?.cancel()
        factsTask?.cancel()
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
        if Recorder.shared.active != nil { Recorder.shared.stayAwake() } else { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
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

    private func clearStall() { stall?.cancel(); stall = nil }

    private func start(_ index: Int) {
        clearStall()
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
        settling = false
        wantsPlayback = true
        phase = .loading
        video = VideoFacts()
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
        if relayed, !Recorder.shared.isRecording(item) { rejoin(); return }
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
            clearStall()
            if !hasPlayed { hasPlayed = true; learnPicture(); if rate != 1 { engine?.setRate(rate) } }
            phase = .playing
            host.refresh()
            updateNowPlaying()
        case .paused:
            phase = .paused
            saveProgress(force: true)
            updateNowPlaying()
        case .buffering:
            if phase != .loading { phase = .loading }
            // A live channel frozen this long isn't coming back by itself.
            if item?.isLive == true, hasPlayed, stall == nil {
                let token = generation
                stall = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(12))
                    guard let self, !Task.isCancelled else { return }
                    self.stall = nil
                    if self.generation == token, self.phase == .loading, self.wantsPlayback { self.recover() }
                }
            }
        case .time(let time, let length):
            if hasPlayed, time > 0, time != position { ticks += 1; hasPicture = ticks >= 3 }
            if settling, hasPicture { pause() }
            // The first ticks after a resume can still report zero.
            if hasPlayed || time > 0 { position = time }
            if length > 0 { duration = length }
            if hasPlayed, phase == .loading, wantsPlayback, engineKind == .vlc { phase = .playing }
            if hasPlayed, time > 60 { cycles = 0 }
            saveProgress(force: false)
        case .ended:
            if item?.isLive == true { recover(); return }
            if liveReturn != nil { returnToLive(); return }
            position = duration
            saveProgress(force: true)
            phase = .ended
            if hasNext, !followsHost, item?.kind == .episode, UserDefaults.standard.object(forKey: "autoNext") as? Bool ?? true { countDown() }
        case .failed: recover()
        case .pictureInPicture(let active):
            inPictureInPicture = active
            if active { presentation = .hidden } else if presentation == .hidden, item != nil { presentation = .mini }
        case .restore: presentation = .full
        }
    }

    private func saveProgress(force: Bool) {
        guard let item, let app, !item.isLive, liveReturn == nil, duration > 0, position > 5, force || Date().timeIntervalSince(lastSaved) > 10 else { return }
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
        info[MPMediaItemPropertyTitle] = item.isLive ? item.title : Titles.clean(item.title)
        info[MPMediaItemPropertyArtist] = item.subtitle.isEmpty ? Brand.name : item.subtitle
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
