import SwiftUI
import WidgetKit

// The faces are shared with the app, which shows them on its widgets page.

enum WidgetTone {
    static func color(_ parts: [Double]) -> Color { parts.count == 3 ? Color(red: parts[0], green: parts[1], blue: parts[2]) : .cyan }
}

struct WidgetGround: View {
    let accent: Color
    var body: some View {
        ZStack {
            Color(red: 0.03, green: 0.035, blue: 0.05)
            LinearGradient(colors: [accent.opacity(0.42), accent.opacity(0.08), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

struct TileImage: View {
    let data: Data?
    var fit = false
    var symbol = "film"
    var body: some View {
        if let data, let image = UIImage(data: data) {
            picture(image).aspectRatio(contentMode: fit ? .fit : .fill)
        } else {
            ZStack { Color.white.opacity(0.1); Image(systemName: symbol).font(.title3).foregroundStyle(.white.opacity(0.5)) }
        }
    }
    /// Posters keep their colours when the Home Screen is tinted or clear.
    private func picture(_ image: UIImage) -> some View {
        Group {
            if #available(iOS 18.0, *) { Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor) } else { Image(uiImage: image).resizable() }
        }
    }
}

private struct Bar: View {
    let value: Double
    let accent: Color
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.28))
                Capsule().fill(accent).frame(width: geo.size.width * min(max(value, 0), 1)).widgetAccentable()
            }
        }
        .frame(height: 4)
    }
}

private struct Hint: View {
    let symbol: String
    let text: String
    let accent: Color
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.title).foregroundStyle(accent).widgetAccentable()
            Text(text).font(.footnote.weight(.semibold)).multilineTextAlignment(.center).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct WatchingFace: View {
    let board: WidgetBoard
    let family: WidgetFamily
    var body: some View {
        let accent = WidgetTone.color(board.accent)
        if board.watching.isEmpty {
            Hint(symbol: "play.circle.fill", text: L("ابدأ فيلمًا في TA TV ويظهر هنا", "Start a film in TA TV and it shows here"), accent: accent)
        } else if family == .systemSmall, let tile = board.watching.first {
            VStack(alignment: .leading, spacing: 6) {
                Spacer(minLength: 0)
                Text(tile.title).font(.headline).lineLimit(2).shadow(radius: 4)
                Bar(value: tile.progress ?? 0, accent: accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let rows = family == .systemLarge ? 2 : 1
            VStack(alignment: .leading, spacing: 8) {
                Label(L("تابع المشاهدة", "Continue watching"), systemImage: "play.fill").font(.caption.weight(.bold)).foregroundStyle(accent).widgetAccentable()
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: 10) {
                        ForEach(0..<4, id: \.self) { column in
                            let index = row * 4 + column
                            if board.watching.indices.contains(index) { poster(board.watching[index], accent) } else { Color.clear }
                        }
                    }
                }
            }
        }
    }
    private func poster(_ tile: WidgetBoard.Tile, _ accent: Color) -> some View {
        Link(destination: tile.url) {
            Color.clear.overlay { TileImage(data: tile.image) }
                .overlay(alignment: .bottom) { Bar(value: tile.progress ?? 0, accent: accent).padding(6) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .accessibilityLabel(tile.title)
    }
}

struct ChannelsFace: View {
    let board: WidgetBoard
    let family: WidgetFamily
    var body: some View {
        let accent = WidgetTone.color(board.accent), rows = family == .systemLarge ? 3 : 1
        if board.channels.isEmpty {
            Hint(symbol: "heart.fill", text: L("أضف قنواتك للمفضلة وتظهر هنا", "Favourite some channels and they show here"), accent: accent)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Label(L("قنواتك", "Your channels"), systemImage: "tv.fill").font(.caption.weight(.bold)).foregroundStyle(accent).widgetAccentable()
                ForEach(0..<rows, id: \.self) { row in
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(0..<4, id: \.self) { column in
                            let index = row * 4 + column
                            if board.channels.indices.contains(index) { cell(board.channels[index]) } else { Color.clear }
                        }
                    }
                }
            }
        }
    }
    private func cell(_ tile: WidgetBoard.Tile) -> some View {
        Link(destination: tile.url) {
            VStack(spacing: 5) {
                Color.white.opacity(0.1).overlay { TileImage(data: tile.image, fit: true, symbol: "tv").padding(tile.image == nil ? 0 : 7) }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(tile.title).font(.caption2.weight(.medium)).lineLimit(1)
            }
        }
    }
}

extension HomePage {
    var title: String {
        switch self {
        case .bein: "beIN"
        case .osn: "OSN"
        case .sky: "Sky"
        case .night: L("سهرة", "Tonight")
        case .mine: L("قنواتي", "Mine")
        case .recap: L("ملخصي", "Recap")
        case .multi: L("4 شاشات", "4 screens")
        }
    }
    var symbol: String {
        switch self {
        case .bein: "sportscourt.fill"
        case .osn: "popcorn.fill"
        case .sky: "soccerball"
        case .night: "moon.stars.fill"
        case .mine: "infinity"
        case .recap: "trophy.fill"
        case .multi: "rectangle.split.2x2.fill"
        }
    }
}

/// Works on every install, because it needs nothing from the app.
struct ShortcutsFace: View {
    let board: WidgetBoard
    var body: some View {
        let accent = WidgetTone.color(board.accent)
        VStack(spacing: 10) {
            ForEach([[HomePage.bein, .osn, .sky, .multi], [.night, .mine, .recap]], id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(row) { page in button(page.title, page.symbol, .page(page), accent) }
                    if row.count < 4 { button(L("بحث", "Search"), "magnifyingglass", .search, accent) }
                }
            }
        }
    }
    private func button(_ title: String, _ symbol: String, _ link: AppLink, _ accent: Color) -> some View {
        Link(destination: link.url) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(accent).widgetAccentable().frame(height: 22)
                Text(title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

struct StreakFace: View {
    let board: WidgetBoard
    let family: WidgetFamily
    var now = Date()
    var body: some View {
        let accent = WidgetTone.color(board.accent), watched = Set(board.days)
        let stats = WatchStats(days: Dictionary(uniqueKeysWithValues: watched.map { ($0, 60) }))
        let streak = stats.streak(now: now)
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) { Image(systemName: "flame.fill").font(.caption).widgetAccentable(); Text(verbatim: "\(streak)").font(.title3.weight(.bold)) }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 4) {
                Label(L("\(streak) أيام متتالية", "\(streak)-day streak"), systemImage: "flame.fill").font(.headline).widgetAccentable()
                week(stats, .primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "flame.fill").font(.title2).foregroundStyle(.orange).widgetAccentable()
                Spacer(minLength: 0)
                Text(verbatim: "\(streak)").font(.system(size: 44, weight: .black, design: .rounded)).minimumScaleFactor(0.6)
                Text(L("أيام متتالية", "days in a row")).font(.caption).foregroundStyle(.white.opacity(0.7))
                week(stats, accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func week(_ stats: WatchStats, _ color: Color) -> some View {
        HStack(spacing: 5) { ForEach(stats.week(ending: now), id: \.date) { day in Circle().fill(color.opacity(day.watched ? 1 : 0.22)).frame(width: 9, height: 9) } }.accessibilityHidden(true)
    }
}
