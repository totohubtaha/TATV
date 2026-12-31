import Foundation
import Observation
import UserNotifications

/// Notifications shortly before a programme starts. Tapping one opens the channel.
@MainActor @Observable
final class Reminders: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Reminders()
    static let lead: TimeInterval = 5 * 60
    private(set) var scheduled = Set<String>()
    private(set) var denied = false
    /// Set when a reminder was tapped; the interface plays it and clears it.
    var opened: PlayItem?

    override private init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
        Task { await reload() }
    }
    static func id(_ entry: EPGEntry, _ channel: Channel) -> String { "epg-\(channel.id)-\(Int(entry.start.timeIntervalSince1970))" }
    func reload() async { scheduled = Set(await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier)) }

    func toggle(_ entry: EPGEntry, _ channel: Channel) async {
        let center = UNUserNotificationCenter.current(), id = Self.id(entry, channel)
        if scheduled.contains(id) {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            scheduled.remove(id)
            return
        }
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { denied = true; return }
        denied = false
        let content = UNMutableNotificationContent()
        content.title = entry.title
        let soon = entry.start.timeIntervalSinceNow > Self.lead + 5
        content.body = soon ? L("يبدأ بعد 5 دقائق على \(channel.name)", "Starts in 5 minutes on \(channel.name)") : L("يبدأ الآن على \(channel.name)", "Starting now on \(channel.name)")
        content.sound = .default
        var item = channel.playItem
        item.artwork = nil
        if let data = try? JSONEncoder().encode(item) { content.userInfo = ["item": data.base64EncodedString()] }
        let wait = max(soon ? entry.start.timeIntervalSinceNow - Self.lead : entry.start.timeIntervalSinceNow, 1)
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
            scheduled.insert(id)
        } catch {}
    }

    static func id(_ match: Match) -> String { "match-\(match.id)" }
    /// Ten minutes before kick-off.
    func toggle(_ match: Match) async {
        let center = UNUserNotificationCenter.current(), id = Self.id(match)
        if scheduled.contains(id) {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            scheduled.remove(id)
            return
        }
        guard match.date > .now, (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { denied = match.date > .now; return }
        denied = false
        let arabic = AppLanguage.current == .arabic, soon = match.date.timeIntervalSinceNow > 605
        let content = UNMutableNotificationContent()
        content.title = "\(match.home.title(arabic: arabic)) × \(match.away.title(arabic: arabic))"
        content.body = soon ? L("تبدأ المباراة بعد 10 دقائق", "Kick-off in 10 minutes") : L("تبدأ المباراة الآن", "Kicking off now")
        content.sound = .default
        let wait = max(match.date.timeIntervalSinceNow - (soon ? 600 : 0), 1)
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
            scheduled.insert(id)
        } catch {}
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let text = response.notification.request.content.userInfo["item"] as? String, let data = Data(base64Encoded: text),
              let item = try? JSONDecoder().decode(PlayItem.self, from: data) else { return }
        await MainActor.run { opened = item }
    }
}
