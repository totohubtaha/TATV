import Foundation
import Observation
import UIKit

/// Watching together: the host's playback is repeated on everyone else's device, each from their own subscription.
@MainActor @Observable
final class WatchRoom {
    struct Member: Identifiable, Equatable { let id: String; var name: String; var seen: Date }
    struct Line: Identifiable, Equatable { let id: String; let from: String; let name: String; let text: String; var notice = false }
    struct Reaction: Identifiable, Equatable { let id = UUID(); let emoji: String; let lane: Double }
    static let limit = 8
    static let emojis = ["❤️", "😂", "🔥", "😮", "👏", "😢"]

    private(set) var code: String?
    private(set) var isHost = false
    private(set) var connected = false
    private(set) var joined = false
    private(set) var members: [Member] = []
    private(set) var lines: [Line] = []
    private(set) var reactions: [Reaction] = []
    private(set) var unread = 0
    /// Why this member is not seeing the video, or why the room closed.
    private(set) var note: String?
    var chatOpen = false { didSet { if chatOpen { unread = 0 } } }
    var name = UserDefaults.standard.string(forKey: "roomName") ?? "" { didSet { UserDefaults.standard.set(name, forKey: "roomName") } }

    var active: Bool { code != nil }
    let me: String

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private weak var player: PlayerSession?
    @ObservationIgnored private var link: RoomLink?
    @ObservationIgnored private var cipher: RoomCipher?
    @ObservationIgnored private var hostID: String?
    @ObservationIgnored private var removed = Set<String>()
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var lastSent: (state: RoomState, at: Date)?
    @ObservationIgnored private var matching: Task<Void, Never>?
    /// The host's item that was last looked up here, so a miss is not repeated every few seconds.
    @ObservationIgnored private var handled: String?
    @ObservationIgnored private var lastSeek = Date.distantPast
    @ObservationIgnored private var startedAt = Date.now

    init() {
        let d = UserDefaults.standard
        me = d.string(forKey: "roomMember") ?? UUID().uuidString
        d.set(me, forKey: "roomMember")
    }

    func attach(app: AppModel, player: PlayerSession) { self.app = app; self.player = player }

    // MARK: Joining and leaving

    func create(code: String = RoomCode.random()) { open(code, host: true) }
    @discardableResult
    func join(_ text: String) -> Bool {
        guard let code = RoomCode.clean(text) else { note = L("الكود غير صحيح. يتكون من 12 حرفًا ورقمًا.", "That code isn't right. It has 12 letters and numbers."); return false }
        open(code, host: false)
        return true
    }

    private func open(_ code: String, host: Bool) {
        leave()
        note = nil
        if name.trimmingCharacters(in: .whitespaces).isEmpty { name = L("ضيف", "Guest") + " \(Int.random(in: 10...99))" }
        self.code = code
        isHost = host
        joined = host
        startedAt = .now
        members = [Member(id: me, name: name, seen: .distantFuture)]
        lines = []
        unread = 0
        player?.followsHost = !host
        Task {
            let cipher = await Task.detached(priority: .userInitiated) { RoomCipher(code: code) }.value
            guard self.code == code, link == nil else { return }
            let link = RoomLink(cipher: cipher)
            self.cipher = cipher
            self.link = link
            link.onMessage = { [weak self] in self?.receive($0) }
            link.onReady = { [weak self] ready in
                self?.connected = ready
                if ready { self?.send(.hello); self?.lastSent = nil }
            }
            link.start()
        }
        ticker = Task { [weak self] in
            var beat = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                beat += 1
                if self.isHost { self.broadcastIfNeeded() }
                if beat % 20 == 0 { self.send(.here) }
                if beat % 10 == 0 { self.expire() }
            }
        }
    }

    func leave() {
        guard code != nil else { return }
        send(isHost ? .ended : .bye)
        close()
    }
    private func close(because reason: String? = nil) {
        link?.stop()
        link = nil
        cipher = nil
        ticker?.cancel()
        matching?.cancel()
        code = nil
        hostID = nil
        handled = nil
        lastSent = nil
        removed = []
        members = []
        reactions = []
        connected = false
        joined = false
        isHost = false
        chatOpen = false
        player?.followsHost = false
        note = reason
    }

    // MARK: Sending

    private func send(_ kind: RoomMessage.Kind, text: String? = nil, target: String? = nil, state: RoomState? = nil) {
        link?.send(RoomMessage(from: me, name: String(name.prefix(24)), kind: kind, text: text, target: target, state: state))
    }
    func say(_ text: String) {
        let clean = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        guard !clean.isEmpty else { return }
        send(.chat, text: clean)
        add(Line(id: UUID().uuidString, from: me, name: name, text: clean))
    }
    func react(_ emoji: String) { send(.reaction, text: emoji); float(emoji) }
    func remove(_ member: Member) {
        guard isHost else { return }
        removed.insert(member.id)
        send(.remove, target: member.id)
        members.removeAll { $0.id == member.id }
        notice(L("تم إخراج \(member.name)", "\(member.name) was removed"))
    }

    private func broadcastIfNeeded() {
        guard connected, let player, let cipher else { return }
        var item = player.item
        // Artwork links can carry a provider's address, and members use their own copy anyway.
        item?.artwork = nil
        let state = RoomState(item: item, provider: cipher.fingerprint(app?.current.map { Self.provider($0) } ?? ""), playing: player.isPlaying || player.phase == .loading,
                              loading: player.phase == .loading, position: player.position, rate: player.rate)
        if let last = lastSent {
            let elapsed = Date().timeIntervalSince(last.at)
            let expected = last.state.position + (last.state.playing && !last.state.loading ? elapsed * Double(last.state.rate) : 0)
            let jumped = item?.isLive == false && abs(expected - state.position) > 1.5
            let same = last.state.item?.id == state.item?.id && last.state.playing == state.playing && last.state.loading == state.loading && last.state.rate == state.rate
            if same, !jumped, elapsed < 4 { return }
        }
        lastSent = (state, .now)
        send(.state, state: state)
    }
    private static func provider(_ account: Account) -> String {
        guard let url = URL(string: account.base) else { return account.base }
        return (url.host() ?? "").lowercased()
    }

    // MARK: Receiving

    private func receive(_ m: RoomMessage) {
        guard m.from != me, !removed.contains(m.from) else { return }
        let sender = String(m.name.prefix(24))
        switch m.kind {
        case .remove:
            if m.from == hostID, let target = m.target {
                if target == me { close(because: L("أخرجك صاحب الغرفة.", "The host removed you from the room.")); return }
                removed.insert(target)
                members.removeAll { $0.id == target }
            }
            return
        case .full:
            if m.target == me, !joined { close(because: L("الغرفة ممتلئة (\(Self.limit) أشخاص).", "This room is full (\(Self.limit) people).")) }
            return
        case .bye:
            if members.contains(where: { $0.id == m.from }) { members.removeAll { $0.id == m.from }; notice(L("غادر \(sender)", "\(sender) left")) }
            return
        case .ended:
            if m.from == hostID { close(because: L("أنهى صاحب الغرفة المشاهدة.", "The host ended the room.")) }
            return
        default: break
        }
        guard greet(m.from, sender) else { return }
        switch m.kind {
        case .hello:
            send(.here)
            lastSent = nil
        case .chat:
            if let text = m.text { add(Line(id: m.id, from: m.from, name: sender, text: String(text.prefix(500)))) }
        case .reaction:
            if let emoji = m.text, Self.emojis.contains(emoji) { float(emoji) }
        case .state:
            guard !isHost, let state = m.state else { return }
            if hostID == nil { hostID = m.from; joined = true }
            if hostID == m.from { follow(state) }
        default: break
        }
    }

    private func greet(_ id: String, _ name: String) -> Bool {
        if let i = members.firstIndex(where: { $0.id == id }) {
            members[i].seen = .now
            members[i].name = name
            return true
        }
        if members.count >= Self.limit {
            if isHost { send(.full, target: id) }
            return false
        }
        members.append(Member(id: id, name: name, seen: .now))
        notice(L("انضم \(name)", "\(name) joined"))
        return true
    }
    private func expire() {
        guard connected else {
            // Time spent offline must not count against the others.
            for i in members.indices where members[i].id != me { members[i].seen = .now }
            return
        }
        let gone = members.filter { Date().timeIntervalSince($0.seen) > 40 }
        for member in gone {
            members.removeAll { $0.id == member.id }
            notice(L("انقطع \(member.name)", "\(member.name) disconnected"))
        }
        if !isHost, !joined, note == nil, Date().timeIntervalSince(startedAt) > 15 {
            note = L("ما لقينا صاحب الغرفة. تأكد من الكود وأن الغرفة مفتوحة عنده.", "The host isn't here. Check the code and that their room is open.")
        }
        if joined, !isHost, let hostID, !members.contains(where: { $0.id == hostID }) {
            close(because: L("انقطع صاحب الغرفة.", "The host disconnected."))
        }
    }

    private func add(_ line: Line) {
        lines.append(line)
        if lines.count > 300 { lines.removeFirst(100) }
        if !chatOpen, !line.notice, line.from != me { unread += 1 }
    }
    private func notice(_ text: String) { add(Line(id: UUID().uuidString, from: "", name: "", text: text, notice: true)) }
    private func float(_ emoji: String) {
        guard reactions.count < 24 else { return }
        let reaction = Reaction(emoji: emoji, lane: .random(in: 0.1...0.9))
        reactions.append(reaction)
        Task { try? await Task.sleep(for: .seconds(2.6)); reactions.removeAll { $0.id == reaction.id } }
    }

    // MARK: Following the host

    private func follow(_ state: RoomState) {
        guard let player else { return }
        guard let item = state.item else {
            handled = nil
            matching?.cancel()
            note = L("صاحب الغرفة يختار شيئًا للمشاهدة…", "The host is choosing something to watch…")
            if player.isPlaying { player.pause() }
            return
        }
        if handled != item.id {
            handled = item.id
            note = nil
            matching?.cancel()
            matching = Task { [weak self] in
                guard let self, let app = self.app else { return }
                // Lists may still be loading right after launch.
                for _ in 0..<40 where [app.live.state, app.movies.state, app.shows.state].contains(where: { $0 == .loading || $0 == .idle }) {
                    try? await Task.sleep(for: .milliseconds(500))
                    if Task.isCancelled { return }
                }
                let same = state.provider == self.cipher?.fingerprint(app.current.map { Self.provider($0) } ?? "")
                let mine = await self.match(item, same: same, app: app)
                if Task.isCancelled { return }
                if let mine {
                    player.play(mine, app: app, startAt: item.isLive ? 0 : state.position)
                } else {
                    player.close()
                    self.note = L("«\(item.title)» غير موجود في اشتراكك. تقدر تكمل بالشات.", "“\(item.title)” isn't in your subscription. You can still chat.")
                }
            }
            return
        }
        guard player.item != nil, player.phase != .loading, player.phase != .failed, !player.interrupted, !player.settling else { return }
        if state.loading { return }
        if player.rate != state.rate { player.setRate(state.rate) }
        if !item.isLive, player.duration > 0, abs(player.position - state.position) > (state.playing ? 2 : 2.5), Date().timeIntervalSince(lastSeek) > 5 {
            lastSeek = .now
            #if DEBUG
            NSLog("TEST room jump from=%.1f to=%.1f hostPlaying=%d", player.position, state.position, state.playing ? 1 : 0)
            #endif
            player.seek(to: state.position + (state.playing ? 0.4 : 0))
        }
        if state.playing, player.phase == .paused || player.phase == .ended && state.position < player.duration - 5 { player.resume() }
        // A guest who joins while the host is paused still needs a first picture.
        if !state.playing, player.isPlaying, player.hasPicture { player.pause() }
    }

    private func match(_ item: PlayItem, same: Bool, app: AppModel) async -> PlayItem? {
        switch item.kind {
        case .live: return RoomMatch.find(item.title, id: item.streamID, sameProvider: same, in: app.live.snapshot)?.playItem
        case .movie: return RoomMatch.find(item.title, id: item.streamID, sameProvider: same, in: app.movies.snapshot)?.playItem(ext: same ? item.ext : nil)
        case .episode:
            if same { return item }
            guard let season = item.season, let number = item.number, let client = app.client,
                  let show = RoomMatch.find(item.title, id: item.showID, sameProvider: false, in: app.shows.snapshot),
                  let info = try? await client.showInfo(show.id),
                  let episode = info.seasons.first(where: { $0.id == season })?.episodes.first(where: { $0.number == number }) else { return nil }
            return show.playItem(episode)
        case .catchup: return same ? item : nil
        }
    }
}
