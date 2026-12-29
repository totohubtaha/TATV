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
        session.getAllTasks { tasks in
            let alive = Set(tasks.compactMap(\.taskDescription))
            Task { @MainActor in
                // Transfers the system dropped, for example after the app was force-quit.
                for i in self.entries.indices where self.entries[i].state != .done && !alive.contains(self.entries[i].id) { self.entries[i].state = .failed }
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
        guard item.kind == .movie || item.kind == .episode, let source = client.sources(for: item).first else { return }
        let ext = item.ext.filter { $0.isLetter || $0.isNumber }
        let entry = DownloadEntry(item: item, account: client.account.id, file: UUID().uuidString + "." + (ext.isEmpty ? "mp4" : ext))
        if let old = self.entry(for: item, account: client.account.id) {
            guard old.state == .failed else { return }
            entries.removeAll { $0.id == old.id }
        }
        entries.insert(entry, at: 0)
        let task = session.downloadTask(with: source.url)
        task.taskDescription = entry.id
        task.resume()
        save()
    }

    func remove(_ entry: DownloadEntry) {
        session.getAllTasks { tasks in tasks.filter { $0.taskDescription == entry.id }.forEach { $0.cancel() } }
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
            if error != nil { update(task.taskDescription) { if $0.state != .done { $0.state = .failed } }; save() }
        }
    }
}
