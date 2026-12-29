// A second person for the automated test. Joins the same room over the real relays, outside the app.
import Foundation

let role = CommandLine.arguments[1], code = CommandLine.arguments[2], seconds = Double(CommandLine.arguments[3])!
let cipher = RoomCipher(code: code)
let link = RoomLink(cipher: cipher)
var ready = false, gotChat = false, gotState = false, said = false
@MainActor func send(_ kind: RoomMessage.Kind, _ text: String? = nil, _ state: RoomState? = nil) {
    link.send(RoomMessage(from: "friend-\(role)", name: "سارة", kind: kind, text: text, state: state))
}
link.onReady = { up in ready = up; print("FRIEND relays ready:", link.online.map { $0.host()! }); if up { send(.hello) } }
link.onMessage = { m in
    if m.kind == .chat { gotChat = true; print("FRIEND chat:", m.text ?? "") }
    if m.kind == .state, let s = m.state, s.item != nil, s.playing { if !gotState { print("FRIEND sees:", s.item!.title, Int(s.position)) }; gotState = true }
}
link.start()
let begin = Date()
var movie = PlayItem(kind: .movie, streamID: 501, title: "ليل الكريستال", ext: "mkv"), startedAt: Date?
while Date().timeIntervalSince(begin) < seconds {
    try? await Task.sleep(for: .seconds(1))
    guard ready else { continue }
    send(.here)
    if role == "host" {
        // Play from 0:05, then pause at 0:15 and stay there.
        if startedAt == nil { startedAt = .now }
        let at = min(5 + Date().timeIntervalSince(startedAt!), 15)
        send(.state, nil, RoomState(item: movie, provider: cipher.fingerprint("127.0.0.1"), playing: at < 15, loading: false, position: at, rate: 1))
    }
    if gotChat, !said { said = true; send(.chat, "هلا والله! يلا نبدأ 😍"); send(.reaction, "🔥") }
    if said, role == "guest" { send(.reaction, ["❤️", "😂", "🔥"].randomElement()!) }
}
let ok = gotChat && (role == "host" || gotState)
print(ok ? "PASS friend as \(role)" : "FAIL friend as \(role) chat=\(gotChat) state=\(gotState) ready=\(ready)")
link.stop(); try? await Task.sleep(for: .seconds(1)); exit(ok ? 0 : 1)
