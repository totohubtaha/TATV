import SwiftUI

/// The active theme's colours. Views that read them redraw when the theme changes.
enum TA {
    private static var theme: Theme { ThemeStore.shared.current }
    static var ground: Color { theme.ground }
    static let raised = Color(red: 17 / 255, green: 19 / 255, blue: 24 / 255)
    static var accent: Color { theme.accent }
    static var accentInk: Color { theme.ink }
    static var indigo: Color { theme.glow }
    static var second: Color { theme.second }
    static let text = Color(red: 244 / 255, green: 244 / 255, blue: 246 / 255)
    static let muted = Color(red: 156 / 255, green: 156 / 255, blue: 157 / 255)
    /// Rows on a glass sheet: a light veil, because glass on top of glass turns muddy.
    static let row = Color.white.opacity(0.07)
    static let line = Color.white.opacity(0.08)
    static let live = Color(red: 1, green: 97 / 255, blue: 97 / 255)
    static let star = Color(red: 1, green: 197 / 255, blue: 51 / 255)
}

/// Real Liquid Glass on iOS 26 and later, and a matching material on earlier versions.
extension View {
    @ViewBuilder
    func glass<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false, clear: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect((clear ? Glass.clear : Glass.regular).tint(tint).interactive(interactive), in: shape)
        } else {
            background((tint ?? .clear).opacity(0.75), in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
        }
    }
    @ViewBuilder
    func minimizingTabBar() -> some View {
        if #available(iOS 26.0, *) { tabBarMinimizeBehavior(.onScrollDown) } else { self }
    }
    func screenBackground() -> some View { background { Backdrop() } }
    func glassCard(_ radius: CGFloat = 22, tint: Color? = nil, interactive: Bool = false) -> some View {
        glass(RoundedRectangle(cornerRadius: radius, style: .continuous), tint: tint, interactive: interactive)
    }
    /// A sheet shorter than the screen is drawn by the system in Liquid Glass on iOS 26, as long as nothing covers its background.
    @ViewBuilder
    func glassSheet() -> some View {
        let sheet = presentationDetents([.fraction(0.9), .large]).presentationDragIndicator(.visible).readingDirection()
        if #available(iOS 26.0, *) { sheet } else { sheet.presentationBackground(.ultraThinMaterial) }
    }
    /// Sheets don't reliably take the direction from the view that opened them.
    func readingDirection() -> some View { environment(\.layoutDirection, AppLanguage.current == .arabic ? .rightToLeft : .leftToRight) }
    func glassForm() -> some View { scrollContentBackground(.hidden) }
}

/// Lets neighbouring glass shapes blend together on iOS 26.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        if #available(iOS 26.0, *) { GlassEffectContainer(spacing: spacing) { content } } else { content }
    }
}

struct Backdrop: View {
    var body: some View {
        ZStack(alignment: .top) {
            TA.ground
            if ThemeStore.shared.current.id != "dark" {
            Image("Crystal")
                .resizable()
                .scaledToFill()
                .saturation(ThemeStore.shared.current.id == "crystal" ? 1 : 0)
                .colorMultiply(ThemeStore.shared.current.id == "crystal" ? .white : TA.indigo)
                .brightness(ThemeStore.shared.current.id == "crystal" ? 0 : 0.08)
                .frame(height: 420)
                .frame(maxWidth: .infinity)
                .clipped()
                .opacity(0.5)
                .mask(LinearGradient(colors: [.black, .black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom))
            }
            RadialGradient(colors: [TA.second.opacity(0.28), .clear], center: .topTrailing, startRadius: 0, endRadius: 420).frame(height: 420)
            // Light low on the page gives the glass there something to bend.
            RadialGradient(colors: [TA.indigo.opacity(0.4), .clear], center: .bottomLeading, startRadius: 0, endRadius: 460)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

struct PrimaryLabel: View {
    let title: String
    let icon: String
    var busy = false
    var body: some View {
        HStack(spacing: 8) {
            if busy { ProgressView().tint(TA.accentInk) } else { Image(systemName: icon) }
            Text(title)
        }
        .font(.ta(.headline))
        .foregroundStyle(TA.accentInk)
        .frame(maxWidth: .infinity, minHeight: 52)
        .glass(Capsule(), tint: TA.accent, interactive: true)
        .contentShape(Capsule())
    }
}

struct SectionTitle: View {
    let title: String
    /// Where the title leads, if it opens the full list.
    var route: ShelfRoute?
    var body: some View {
        Group {
            if let route {
                NavigationLink(value: route) {
                    HStack(spacing: 6) { Text(title); Image(systemName: "chevron.forward").font(.ta(.footnote, .bold)).foregroundStyle(TA.muted) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else { Text(title) }
        }
            .font(.ta(.title3, .bold)).foregroundStyle(TA.text).lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .accessibilityAddTraits(.isHeader)
    }
}

struct FormHead: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View { Text(title).font(.ta(.subheadline, .semibold)).foregroundStyle(TA.muted) }
}

struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.ta(.subheadline, .medium)).lineLimit(1)
                .foregroundStyle(selected ? TA.accentInk : TA.text)
                .padding(.horizontal, 15).frame(minHeight: 40)
                .glass(Capsule(), tint: selected ? TA.accent : nil, interactive: true)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct EmptyNote: View {
    let icon: String
    let title: String
    var text: String = ""
    var action: (title: String, run: () -> Void)?
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 38, weight: .light)).foregroundStyle(TA.accent)
            Text(title).font(.ta(.headline)).foregroundStyle(TA.text)
            if !text.isEmpty { Text(text).font(.ta(.subheadline)).foregroundStyle(TA.muted) }
            if let action {
                Button(action.title, action: action.run).font(.ta(.subheadline, .semibold)).foregroundStyle(TA.text)
                    .padding(.horizontal, 20).frame(minHeight: 44).glass(Capsule(), interactive: true).buttonStyle(.plain)
            }
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}
