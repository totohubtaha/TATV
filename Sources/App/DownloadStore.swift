import Foundation
import Observation

struct DownloadEntry: Codable, Identifiable, Hashable {
    enum State: String, Codable { case waiting, running, done, failed }
    var item: PlayItem
    var account: UUID
    var file: String
    var state: State = .waiting
    var progress = 0.0
    var bytes: Int64 = 0
    var date = Date.now
    var id: String { "\(account.uuidString)|\(item.id)" }
}

/// Saves movies and episodes for offline viewing. The system carries transfers on while the app is in the background.
@MainActor @Observable
final class DownloadStore: NSObject {
    static let shared = DownloadStore()
    private(set) var entries: [DownloadEntry] = []
    @ObservationIgnored private var session: URLSession!
    /// Used when the system's background service refuses a transfer or never starts it, as on some re-signed installs.
    @ObservationIgnored private var direct: URLSession!
    @ObservationIgnored private var movedToDirect = Set<String>()
    @ObservationIgnored private var lastUpdate: [String: Date] = [:]

    nonisolated static var folder: URL {
        var url = URL.applicationSupportDirectory.appending(path: "Downloads")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }
    nonisolated private static var index: URL { folder.appending(path: "index.json") }

    override private init() {
        super.init()
        entries = (try? Data(contentsOf: Self.index)).flatMap { try? JSONDecoder().decode([DownloadEntry].self, from: $0) } ?? []
        let config = URLSessionConfiguration.background(withIdentifier: "app.taplus.tatv.downloads")
        // One at a time: many subscriptions allow a single connection.
        config.httpMaximumConnectionsPerHost = 1
        config.httpAdditionalHeaders = ["User-Agent": XtreamClient.userAgent]
        config.sessionSendsLaunchEvents = true
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        let plain = URLSessionConfiguration.default
        plain.httpMaximumConnectionsPerHost = 1
        plain.httpAdditionalHeaders = config.httpAdditionalHeaders
        plain.urlCache = nil
        direct = URLSession(configuration: plain, delegate: self, delegateQueue: .main)
        let known = Set(entries.map(\.id))
        session.getAllTasks { tasks in
            let alive = Set(tasks.compactMap(\.taskDescription))
            Task { @MainActor in
                // Transfers the system dropped, for example after the app was force-quit.
                for i in self.entries.indices where self.entries[i].state != .done && known.contains(self.entries[i].id) && !alive.contains(self.entries[i].id) && !self.movedToDirect.contains(self.entries[i].id) { self.entries[i].state = .failed }
            }
        }
    }

    private func key(_ item: PlayItem, _ account: UUID?) -> String { "\(account?.uuidString ?? "")|\(item.id)" }
    func entry(for item: PlayItem, account: UUID?) -> DownloadEntry? { let k = key(item, account); return entries.first { $0.id == k } }
    func localFile(for item: PlayItem, account: UUID?) -> URL? {
        guard let entry = entry(for: item, account: account), entry.state == .done else { return nil }
        let url = Self.folder.appending(path: entry.file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func start(_ item: PlayItem, client: XtreamClient) {
        // A past programme is saved as one file, never as a playlist.
        guard item.kind != .live, let source = client.sources(for: item).first(where: { $0.url.pathExtension != "m3u8" }) else { return }
        let ext = item.kind == .catchup ? "ts" : item.ext.filter { $0.isLetter || $0.isNumber }
        let entry = DownloadEntry(item: item, account: client.account.id, file: UUID().uuidString + "." + (ext.isEmpty ? "mp4" : ext))
        if let old = self.entry(for: item, account: client.account.id) {
            guard old.state == .failed else { return }
            entries.removeAll { $0.id == old.id }
        }
        entries.insert(entry, at: 0)
        movedToDirect.remove(entry.id)
        let task = session.downloadTask(with: source.url)
        task.taskDescription = entry.id
        task.resume()
        save()
        Task { await watch(entry, source.url) }
    }

    /// If nothing at all is moving after a few seconds, the background service isn't doing its job.
    private func watch(_ entry: DownloadEntry, _ url: URL) async {
        for _ in 0..<720 {
            try? await Task.sleep(for: .seconds(8))
            guard let now = entries.first(where: { $0.id == entry.id }), now.file == entry.file, now.state == .waiting, !movedToDirect.contains(entry.id) else { return }
            if !entries.contains(where: { $0.state == .running }) { moveToDirect(entry.id, url); return }
        }
    }
    private func moveToDirect(_ id: String, _ url: URL) {
        guard entries.contains(where: { $0.id == id }), movedToDirect.insert(id).inserted else { return }
        session.getAllTasks { tasks in tasks.filter { $0.taskDescription == id }.forEach { $0.cancel() } }
        let task = direct.downloadTask(with: url)
        task.taskDescription = id
        task.resume()
    }

    func remove(_ entry: DownloadEntry) {
        for s in [session!, direct!] { s.getAllTasks { tasks in tasks.filter { $0.taskDescription == entry.id }.forEach { $0.cancel() } } }
        try? FileManager.default.removeItem(at: Self.folder.appending(path: entry.file))
        entries.removeAll { $0.id == entry.id }
        save()
    }
    func removeAll(account: UUID) { entries.filter { $0.account == account }.forEach(remove) }

    private func update(_ id: String?, _ change: (inout DownloadEntry) -> Void) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[i])
    }
    private func save() { try? JSONEncoder().encode(entries).write(to: Self.index, options: .atomic) }
}

// The session's delegate queue is the main queue.
extension DownloadStore: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ s: URLSession, downloadTask task: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten done: Int64, totalBytesExpectedToWrite total: Int64) {
        MainActor.assumeIsolated {
            guard let id = task.taskDescription, Date().timeIntervalSince(lastUpdate[id] ?? .distantPast) > 0.5 else { return }
            lastUpdate[id] = .now
            update(id) { $0.state = .running; $0.bytes = max(done, 0); $0.progress = total > 0 ? Double(done) / Double(total) : 0 }
        }
    }
    nonisolated func urlSession(_ s: URLSession, downloadTask task: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        MainActor.assumeIsolated {
            let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
            let type = task.response?.mimeType ?? ""
            update(task.taskDescription) { entry in
                let target = Self.folder.appending(path: entry.file)
                try? FileManager.default.removeItem(at: target)
                // Panels answer some refusals with an ordinary web page.
                guard (200..<300).contains(status), !type.hasPrefix("text/"), (try? FileManager.default.moveItem(at: location, to: target)) != nil else { entry.state = .failed; return }
                entry.state = .done
                entry.progress = 1
                entry.bytes = (try? target.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init) ?? entry.bytes
            }
            save()
        }
    }
    nonisolated func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        MainActor.assumeIsolated {
            guard let error, let id = task.taskDescription else { return }
            #if DEBUG
            NSLog("TEST download error=%@ direct=%d", "\(error)", s === direct ? 1 : 0)
            #endif
            // The background copy of a transfer that has moved was cancelled on purpose.
            if s !== direct, movedToDirect.contains(id) { return }
            if s !== direct, task.countOfBytesReceived == 0, (error as? URLError)?.code != .cancelled, let url = task.originalRequest?.url { moveToDirect(id, url); return }
            update(id) { if $0.state != .done { $0.state = .failed } }
            save()
        }
    }
}
