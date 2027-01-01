import LocalAuthentication
import Observation
import SwiftUI

/// Face ID, Touch ID or the device passcode in front of the app and of the hidden-sections screen.
@MainActor @Observable
final class AppLock {
    private(set) var locked: Bool
    private(set) var asking = false
    var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "appLock") } }

    init() {
        let on = UserDefaults.standard.bool(forKey: "appLock")
        enabled = on
        locked = on
    }
    static var available: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }
    static func confirm(_ reason: String) async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
    func lock() { if enabled { locked = true } }
    func unlock() async {
        guard locked, !asking else { return }
        // With no passcode on the device there is nothing to check against, and the owner must not be shut out.
        guard Self.available else { locked = false; return }
        asking = true
        if await Self.confirm(L("افتح \(Brand.name)", "Unlock \(Brand.name)")) { locked = false }
        asking = false
    }
}

struct LockScreen: View {
    @Environment(AppLock.self) private var lock
    var body: some View {
        VStack(spacing: 26) {
            Image("Mark").resizable().scaledToFit().frame(height: 150).shadow(color: TA.indigo, radius: 40).accessibilityHidden(true)
            Text(L("التطبيق مقفل", "\(Brand.name) is locked")).font(.ta(.title2, .bold))
            Button { Task { await lock.unlock() } } label: { PrimaryLabel(title: L("فتح", "Unlock"), icon: "lock.open.fill") }.buttonStyle(.plain).frame(maxWidth: 260)
        }
        .foregroundStyle(TA.text).frame(maxWidth: .infinity, maxHeight: .infinity).screenBackground()
        .environment(\.layoutDirection, AppLanguage.current == .arabic ? .rightToLeft : .leftToRight)
    }
}

/// Covers everything, including sheets, while the app is locked.
@MainActor
enum LockWindow {
    private static var window: UIWindow?
    static func show(_ lock: AppLock) {
        guard lock.locked else { window?.isHidden = true; window = nil; return }
        guard window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let cover = UIWindow(windowScene: scene)
        cover.windowLevel = .alert + 1
        cover.rootViewController = UIHostingController(rootView: LockScreen().environment(lock).tint(TA.accent).preferredColorScheme(.dark))
        cover.isHidden = false
        window = cover
    }
}
