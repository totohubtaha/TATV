import AVFoundation
import Network
import Observation
import UIKit
import UserNotifications
import VLCKitSPM
#if canImport(VLCKit)
import VLCKit
#endif

struct Recording: Codable, Identifiable, Hashable {
    var id = UUID()
    var channel: PlayItem
    var account: UUID
    var title: String
    var start = Date.now
    var seconds = 0.0
    var bytes: Int64 = 0
    /// Moments the viewer flagged, in seconds from the start.
    var marks: [Double] = []
    var done = false

    var file: URL { Recorder.folder.appending(path: "\(id.uuidString).ts") }
    var picture: URL { Recorder.folder.appending(path: "\(id.uuidString).jpg") }
    /// Saved as a catch-up item with a special start, so history written here still opens in older versions of the app.
    var playItem: PlayItem {
        PlayItem(kind: .catchup, streamID: channel.streamID, title: title, subtitle: channel.title,
                 artwork: FileManager.default.fileExists(atPath: picture.path) ? picture.absoluteString : channel.artwork, ext: "ts", catchupStart: "rec:" + id.uuidString)
    }
}

/// A programme to record later. It starts by itself only while the app is running.
struct PlannedRecording: Codable, Identifiable, Hashable {
    var id: String
    var channel: PlayItem
    var account: UUID
    var title: String
    var start: Date
    var end: Date
}

/// Saves live channels to the phone. One at a time.
@MainActor @Observable
final class Recorder: NSObject {
    static let shared = Recorder()
    static let extra: TimeInterval = 15 * 60
    private(set) var entries: [Recording] = []
    private(set) var plans: [PlannedRecording] = []
    private(set) var active: UUID?
    private(set) var stopAt: Date?
    /// Progress of the recording under way. Its entry is only brought up to date now and then, so lists don't redraw every second.
    private(set) var seconds = 0.0
    private(set) var bytes: Int64 = 0
    /// Why the last recording ended by itself.
    var problem: String?
    /// Something the viewer asked to play that would take the only connection away from the recording.
    var conflict: PlayItem?

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private weak var player: PlayerSession?
    @ObservationIgnored private var capture: CaptureFile?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var relay: LocalRelay?
    @ObservationIgnored private var silence: AVAudioPlayer?
    @ObservationIgnored private var shots: [UUID: Snapshot] = [:]
    @ObservationIgnored private var beats = 0
    @ObservationIgnored private var starting = false

    nonisolated static var folder: URL {
        var url = URL.applicationSupportDirectory.appending(path: "Recordings")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }
    nonisolated static var freeSpace: Int64 {
        (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    override private init() {
        super.init()
        func read<T: Decodable>(_ name: String) -> T? { (try? Data(contentsOf: Self.folder.appending(path: name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        entries = read("index.json") ?? []
        plans = (read("plans.json") ?? []).filter { (p: PlannedRecording) in p.end > .now }
        // The app was closed in the middle of these. What was saved up to then still plays.
        for i in entries.indices where !entries[i].done {
            entries[i].done = true
            entries[i].bytes = (try? entries[i].file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init) ?? 0
        }
        entries.removeAll { !FileManager.default.fileExists(atPath: $0.file.path) || $0.bytes == 0 }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let ended = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.ended.rawValue
            MainActor.assumeIsolated { if ended { self?.stayAwake() } }
        }
    }
    func attach(app: AppModel, player: PlayerSession) {
        self.app = app
        self.player = player
        if ticker == nil { ticker = Task { [weak self] in while !Task.isCancelled { self?.tick(); try? await Task.sleep(for: .seconds(1)) } } }
    }
    private func save() {
        try? JSONEncoder().encode(entries).write(to: Self.folder.appending(path: "index.json"), options: .atomic)
        try? JSONEncoder().encode(plans).write(to: Self.folder.appending(path: "plans.json"), options: .atomic)
    }

    // MARK: Looking things up

    var current: Recording? { active.flatMap { id in entries.first { $0.id == id } } }
    func isRecording(_ item: PlayItem?) -> Bool { item?.isLive == true && current?.channel.id == item?.id }
    func recording(for item: PlayItem?) -> Recording? {
        guard let start = item?.catchupStart, start.hasPrefix("rec:"), let id = UUID(uuidString: String(start.dropFirst(4))) else { return nil }
        return entries.first { $0.id == id }
    }
    /// True when the subscription allows one connection only, so watching has to share the recording's.
    private var single: Bool { app?.info?.maxConnections == 1 }
    /// The channel being recorded, read back from the phone instead of over a second connection.
    func relaySource(for item: PlayItem) -> URL? { single && isRecording(item) ? relay?.url : nil }
    func blocks(_ item: PlayItem) -> Bool {
        guard active != nil, single, !isRecording(item), recording(for: item) == nil else { return false }
        return DownloadStore.shared.localFile(for: item, account: app?.current?.id) == nil
    }

    // MARK: Recording

    func start(_ channel: PlayItem, title: String, until: Date?) {
        guard active == nil, !starting, channel.isLive, let app, let client = app.client else { return }
        guard Self.freeSpace > 1_000_000_000 else { problem = L("المساحة قليلة. فرّغ على الأقل 1 GB وجرّب مرة ثانية.", "Not enough space. Free up at least 1 GB and try again."); return }
        problem = nil
        starting = true
        let shares = single && player?.item != nil && player?.playsFromPhone == false
        let same = player?.item?.id == channel.id
        // One connection: the player lets go of it, then watches through the recording.
        if shares { if same { player?.hold() } else { player?.close() } }
        Task {
            if shares { try? await Task.sleep(for: .milliseconds(700)) }
            begin(channel, title: title, until: until, client: client, formats: app.info?.formats ?? [])
            starting = false
            guard shares, same, active != nil else { if shares, same { player?.rejoin() }; return }
            for _ in 0..<50 where active != nil && (capture?.seconds ?? 0) < 5 { try? await Task.sleep(for: .milliseconds(500)) }
            if player?.item?.id == channel.id { player?.rejoin() }
        }
    }
    private func begin(_ channel: PlayItem, title: String, until: Date?, client: XtreamClient, formats: [String]) {
        var channel = channel
        channel.subtitle = ""
        let entry = Recording(channel: channel, account: client.account.id, title: title.isEmpty ? channel.title : title)
        guard let file = try? CaptureFile(url: entry.file) else { problem = L("تعذّر حفظ التسجيل على الجهاز.", "The recording couldn't be saved on this device."); return }
        var seen = Set<URL>()
        let sources = client.sources(for: channel, formats: formats).map(\.url).filter { seen.insert($0).inserted }
        let work = LiveCapture(sources: sources, file: file)
        entries.insert(entry, at: 0)
        active = entry.id
        stopAt = until
        capture = file
        seconds = 0
        bytes = 0
        beats = 0
        relay = LocalRelay(file)
        job = Task.detached { [weak self] in
            do { try await work.run() } catch { await self?.stop(because: L("توقف التسجيل: تعذّرت الكتابة على الجهاز.", "Recording stopped: the device couldn't save it.")) }
        }
        stayAwake()
        save()
    }

    func stop(because reason: String? = nil) {
        guard let id = active else { return }
        sync(entry: true)
        job?.cancel()
        job = nil
        relay?.stop()
        relay = nil
        capture = nil
        active = nil
        stopAt = nil
        silence?.stop()
        silence = nil
        if let reason { problem = reason }
        if let i = entries.firstIndex(where: { $0.id == id }) {
            entries[i].done = true
            if entries[i].bytes == 0 {
                try? FileManager.default.removeItem(at: entries[i].file)
                entries.remove(at: i)
                problem = reason ?? L("ما وصل بث من هذه القناة، فما انحفظ شيء.", "Nothing arrived from this channel, so nothing was saved.")
            } else {
                photograph(entries[i])
                if UIApplication.shared.applicationState != .active { announce(entries[i]) }
            }
        }
        save()
        player?.recordingEnded()
    }
    func extend(to date: Date?) { stopAt = date }
    /// Flags what just happened on screen. The picture runs behind the recording, so it points a little earlier.
    func mark() {
        guard let i = entries.firstIndex(where: { $0.id == active }) else { return }
        entries[i].marks.append(max(0, (capture?.seconds ?? 0) - 30))
        save()
    }
    func remove(_ entry: Recording) {
        if entry.id == active { stop() }
        if player?.item?.id == entry.playItem.id { player?.close() }
        try? FileManager.default.removeItem(at: entry.file)
        try? FileManager.default.removeItem(at: entry.picture)
        entries.removeAll { $0.id == entry.id }
        save()
    }
    func rename(_ entry: Recording, _ title: String) {
        guard let i = entries.firstIndex(where: { $0.id == entry.id }), !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        entries[i].title = title
        save()
    }
    func removeAll(account: UUID) {
        entries.filter { $0.account == account }.forEach(remove)
        plans.removeAll { $0.account == account }
        save()
    }

    private func sync(entry: Bool) {
        guard let capture else { return }
        seconds = capture.seconds
        bytes = capture.bytes
        guard entry, let i = entries.firstIndex(where: { $0.id == active }) else { return }
        entries[i].seconds = seconds
        entries[i].bytes = bytes
    }
    private func tick() {
        startPlanned()
        guard active != nil else { return }
        beats += 1
        sync(entry: beats % 10 == 0)
        if beats % 10 == 0 {
            save()
            if Self.freeSpace < 500_000_000 { stop(because: L("توقف التسجيل لأن مساحة الجهاز امتلأت. الجزء السابق محفوظ.", "Recording stopped because the device is full. Everything before that was saved.")); return }
        }
        if beats == 90, (capture?.bytes ?? 0) == 0 { stop(); return }
        if let current, current.seconds > 25, !FileManager.default.fileExists(atPath: current.picture.path), beats % 30 == 0 { photograph(current) }
        if let stopAt, stopAt <= .now { stop() }
    }

    /// iOS suspends an app in the background unless it is playing sound, and a suspended app can't record.
    func stayAwake() {
        guard active != nil else { return }
        let session = AVAudioSession.sharedInstance()
        if player?.item == nil { try? session.setCategory(.playback, mode: .default, options: .mixWithOthers) }
        try? session.setActive(true)
        if silence == nil {
            silence = try? AVAudioPlayer(data: Self.quiet)
            silence?.numberOfLoops = -1
        }
        silence?.play()
    }
    /// One second of silence as a WAV file.
    private static let quiet: Data = {
        func le<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        let rate: UInt32 = 8000
        let size: UInt32 = rate * 2
        var wav = Data("RIFF".utf8)
        wav += le(size + 36)
        wav += Data("WAVEfmt ".utf8)
        wav += le(UInt32(16))
        wav += le(UInt16(1))
        wav += le(UInt16(1))
        wav += le(rate)
        wav += le(size)
        wav += le(UInt16(2))
        wav += le(UInt16(16))
        wav += Data("data".utf8)
        wav += le(size)
        wav += Data(count: Int(size))
        return wav
    }()

    private func announce(_ entry: Recording) {
        let content = UNMutableNotificationContent()
        content.title = L("انحفظ التسجيل", "Recording saved")
        content.body = "\(entry.title) · \(clock(entry.seconds))"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: entry.id.uuidString, content: content, trigger: nil))
    }
    private func photograph(_ entry: Recording) {
        guard shots[entry.id] == nil, !FileManager.default.fileExists(atPath: entry.picture.path) else { return }
        shots[entry.id] = Snapshot(entry.file, to: entry.picture) { [weak self] saved in
            guard let self else { return }
            self.shots[entry.id] = nil
            // Touching the entry redraws the cards that show it.
            if saved, let i = self.entries.firstIndex(where: { $0.id == entry.id }) { let copy = self.entries[i]; self.entries[i] = copy }
        }
    }

    // MARK: Later

    func planned(_ entry: EPGEntry, _ channel: Channel) -> Bool { plans.contains { $0.id == Reminders.id(entry, channel) } }
    func togglePlan(_ entry: EPGEntry, _ channel: Channel, remind: Bool = true) async {
        let id = Reminders.id(entry, channel)
        let reminded = Reminders.shared.scheduled.contains(id)
        if plans.contains(where: { $0.id == id }) {
            plans.removeAll { $0.id == id }
            save()
            if reminded { await Reminders.shared.toggle(entry, channel) }
        } else if let account = app?.current?.id {
            plans.append(PlannedRecording(id: id, channel: channel.playItem, account: account, title: entry.title, start: entry.start, end: entry.end))
            plans.sort { $0.start < $1.start }
            // Saved first, because the next line may wait for the viewer to answer the notifications question.
            save()
            if !reminded, remind { await Reminders.shared.toggle(entry, channel) }
        }
    }
    func cancel(_ plan: PlannedRecording) {
        plans.removeAll { $0.id == plan.id }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [plan.id])
        Task { await Reminders.shared.reload() }
        save()
    }
    private func startPlanned() {
        guard !plans.isEmpty else { return }
        if plans.contains(where: { $0.end <= .now }) { plans.removeAll { $0.end <= .now }; save() }
        guard active == nil, !starting, app?.info != nil, let plan = plans.first(where: { $0.start.timeIntervalSinceNow < 60 && $0.account == app?.current?.id }) else { return }
        plans.removeAll { $0.id == plan.id }
        save()
        start(plan.channel, title: plan.title, until: plan.end.addingTimeInterval(Self.extra))
    }
}

/// Takes one picture out of a recording for its card.
@MainActor
private final class Snapshot: NSObject, VLCMediaThumbnailerDelegate {
    private var maker: VLCMediaThumbnailer?
    private let target: URL
    private let done: (Bool) -> Void

    init?(_ file: URL, to target: URL, done: @escaping (Bool) -> Void) {
        guard let media = VLCMedia(url: file) else { return nil }
        self.target = target
        self.done = done
        super.init()
        let maker = VLCMediaThumbnailer(media: media, andDelegate: self)
        maker.thumbnailWidth = 640
        maker.thumbnailHeight = 360
        maker.snapshotPosition = 0.5
        self.maker = maker
        maker.fetchThumbnail()
    }
    nonisolated func mediaThumbnailerDidTimeOut(_ mediaThumbnailer: VLCMediaThumbnailer) { Task { @MainActor in self.done(false) } }
    nonisolated func mediaThumbnailer(_ mediaThumbnailer: VLCMediaThumbnailer, didFinishThumbnail thumbnail: CGImage) {
        let data = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.85)
        Task { @MainActor in self.done(data != nil && (try? data?.write(to: self.target, options: .atomic)) != nil) }
    }
}

/// Hands the growing recording to the player on this phone, so watching doesn't need its own connection.
final class LocalRelay: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "relay")
    private let file: CaptureFile
    private var over = false
    private let path = UUID().uuidString

    init?(_ file: CaptureFile) {
        let setup = NWParameters.tcp
        setup.requiredInterfaceType = .loopback
        guard let listener = try? NWListener(using: setup) else { return nil }
        self.file = file
        self.listener = listener
        listener.newConnectionHandler = { [weak self] in self?.serve($0) }
        listener.start(queue: queue)
    }
    var url: URL? { listener.port.flatMap { $0.rawValue == 0 ? nil : URL(string: "http://127.0.0.1:\($0.rawValue)/\(path).ts") } }
    func stop() { queue.async { self.over = true; self.listener.cancel() } }

    private func serve(_ link: NWConnection) {
        link.start(queue: queue)
        link.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self, let data, String(decoding: data, as: UTF8.self).contains(self.path), let reader = try? FileHandle(forReadingFrom: self.file.url) else { link.cancel(); return }
            try? reader.seek(toOffset: UInt64(self.file.byte(secondsBack: 14)))
            link.send(content: Data("HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\nConnection: close\r\n\r\n".utf8), completion: .contentProcessed { _ in self.pump(reader, link) })
        }
    }
    private func pump(_ reader: FileHandle, _ link: NWConnection) {
        if over || link.state == .cancelled { try? reader.close(); link.cancel(); return }
        guard let data = try? reader.read(upToCount: 188 * 700), !data.isEmpty else {
            queue.asyncAfter(deadline: .now() + 0.2) { self.pump(reader, link) }
            return
        }
        link.send(content: data, completion: .contentProcessed { error in
            if error == nil { self.pump(reader, link) } else { try? reader.close(); link.cancel() }
        })
    }
}
