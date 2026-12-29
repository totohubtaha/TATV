import ActivityKit
import SwiftUI
import WidgetKit

@main
struct TAWidgets: WidgetBundle {
    var body: some Widget {
        WatchingWidget()
        ChannelsWidget()
        ShortcutsWidget()
        StreakWidget()
        ProgramWidget()
    }
}

struct BoardEntry: TimelineEntry {
    let date: Date
    let board: WidgetBoard
}

struct BoardProvider: TimelineProvider {
    private func board() -> WidgetBoard {
        guard let saved = BoardStore.load() else { return WidgetBoard(arabic: AppLanguage.current == .arabic) }
        AppLanguage.current = saved.arabic ? .arabic : .english
        return saved
    }
    func placeholder(in context: Context) -> BoardEntry { BoardEntry(date: .now, board: WidgetBoard()) }
    func getSnapshot(in context: Context, completion: @escaping (BoardEntry) -> Void) { completion(BoardEntry(date: .now, board: board())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BoardEntry>) -> Void) {
        let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86400))
        // The app asks for a new timeline when something changes. Midnight only moves the streak on.
        completion(Timeline(entries: [BoardEntry(date: .now, board: board())], policy: .after(midnight)))
    }
}

private extension View {
    func face(_ board: WidgetBoard) -> some View {
        foregroundStyle(.white)
            .environment(\.layoutDirection, board.arabic ? .rightToLeft : .leftToRight)
            .environment(\.locale, AppLanguage.current.locale)
    }
}

struct WatchingWidget: Widget {
    private struct Content: View {
        let entry: BoardEntry
        @Environment(\.widgetFamily) private var family
        var body: some View {
            let first = entry.board.watching.first
            WatchingFace(board: entry.board, family: family).face(entry.board)
                .widgetURL(family == .systemSmall ? first?.url : nil)
                .containerBackground(for: .widget) {
                    if family == .systemSmall, let image = first?.image {
                        TileImage(data: image).overlay { LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom) }
                    } else { WidgetGround(accent: WidgetTone.color(entry.board.accent)) }
                }
        }
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "watching", provider: BoardProvider()) { Content(entry: $0) }
            .configurationDisplayName(L("تابع المشاهدة", "Continue watching"))
            .description(L("أفلامك وحلقاتك من نفس المكان.", "Your films and episodes, where you left off."))
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct ChannelsWidget: Widget {
    private struct Content: View {
        let entry: BoardEntry
        @Environment(\.widgetFamily) private var family
        var body: some View {
            ChannelsFace(board: entry.board, family: family).face(entry.board)
                .containerBackground(for: .widget) { WidgetGround(accent: WidgetTone.color(entry.board.accent)) }
        }
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "channels", provider: BoardProvider()) { Content(entry: $0) }
            .configurationDisplayName(L("قنواتك", "Your channels"))
            .description(L("افتح قناتك المفضلة بضغطة.", "Open a favourite channel with one tap."))
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct ShortcutsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "shortcuts", provider: BoardProvider()) { entry in
            ShortcutsFace(board: entry.board).face(entry.board)
                .containerBackground(for: .widget) { WidgetGround(accent: WidgetTone.color(entry.board.accent)) }
        }
        .configurationDisplayName(L("اختصارات TA TV", "TA TV shortcuts"))
        .description(L("beIN وOSN وSky والسهرة والبحث.", "beIN, OSN, Sky, tonight and search."))
        .supportedFamilies([.systemMedium])
    }
}

struct StreakWidget: Widget {
    private struct Content: View {
        let entry: BoardEntry
        @Environment(\.widgetFamily) private var family
        var body: some View {
            StreakFace(board: entry.board, family: family, now: entry.date).face(entry.board)
                .widgetURL(AppLink.page(.recap).url)
                .containerBackground(for: .widget) { WidgetGround(accent: .orange) }
        }
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "streak", provider: BoardProvider()) { Content(entry: $0) }
            .configurationDisplayName(L("أيامك المتتالية", "Your streak"))
            .description(L("كم يوم شاهدت ورا بعض.", "How many days in a row you've watched."))
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

/// The followed programme, on the Lock Screen and in the Dynamic Island.
struct ProgramWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ProgramActivity.self) { context in
            let accent = WidgetTone.color(context.attributes.accent), arabic = context.attributes.arabic
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(context.attributes.channel, systemImage: "tv.fill").font(.subheadline.weight(.bold)).foregroundStyle(accent).lineLimit(1)
                    Spacer()
                    if context.isStale { Text(arabic ? "انتهى" : "Ended").font(.subheadline) } else { remaining(context.state).font(.title3.weight(.bold)).frame(width: 92, alignment: .trailing) }
                }
                Text(context.state.title).font(.headline).lineLimit(1)
                ProgressView(timerInterval: span(context.state), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(accent)
            }
            .padding(18).foregroundStyle(.white)
            .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
            .activityBackgroundTint(.black.opacity(0.45)).activitySystemActionForegroundColor(.white)
            .widgetURL(AppLink.play(context.attributes.itemID).url)
        } dynamicIsland: { context in
            let accent = WidgetTone.color(context.attributes.accent)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "tv.fill").font(.title2).foregroundStyle(accent).padding(.leading, 6) }
                DynamicIslandExpandedRegion(.trailing) { remaining(context.state).font(.headline).frame(width: 84, alignment: .trailing) }
                DynamicIslandExpandedRegion(.center) { Text(context.attributes.channel).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        Text(context.state.title).font(.headline).lineLimit(1)
                        ProgressView(timerInterval: span(context.state), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(accent)
                    }
                }
            } compactLeading: { Image(systemName: "tv.fill").foregroundStyle(accent) } compactTrailing: {
                remaining(context.state).font(.caption2.weight(.semibold)).frame(width: 52)
            } minimal: { Image(systemName: "tv.fill").foregroundStyle(accent) }
            .widgetURL(AppLink.play(context.attributes.itemID).url)
            .keylineTint(accent)
        }
    }
    private func span(_ state: ProgramActivity.ContentState) -> ClosedRange<Date> { state.start...max(state.end, state.start.addingTimeInterval(1)) }
    /// Counts down to the end.
    private func remaining(_ state: ProgramActivity.ContentState) -> some View {
        Text(timerInterval: span(state), countsDown: true).monospacedDigit().multilineTextAlignment(.trailing).lineLimit(1)
    }
}
