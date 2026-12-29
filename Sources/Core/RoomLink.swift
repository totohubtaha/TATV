#if canImport(CryptoKit)
import CryptoKit
import Foundation

/// Everything that leaves the device is sealed with a key made from the room code. The relays only see random bytes.
struct RoomCipher: Sendable {
    private let key: SymmetricKey
    let topic: String

    init(code: String) {
        // Repeated hashing makes guessing codes against captured traffic expensive.
        var block = Data(SHA256.hash(data: Data("tatv-room-1|\(code)".utf8)))
        for _ in 0..<60_000 { block = Data(SHA256.hash(data: block)) }
        let root = SymmetricKey(data: block)
        key = HKDF<SHA256>.deriveKey(inputKeyMaterial: root, info: Data("messages".utf8), outputByteCount: 32)
        let name = HKDF<SHA256>.deriveKey(inputKeyMaterial: root, info: Data("topic".utf8), outputByteCount: 16)
        topic = "tatv1/" + name.withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
    }
    func seal(_ message: RoomMessage) -> Data? {
        guard let plain = try? JSONEncoder().encode(message) else { return nil }
        return try? AES.GCM.seal(plain, using: key).combined
    }
    func open(_ data: Data) -> RoomMessage? {
        guard let box = try? AES.GCM.SealedBox(combined: data), let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return try? JSONDecoder().decode(RoomMessage.self, from: plain)
    }
    func fingerprint(_ text: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: key).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

/// Keeps a connection to two independent public relays. Each message goes to both and duplicates are dropped,
/// so a room survives one relay being down.
@MainActor
final class RoomLink {
    static let relays = [URL(string: "wss://broker.emqx.io:8084/mqtt")!, URL(string: "wss://broker.hivemq.com:8884/mqtt")!]

    private let cipher: RoomCipher
    private var sockets: [URL: URLSessionWebSocketTask] = [:]
    private var loops: [Task<Void, Never>] = []
    private var seen: [String] = []
    private(set) var online = Set<URL>()
    var onMessage: ((RoomMessage) -> Void)?
    /// Called with true each time a relay becomes ready, and with false when none is left.
    var onReady: ((Bool) -> Void)?

    init(cipher: RoomCipher) { self.cipher = cipher }

    func start() {
        for relay in Self.relays {
            loops.append(Task { [weak self] in
                var delay = 1.0
                while !Task.isCancelled {
                    if await self?.run(relay) == true { delay = 1 }
                    try? await Task.sleep(for: .seconds(delay))
                    delay = min(delay * 2, 15)
                }
            })
        }
    }

    func send(_ message: RoomMessage) {
        guard let body = cipher.seal(message) else { return }
        remember(message.id)
        let packet = MQTT.publish(cipher.topic, body)
        for relay in online { sockets[relay]?.send(.data(packet)) { _ in } }
    }

    /// Gives a final message a moment to leave before the sockets close.
    func stop() {
        onMessage = nil
        onReady = nil
        loops.forEach { $0.cancel() }
        let open = Array(sockets.values)
        sockets = [:]
        online = []
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            for socket in open { socket.send(.data(MQTT.disconnect)) { _ in socket.cancel(with: .normalClosure, reason: nil) } }
        }
    }

    private func remember(_ id: String) {
        seen.append(id)
        if seen.count > 400 { seen.removeFirst(200) }
    }

    /// Runs one connection until it drops. Returns true if it had been ready.
    private func run(_ relay: URL) async -> Bool {
        let socket = URLSession.shared.webSocketTask(with: relay, protocols: ["mqtt"])
        sockets[relay] = socket
        socket.resume()
        var ready = false, buffer = Data()
        let keeper = Task {
            // Give up on a relay that accepts the socket but never answers.
            try? await Task.sleep(for: .seconds(12))
            if !Task.isCancelled, !self.online.contains(relay) { socket.cancel(); return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                if !Task.isCancelled { try? await socket.send(.data(MQTT.ping)) }
            }
        }
        do {
            try await socket.send(.data(MQTT.connect(clientID: "tatv" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(18))))
            loop: while !Task.isCancelled {
                guard case .data(let data) = try await socket.receive() else { continue }
                buffer.append(data)
                guard let packets = MQTT.parse(&buffer) else { break }
                for packet in packets {
                    switch packet {
                    case .connected(true): try await socket.send(.data(MQTT.subscribe(cipher.topic)))
                    case .connected(false), .subscribed(false): break loop
                    case .subscribed(true):
                        ready = true
                        if !Task.isCancelled { online.insert(relay); onReady?(true) }
                    case .message(let topic, let body):
                        guard topic == cipher.topic, let message = cipher.open(body), !seen.contains(message.id) else { continue }
                        remember(message.id)
                        onMessage?(message)
                    case .other: break
                    }
                }
            }
        } catch {}
        keeper.cancel()
        if !Task.isCancelled {
            socket.cancel()
            online.remove(relay)
            if online.isEmpty { onReady?(false) }
        }
        return ready
    }
}
#endif
