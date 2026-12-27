import SwiftUI
import TimetrackCore
import TimetrackMockData
import WidgetKit

/// The widget extension: shows what the app last wrote (`WidgetFile`), counted on to the present.
@main
struct TimetrackWidgets: WidgetBundle {
    var body: some Widget {
        NowWidget()
        TodayWidget()
    }
}

struct StateEntry: TimelineEntry {
    let date: Date
    let state: WidgetState
}

struct StateProvider: TimelineProvider {
    func placeholder(in context: Context) -> StateEntry { StateEntry(date: .now, state: .tracking(now: .now)) }

    func getSnapshot(in context: Context, completion: @escaping (StateEntry) -> Void) {
        // The widget gallery shows an example.
        completion(context.isPreview ? placeholder(in: context) : entries()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StateEntry>) -> Void) {
        completion(Timeline(entries: entries(), policy: .atEnd))
    }

    /// One for now and one for each moment at which the content changes without the app.
    private func entries() -> [StateEntry] {
        let now = Date.now
        let calendar = MockData.calendar
        guard let snapshot = WidgetFile.read()?.current(at: now, calendar: calendar) else { return [StateEntry(date: now, state: .empty)] }
        return snapshot.changes(from: now, calendar: calendar).map { StateEntry(date: $0, state: snapshot.state(at: $0, calendar: calendar)) }
    }
}

struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "now", provider: StateProvider()) { entry in
            NowWidgetView(state: entry.state, now: entry.date)
                .containerBackground(.background, for: .widget)
                .widgetURL(WidgetLink.inputLine.url)
        }
        .configurationDisplayName("Now")
        .description("The running Activity and its duration.")
        .supportedFamilies([.systemSmall])
    }
}

struct TodayWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let state: WidgetState

    var body: some View { TodayWidgetView(state: state, isMedium: family == .systemMedium) }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: StateProvider()) { entry in
            TodayWidgetEntryView(state: entry.state)
                .containerBackground(.background, for: .widget)
                .widgetURL(WidgetLink.today.url)
        }
        .configurationDisplayName("Today")
        .description("Tracked time against your Target Hours.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
