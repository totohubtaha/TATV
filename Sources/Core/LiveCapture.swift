import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The parts of an HLS playlist that saving a live channel needs.
struct HLSPlaylist: Equatable {
    struct Segment: Equatable { var sequence: Int; var url: URL; var duration: Double }
    var segments: [Segment] = []
    var target = 6.0
    /// The best quality when this is a list of qualities rather than of segments.
    var variant: URL?
    /// Encrypted, or not made of transport stream files.
    var unsupported = false

    init?(_ text: String, base: URL) {
        guard text.contains("#EXTM3U") else { return nil }
        var sequence = 0, length = 0.0, best = -1, pending: Int?
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            func value(_ tag: String) -> String? { line.hasPrefix(tag) ? String(line.dropFirst(tag.count)) : nil }
            if let v = value("#EXT-X-MEDIA-SEQUENCE:") { sequence = Int(v) ?? 0 }
            else if let v = value("#EXT-X-TARGETDURATION:") { target = max(Double(v) ?? 6, 1) }
            else if let v = value("#EXTINF:") { length = Double(v.prefix { $0 != "," }) ?? target }
            else if let v = value("#EXT-X-KEY:") { if !v.contains("METHOD=NONE") { unsupported = true } }
            else if line.hasPrefix("#EXT-X-MAP:") || line.hasPrefix("#EXT-X-BYTERANGE:") || line.hasPrefix("#EXT-X-MEDIA:") && line.contains("TYPE=AUDIO") && line.contains("URI=") { unsupported = true }
            else if let v = value("#EXT-X-STREAM-INF:") {
                pending = v.range(of: "(^|,)BANDWIDTH=[0-9]+", options: .regularExpression).flatMap { Int(v[$0].drop { !$0.isNumber }) } ?? 0
            } else if !line.hasPrefix("#"), !line.isEmpty, let url = URL(string: line, relativeTo: base)?.absoluteURL {
                if let rate = pending { if rate > best { best = rate; variant = url }; pending = nil } else {
                    segments.append(Segment(sequence: sequence, url: url, duration: length))
                    sequence += 1
                }
            }
        }
    }
}

/// Joins pieces of transport stream into one file with a single clock that starts near zero and never jumps,
/// so a recording that lost its connection still has a correct length and can be searched.
struct TSTimeline {
    private static let wrap: Int64 = 1 << 33
    private var rest: [UInt8] = []
    private var offset: Int64?
    private var clock: Int64 = 0
    private var elapsed: Int64 = 0
    private var sawClock = false
    private var packets = 0
    private(set) var synced = false
    var seconds: Double { Double(elapsed) / 90_000 }

    /// Drops half a packet left by a broken connection.
    mutating func cut() { rest = [] }

    mutating func process(_ data: Data) -> Data {
        var b = rest + [UInt8](data)
        var i = 0
        var out = [UInt8]()
        out.reserveCapacity(b.count)
        while i + 188 <= b.count {
            guard b[i] == 0x47, i + 188 == b.count || b[i + 188] == 0x47 else { i += 1; continue }
            synced = true
            packets += 1
            stamp(&b, i)
            out.append(contentsOf: b[i..<i + 188])
            i += 188
        }
        rest = Array(b[i...])
        return Data(out)
    }

    private mutating func stamp(_ b: inout [UInt8], _ p: Int) {
        let control = b[p + 3] >> 4 & 3
        var at = p + 4
        if control & 2 != 0 {
            let length = Int(b[at])
            if length >= 7, length <= 183, b[at + 1] & 0x10 != 0 {
                let raw = Int64(b[at + 2]) << 25 | Int64(b[at + 3]) << 17 | Int64(b[at + 4]) << 9 | Int64(b[at + 5]) << 1 | Int64(b[at + 6] >> 7)
                let t = shift(raw, isClock: true)
                b[at + 2] = UInt8(t >> 25 & 0xFF); b[at + 3] = UInt8(t >> 17 & 0xFF); b[at + 4] = UInt8(t >> 9 & 0xFF); b[at + 5] = UInt8(t >> 1 & 0xFF)
                b[at + 6] = UInt8(t & 1) << 7 | b[at + 6] & 0x7F
            }
            at += 1 + length
        }
        // The start of a picture or sound block carries its own times. Scrambled ones can't be read.
        guard control & 1 != 0, b[p + 1] & 0x40 != 0, b[p + 3] & 0xC0 == 0, at + 14 <= p + 188, b[at] == 0, b[at + 1] == 0, b[at + 2] == 1 else { return }
        let stream = b[at + 3]
        guard (0xC0...0xEF).contains(stream) || stream == 0xBD || stream == 0xFD else { return }
        let has = b[at + 7] >> 6
        if has & 2 != 0 { time(&b, at + 9) }
        if has == 3, at + 19 <= p + 188 { time(&b, at + 14) }
    }
    private mutating func time(_ b: inout [UInt8], _ i: Int) {
        let raw = Int64(b[i] >> 1 & 7) << 30 | Int64(b[i + 1]) << 22 | Int64(b[i + 2] >> 1) << 15 | Int64(b[i + 3]) << 7 | Int64(b[i + 4] >> 1)
        let t = shift(raw, isClock: false)
        b[i] = b[i] & 0xF1 | UInt8(t >> 30 & 7) << 1
        b[i + 1] = UInt8(t >> 22 & 0xFF)
        b[i + 2] = UInt8(t >> 15 & 0x7F) << 1 | 1
        b[i + 3] = UInt8(t >> 7 & 0xFF)
        b[i + 4] = UInt8(t & 0x7F) << 1 | 1
    }

    private mutating func shift(_ raw: Int64, isClock: Bool) -> Int64 {
        func wrapped(_ v: Int64) -> Int64 { v & (Self.wrap - 1) }
        func gap(_ v: Int64) -> Int64 { let d = wrapped(v - clock); return d > Self.wrap / 2 ? d - Self.wrap : d }
        // Pictures and sound run a little ahead of the clock.
        let lead: Int64 = isClock ? 3_600 : 90_000
        if offset == nil { offset = lead - raw }
        var t = wrapped(raw + (offset ?? 0)), d = gap(t)
        if isClock ? (d < -18_000 || d > 270_000) : abs(d) > 900_000 {
            offset = clock + lead - raw
            t = wrapped(raw + (offset ?? 0))
            d = gap(t)
        }
        if isClock { sawClock = true }
        // A few streams have no clock of their own, so their pictures keep the time.
        if isClock || !sawClock && packets > 2_000, d > 0 { elapsed += d; clock = t }
        return t
    }
}

/// The growing file of one recording.
final class CaptureFile: @unchecked Sendable {
    private let lock = NSLock()
    private let handle: FileHandle
    private var timeline = TSTimeline()
    private var size: Int64 = 0
    /// Where each second starts, to join a recording a few seconds back.
    private var starts: [(second: Double, byte: Int64)] = []
    let url: URL

    init(url: URL) throws {
        self.url = url
        try Data().write(to: url)
        handle = try FileHandle(forWritingTo: url)
    }
    var seconds: Double { lock.lock(); defer { lock.unlock() }; return timeline.seconds }
    var bytes: Int64 { lock.lock(); defer { lock.unlock() }; return size }

    func append(_ data: Data) throws {
        lock.lock(); defer { lock.unlock() }
        let ready = timeline.process(data)
        guard !ready.isEmpty else { return }
        if timeline.seconds >= (starts.last?.second ?? -1) + 1 { starts.append((timeline.seconds, size)) }
        try handle.write(contentsOf: ready)
        size += Int64(ready.count)
    }
    func cut() { lock.lock(); timeline.cut(); lock.unlock() }
    func byte(secondsBack: Double) -> Int64 {
        lock.lock(); defer { lock.unlock() }
        return starts.last { $0.second <= timeline.seconds - secondsBack }?.byte ?? 0
    }
    func close() { lock.lock(); try? handle.close(); lock.unlock() }
}

/// Pulls a live channel into a file until it is cancelled, over one connection, reconnecting when the source drops.
final class LiveCapture: @unchecked Sendable {
    enum Problem: Error { case refused(Int), notVideo, unsupported, stalled }
    let file: CaptureFile
    private let sources: [URL]
    private let session: URLSession
    private var next: [URL: Int] = [:]

    init(sources: [URL], file: CaptureFile) {
        self.sources = sources
        self.file = file
        let c = URLSessionConfiguration.default
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 15
        c.httpMaximumConnectionsPerHost = 1
        c.httpAdditionalHeaders = ["User-Agent": XtreamClient.userAgent]
        session = URLSession(configuration: c)
    }

    /// Returns when cancelled, or throws when the file can't be written.
    func run() async throws {
        defer { file.close(); session.invalidateAndCancel() }
        var index = 0, pause = 1.0
        while !Task.isCancelled, !sources.isEmpty {
            let before = file.bytes, source = sources[index]
            do {
                if source.pathExtension.lowercased() == "m3u8" { try await playlist(source) } else { try await stream(source) }
            } catch let error as WriteFailure { throw error.reason } catch {}
            if Task.isCancelled { break }
            file.cut()
            if file.bytes > before { pause = 1 } else { index = (index + 1) % sources.count; if index == 0 { pause = min(pause * 2, 10) } }
            try? await Task.sleep(nanoseconds: UInt64(pause * 1e9))
        }
    }
    private struct WriteFailure: Error { let reason: Error }
    private func save(_ data: Data) throws { do { try file.append(data) } catch { throw WriteFailure(reason: error) } }

    private func fetch(_ url: URL) async throws -> (Data, URL) {
        let (data, response) = try await session.data(from: url)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw Problem.refused(code) }
        return (data, response.url ?? url)
    }

    private func playlist(_ source: URL) async throws {
        var address = source, quiet = Date(), misses = 0
        while !Task.isCancelled {
            let list: HLSPlaylist
            do {
                let (data, place) = try await fetch(address)
                guard let parsed = HLSPlaylist(String(decoding: data, as: UTF8.self), base: place) else { throw Problem.notVideo }
                list = parsed
                misses = 0
            } catch {
                misses += 1
                if misses > 2 { throw error }
                try await Task.sleep(nanoseconds: 1_000_000_000)
                continue
            }
            if list.unsupported { throw Problem.unsupported }
            if let better = list.variant, list.segments.isEmpty { address = better; continue }
            guard let last = list.segments.last else { throw Problem.notVideo }
            // The first time, start a little back so there is something to watch at once. A panel that restarted counts from the beginning again.
            var from = next[source] ?? max(last.sequence - 2, list.segments[0].sequence)
            if last.sequence + 1 < from { from = last.sequence }
            for part in list.segments where part.sequence >= from {
                try Task.checkCancellation()
                if let (data, _) = try? await fetch(part.url) {
                    guard data.first == 0x47 else { throw Problem.unsupported }
                    try save(data)
                    quiet = Date()
                }
                next[source] = part.sequence + 1
            }
            if Date().timeIntervalSince(quiet) > list.target * 3 + 10 { throw Problem.stalled }
            try await Task.sleep(nanoseconds: UInt64(min(max(list.target / 2, 1), 5) * 1e9))
        }
    }

    private func stream(_ source: URL) async throws {
        var seen = 0
        for try await data in StreamTap.open(source, session.configuration) {
            try save(data)
            seen += data.count
            if seen > 60_000, file.bytes == 0 { throw Problem.notVideo }
        }
    }
}

/// Bytes of one long answer as they arrive.
private final class StreamTap: NSObject, URLSessionDataDelegate {
    private let out: AsyncThrowingStream<Data, Error>.Continuation
    private init(_ out: AsyncThrowingStream<Data, Error>.Continuation) { self.out = out }

    static func open(_ url: URL, _ config: URLSessionConfiguration) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { out in
            let session = URLSession(configuration: config, delegate: StreamTap(out), delegateQueue: nil)
            session.dataTask(with: url).resume()
            out.onTermination = { _ in session.invalidateAndCancel() }
        }
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler done: @escaping (URLSession.ResponseDisposition) -> Void) {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(code) { done(.allow) } else { out.finish(throwing: LiveCapture.Problem.refused(code)); done(.cancel) }
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { out.yield(data) }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) { out.finish(throwing: error) }
}
