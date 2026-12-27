import SwiftUI
import TimetrackMockData
import WidgetKit

/// The "Now" widget: the running Activity, its Project and its duration.
struct NowWidgetView: View {
    let content: NowWidgetContent
    /// The minute shown; the widget gets a new entry every minute.
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let running = content.running {
                HStack(spacing: 5) {
                    Circle().fill(Color.project(running.project)).frame(width: 8, height: 8)
                    Text(verbatim: running.project?.name ?? Format.projectName(nil)).lineLimit(1)
                }
                .font(.caption).foregroundStyle(.secondary)
                Text(verbatim: running.activity).font(.headline).lineLimit(3)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: "record.circle.fill").font(.body).foregroundStyle(.red)
                    Text(verbatim: Format.duration(minutes: max(Int(now.timeIntervalSince(running.start) / 60), 0)))
                        .font(.system(.title, design: .rounded, weight: .semibold)).monospacedDigit()
                }
                .widgetAccentable()
            } else {
                Image(systemName: "pause.circle").font(.title).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("Not tracking").font(.headline)
                Text("Today: \(Format.duration(minutes: content.todayMinutes))")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The "Today" widget: tracked time against the Target Hours; the medium size adds the Projects.
struct TodayWidgetView: View {
    let content: TodayWidgetContent
    let isMedium: Bool

    var body: some View {
        HStack(spacing: 20) {
            ring.frame(maxWidth: isMedium ? 128 : .infinity)
            if isMedium { projects.frame(maxWidth: .infinity, alignment: .leading) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var progress: Double {
        content.targetMinutes > 0 ? min(Double(content.trackedMinutes) / Double(content.targetMinutes), 1) : 0
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 10)
            Circle().trim(from: 0, to: progress)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            VStack(spacing: 0) {
                Text(verbatim: Format.duration(minutes: content.trackedMinutes))
                    .font(.system(.title, design: .rounded, weight: .semibold))
                Group {
                    if content.isDayOff {
                        Text("Day Off")
                    } else if content.targetMinutes > 0 {
                        Text("of \(Format.duration(minutes: content.targetMinutes))", comment: "Target Hours below the tracked time, as in 5:15 of 8:00")
                        Text(verbatim: Format.duration(minutes: content.differenceMinutes, signed: true))
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 14)
        }
        .padding(5)
        .aspectRatio(1, contentMode: .fit)
    }

    /// At most four lines: all Projects, or the three longest and how many more there are.
    @ViewBuilder
    private var projects: some View {
        if content.projects.isEmpty {
            Text("No time tracked").foregroundStyle(.secondary)
        } else {
            let shown = content.projects.count > 4 ? 3 : 4
            VStack(alignment: .leading, spacing: 6) {
                ProjectShareBar(shares: content.projects.map {
                    ($0.project, Double($0.minutes) / Double(max(content.trackedMinutes, 1)))
                })
                .padding(.bottom, 2)
                ForEach(Array(content.projects.prefix(shown).enumerated()), id: \.offset) { _, time in
                    HStack(spacing: 6) {
                        Circle().fill(Color.project(time.project)).frame(width: 8, height: 8)
                        Text(verbatim: time.project?.name ?? Format.projectName(nil)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(verbatim: Format.duration(minutes: time.minutes)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                if content.projects.count > shown {
                    Text("\(content.projects.count - shown) more", comment: "Projects that do not fit into the widget")
                        .foregroundStyle(.secondary).padding(.leading, 14)
                }
            }
            .font(.callout)
        }
    }
}
