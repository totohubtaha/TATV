import Foundation

/// The small part of MQTT 3.1.1 that a watch room needs: connect, subscribe, publish at QoS 0 and ping.
enum MQTT {
    enum Incoming: Equatable { case connected(Bool), subscribed(Bool), message(topic: String, body: Data), other }

    private static func string(_ s: String) -> Data {
        let bytes = Data(s.utf8)
        return Data([UInt8(bytes.count >> 8), UInt8(bytes.count & 0xFF)]) + bytes
    }
    private static func packet(_ head: UInt8, _ body: Data) -> Data {
        var out = Data([head]), length = body.count
        repeat {
            var byte = UInt8(length % 128)
            length /= 128
            if length > 0 { byte |= 0x80 }
            out.append(byte)
        } while length > 0
        return out + body
    }
    static func connect(clientID: String, keepAlive: UInt16 = 60) -> Data {
        packet(0x10, string("MQTT") + Data([4, 2, UInt8(keepAlive >> 8), UInt8(keepAlive & 0xFF)]) + string(clientID))
    }
    static func subscribe(_ topic: String) -> Data { packet(0x82, Data([0, 1]) + string(topic) + Data([0])) }
    static func publish(_ topic: String, _ body: Data) -> Data { packet(0x30, string(topic) + body) }
    static let ping = Data([0xC0, 0])
    static let disconnect = Data([0xE0, 0])

    /// Takes complete packets off the front of the buffer and leaves any partial one. Returns nil when the data is malformed.
    static func parse(_ buffer: inout Data) -> [Incoming]? {
        var bytes = [UInt8](buffer), out: [Incoming] = []
        while bytes.count >= 2 {
            var length = 0, shift = 0, index = 1, complete = false
            while index < bytes.count, index <= 4 {
                length |= Int(bytes[index] & 0x7F) << shift
                shift += 7
                index += 1
                if bytes[index - 1] & 0x80 == 0 { complete = true; break }
            }
            if !complete { if index > 4 { return nil }; break }
            if length > 256 * 1024 { return nil }
            guard bytes.count >= index + length else { break }
            let head = bytes[0], body = Array(bytes[index..<index + length])
            bytes.removeFirst(index + length)
            switch head >> 4 {
            case 2: out.append(.connected(body.count == 2 && body[1] == 0))
            case 9: out.append(.subscribed(body.count >= 3 && body[2] < 0x80))
            case 3:
                guard body.count >= 2 else { return nil }
                let size = Int(body[0]) << 8 | Int(body[1])
                let start = 2 + size + (head & 0x06 != 0 ? 2 : 0)
                guard body.count >= start, let topic = String(bytes: body[2..<2 + size], encoding: .utf8) else { return nil }
                out.append(.message(topic: topic, body: Data(body[start...])))
            default: out.append(.other)
            }
        }
        buffer = Data(bytes)
        return out
    }
}

struct RoomState: Codable, Equatable, Sendable {
    var item: PlayItem?
    /// A keyed fingerprint of the provider, so members can tell whether stream numbers mean the same thing for them.
    var provider: String
    var playing: Bool
    var loading: Bool
    var position: Double
    var rate: Float
}

struct RoomMessage: Codable, Sendable {
    enum Kind: String, Codable, Sendable { case hello, here, state, chat, reaction, remove, full, bye, ended }
    var id = UUID().uuidString
    var from: String
    var name: String
    var kind: Kind
    var text: String?
    var target: String?
    var state: RoomState?
}

enum RoomCode {
    /// No 0/O or 1/I, so a code can be read aloud.
    static let alphabet = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ")
    static let length = 12

    static func random() -> String {
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in alphabet.randomElement(using: &generator)! })
    }
    /// Accepts a code typed with spaces or dashes, or a whole invitation containing one.
    static func clean(_ text: String) -> String? {
        let upper = text.uppercased()
        let pattern = "(?<![A-Z0-9])[2-9A-HJ-NP-Z]{4}[- ]?[2-9A-HJ-NP-Z]{4}[- ]?[2-9A-HJ-NP-Z]{4}(?![A-Z0-9])"
        guard let range = upper.range(of: pattern, options: .regularExpression) else { return nil }
        return upper[range].filter { $0 != "-" && $0 != " " }
    }
    static func pretty(_ code: String) -> String {
        stride(from: 0, to: code.count, by: 4).map { String(code.dropFirst($0).prefix(4)) }.joined(separator: "-")
    }
}

/// Finds the host's title in this member's own subscription.
enum RoomMatch {
    static func key(_ s: String) -> String { foldForSearch(s).filter { $0.isLetter || $0.isNumber } }
    static func find<T: CatalogItem>(_ name: String, id: Int?, sameProvider: Bool, in catalog: CatalogSnapshot<T>) -> T? {
        if sameProvider, let id, let hit = catalog.byID[id] { return hit }
        let wanted = key(name)
        return wanted.isEmpty ? nil : catalog.items.first { key($0.name) == wanted }
    }
}
