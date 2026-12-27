import SwiftUI
import WidgetKit

/// The widget extension. Prototype (#82): both widgets show mock data; only the clicks are real.
@main
struct TimetrackWidgets: WidgetBundle {
    var body: some Widget {
        NowWidget()
        TodayWidget()
    }
}

struct NowEntry: TimelineEntry {
    let date: Date
    let content: NowWidgetContent
}

struct NowProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowEntry { NowEntry(date: .now, content: .tracking(now: .now)) }

    func getSnapshot(in context: Context, completion: @escaping (NowEntry) -> Void) { completion(placeholder(in: context)) }

    /// One entry per minute, so the duration counts without a reload and in the app's format ("1:24", no seconds).
    func getTimeline(in context: Context, completion: @escaping (Timeline<NowEntry>) -> Void) {
        let now = Date.now
        let content = NowWidgetContent.tracking(now: now)
        let entries = (0..<240).map { NowEntry(date: now.addingTimeInterval(Double($0) * 60), content: content) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "now", provider: NowProvider()) { entry in
            NowWidgetView(content: entry.content, now: entry.date)
                .containerBackground(.background, for: .widget)
                .widgetURL(WidgetLink.inputLine.url)
        }
        .configurationDisplayName("Now")
        .description("The running Activity and its duration.")
        .supportedFamilies([.systemSmall])
    }
}

struct TodayEntry: TimelineEntry {
    let date: Date
    let content: TodayWidgetContent
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: .now, content: .partial) }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) { completion(placeholder(in: context)) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        completion(Timeline(entries: [placeholder(in: context)], policy: .never))
    }
}

struct TodayWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let content: TodayWidgetContent

    var body: some View { TodayWidgetView(content: content, isMedium: family == .systemMedium) }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: TodayProvider()) { entry in
            TodayWidgetEntryView(content: entry.content)
                .containerBackground(.background, for: .widget)
                .widgetURL(WidgetLink.today.url)
        }
        .configurationDisplayName("Today")
        .description("Tracked time against your Target Hours.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
