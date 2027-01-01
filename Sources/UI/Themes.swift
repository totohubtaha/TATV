import CoreMotion
import Observation
import SwiftUI

struct Theme: Identifiable, Equatable {
    let id: String
    let arabic: String
    let english: String
    let accent: Color
    /// Text on top of the accent.
    let ink: Color
    let glow: Color
    let second: Color
    let ground: Color
    var name: String { L(arabic, english) }

    private init(_ id: String, _ ar: String, _ en: String, _ accent: UInt32, _ ink: UInt32, _ glow: UInt32, _ second: UInt32, _ ground: UInt32) {
        func c(_ hex: UInt32) -> Color { Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
        (self.id, arabic, english) = (id, ar, en)
        (self.accent, self.ink, self.glow, self.second, self.ground) = (c(accent), c(ink), c(glow), c(second), c(ground))
    }

    #if CINEMA
    private static let first = Theme("dark", "سينما", "Cinema", 0xFF2E63, 0xFFFFFF, 0x24181D, 0x1A1216, 0x000000)
    #else
    private static let first = Theme("dark", "داكن", "Dark", 0x00B9F9, 0x0B2A4A, 0x2B3452, 0x1A2438, 0x050506)
    #endif
    static let all = [
        first,
        Theme("crystal", "كريستال TA", "TA Crystal", 0x00B9F9, 0x0B2A4A, 0x4A4EA8, 0x8C6BC8, 0x07080A),
        Theme("cinema", "أحمر", "Red", 0xE5383B, 0xFFFFFF, 0x7A1420, 0x2B0A0E, 0x080707),
        Theme("violet", "بنفسج الليل", "Night Violet", 0xB388FF, 0x24104A, 0x5A2FB0, 0xC2409A, 0x09070E),
        Theme("emerald", "زمرد", "Emerald", 0x34D399, 0x05301F, 0x0F6B4F, 0x1C7A95, 0x060A08),
        Theme("sunset", "غروب", "Sunset", 0xFF8A4C, 0x40160A, 0xA83A5A, 0xE0A03C, 0x0B0708),
        Theme("gold", "ذهب", "Gold", 0xE8C36A, 0x33260A, 0x6B5320, 0x3A2A12, 0x090806),
        Theme("rose", "وردي", "Rose", 0xFF7EB6, 0x47102B, 0x9A2F6A, 0x6A3FB0, 0x0B070A),
        Theme("ocean", "محيط", "Ocean", 0x4FD1E8, 0x06303A, 0x0E4F8A, 0x127A7A, 0x05080C),
        Theme("aurora", "شفق", "Aurora", 0xA3F07A, 0x173A0C, 0x1E8A6A, 0x6A3FD0, 0x06090A),
        Theme("mono", "أبيض وأسود", "Mono", 0xF4F4F6, 0x111113, 0x4A4C52, 0x2A2B30, 0x060607),
    ]
}

@Observable
final class ThemeStore {
    static let shared = ThemeStore()
    var current: Theme { didSet { UserDefaults.standard.set(current.id, forKey: "theme") } }
    var depth: Bool { didSet { UserDefaults.standard.set(depth, forKey: "depth") } }
    private init() {
        let id = UserDefaults.standard.string(forKey: "theme")
        current = Theme.all.first { $0.id == id } ?? Theme.all[0]
        depth = UserDefaults.standard.object(forKey: "depth") as? Bool ?? true
    }
}

/// Smoothed device tilt, from -1 to 1. Runs only while something on screen uses it.
@MainActor @Observable
final class Tilt {
    static let shared = Tilt()
    private(set) var x = 0.0
    private(set) var y = 0.0
    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var rest: (Double, Double)?

    func begin() {
        users += 1
        guard users == 1, manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1 / 30
        rest = nil
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let gx = motion.gravity.x, gy = motion.gravity.y
            MainActor.assumeIsolated { self?.update(gx, gy) }
        }
    }
    func end() {
        users = max(0, users - 1)
        if users == 0 { manager.stopDeviceMotionUpdates(); x = 0; y = 0 }
    }
    private func update(_ gx: Double, _ gy: Double) {
        // However the phone is being held slowly becomes the neutral position.
        let r = rest ?? (gx, gy)
        rest = (r.0 + (gx - r.0) * 0.02, r.1 + (gy - r.1) * 0.02)
        let nx = x + (min(max((gx - r.0) * 2.4, -1), 1) - x) * 0.2, ny = y + (min(max((gy - r.1) * 2.4, -1), 1) - y) * 0.2
        if abs(nx - x) > 0.002 || abs(ny - y) > 0.002 { x = nx; y = ny }
    }
}

/// Stacks a picture, a sheen and the text at different depths, and turns the whole card as the device tilts.
struct DepthCard<Front: View>: View {
    let link: String?
    var radius: CGFloat = 30
    var maxPixel = 1100
    @ViewBuilder var front: Front
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let on = ThemeStore.shared.depth && !still
        let x = on ? Tilt.shared.x : 0, y = on ? Tilt.shared.y : 0
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Color.clear
            .overlay { RemoteImage(link: link, maxPixel: maxPixel).scaleEffect(1.1).offset(x: x * -14, y: y * 12) }
            .overlay { LinearGradient(stops: [.init(color: .clear, location: 0.42), .init(color: TA.ground.opacity(0.95), location: 1)], startPoint: .top, endPoint: .bottom) }
            .overlay { LinearGradient(colors: [.white.opacity(0.22), .clear, .clear], startPoint: UnitPoint(x: 0.1 + x * 0.6, y: 0), endPoint: UnitPoint(x: 0.9 + x * 0.6, y: 1)).blendMode(.plusLighter) }
            .overlay(alignment: .bottom) { front.offset(x: x * 9, y: y * -7) }
            .clipShape(shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.4), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .rotation3DEffect(.degrees(x * 11), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .rotation3DEffect(.degrees(y * 9), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .shadow(color: .black.opacity(0.55), radius: 22, x: x * -12, y: 16 + y * 10)
            .onAppear { Tilt.shared.begin() }
            .onDisappear { Tilt.shared.end() }
    }
}

extension View {
    /// Cards turn away in perspective as they reach the edge of a horizontal row.
    func rowDepth(_ strength: Double = 1) -> some View { modifier(RowDepth(strength: strength)) }
    /// Grid rows tip back as they leave the screen.
    func gridDepth() -> some View { modifier(GridDepth()) }
}
private struct RowDepth: ViewModifier {
    let strength: Double
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        let amount = ThemeStore.shared.depth && !still ? strength : 0
        let side: Double = AppLanguage.current == .arabic ? -1 : 1
        content.scrollTransition(.interactive, axis: .horizontal) { view, phase in
            view.scaleEffect(1 - abs(phase.value) * 0.1 * amount)
                .rotation3DEffect(.degrees(phase.value * -34 * side * amount), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                // Large cards turn far enough to leave the screen, so bring their neighbours back into view.
                .offset(x: strength > 1 ? phase.value * -46 * side * amount : 0)
        }
    }
}
private struct GridDepth: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        let amount: Double = ThemeStore.shared.depth && !still ? 1 : 0
        content.scrollTransition(.interactive, axis: .vertical) { view, phase in
            view.scaleEffect(1 - abs(phase.value) * 0.08 * amount)
                .rotation3DEffect(.degrees(phase.value * 28 * amount), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
        }
    }
}

/// A page background coloured by the poster it belongs to.
struct PosterGlow: View {
    let link: String?
    @State private var color: Color?
    var body: some View {
        ZStack {
            TA.ground
            LinearGradient(colors: [(color ?? TA.indigo).opacity(0.75), (color ?? TA.indigo).opacity(0.28), TA.ground], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.5), value: color)
        .task(id: link) {
            guard let link, let url = URL(string: link), let image = await ImageLoader.shared.image(url, maxPixel: 420) else { return }
            color = await Task.detached { image.mainColor }.value
        }
    }
}

extension UIImage {
    /// The average colour, made a little richer and dark enough for white text.
    var mainColor: Color? {
        guard let cgImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: h, saturation: min(s * 1.35, 0.85), brightness: min(max(b, 0.22), 0.5))
    }
}

struct ThemePicker: View {
    @Environment(AppModel.self) private var app
    private var store: ThemeStore { .shared }
    var body: some View {
        @Bindable var store = store
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                ForEach(Theme.all) { theme in
                    let on = theme == store.current
                    Button { withAnimation(.smooth(duration: 0.4)) { app.setTheme(theme) } } label: {
                        VStack(spacing: 9) {
                            ThemePreview(theme: theme).frame(height: 190)
                                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(on ? theme.accent : TA.line, lineWidth: on ? 3 : 1))
                                .overlay(alignment: .topTrailing) { if on { Image(systemName: "checkmark.circle.fill").font(.ta(.title2)).foregroundStyle(theme.ink, theme.accent).padding(10) } }
                            Text(theme.name).font(.ta(.subheadline, on ? .bold : .medium)).foregroundStyle(TA.text)
                        }
                    }
                    .buttonStyle(PressStyle()).gridDepth().accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(16)
            Toggle(isOn: $store.depth) {
                VStack(alignment: .leading) {
                    Text(L("تأثيرات 3D", "3D effects"))
                    Text(L("البطاقات تميل مع حركة الجهاز والتمرير.", "Cards tilt with the device and as you scroll.")).font(.ta(.caption)).foregroundStyle(TA.muted)
                }
            }
            .padding(16).glassCard().padding(.horizontal, 16).padding(.bottom, 30)
        }
        .foregroundStyle(TA.text).screenBackground()
        .navigationTitle(L("المظهر", "Appearance")).toolbarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: store.current)
    }
}

/// A miniature of the home screen in the theme's own colours.
private struct ThemePreview: View {
    let theme: Theme
    var body: some View {
        ZStack(alignment: .bottom) {
            theme.ground
            RadialGradient(colors: [theme.glow, .clear], center: .topLeading, startRadius: 0, endRadius: 170)
            RadialGradient(colors: [theme.second.opacity(0.8), .clear], center: .topTrailing, startRadius: 0, endRadius: 130)
            VStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 13, style: .continuous).fill(LinearGradient(colors: [theme.second, theme.glow], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .bottomLeading) { Capsule().fill(theme.accent).frame(width: 44, height: 13).padding(9) }
                HStack(spacing: 7) { ForEach(0..<4, id: \.self) { i in RoundedRectangle(cornerRadius: 7).fill(theme.glow.opacity(1 - Double(i) * 0.18)).frame(height: 50) } }
            }
            .padding(13)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityHidden(true)
    }
}
