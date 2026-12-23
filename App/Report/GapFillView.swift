import SwiftUI
import TimetrackCore

/// The Days whose gaps the user is about to fill.
struct GapFillRequest: Identifiable {
    let id = UUID()
    let days: [Date]
}

/// The preview of filling gaps: every change, by Day, before it is applied.
struct GapFillView: View {
    let request: GapFillRequest
    let editing: ReportEditing

    var body: some View {
        // Read on every update: tracking can go on while the preview is open.
        let fills = editing.store.gapFills(days: request.days)
        let days = Dictionary(grouping: fills) { editing.store.data.calendar.startOfDay(for: $0.start) }.sorted { $0.key < $1.key }
        VStack(alignment: .leading, spacing: 14) {
            Text("Fill Gaps").font(.headline)
            Text("Gaps of \(editing.store.settings.gapLimitMinutes) min or more stay.")
                .font(.callout).foregroundStyle(.secondary)
            if days.count > 1 {
                NoticeLabel(text: String(localized: "This changes \(days.count) Days.", comment: "Notice in the preview of filling gaps"))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(days, id: \.key) { day, fills in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))).fontWeight(.semibold)
                            ForEach(fills) { GapFillRow(fill: $0) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 300)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { editing.fillingGaps = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Fill Gaps") { editing.fillGaps(request) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(fills.isEmpty)
            }
        }
        .padding(16)
        .frame(width: 440)
    }
}

private struct GapFillRow: View {
    let fill: GapFill

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if fill.minutes > 0 {
                    Text(verbatim: "\(Format.time(fill.start))–\(Format.time(fill.end))")
                    Text("\(fill.minutes) min").foregroundStyle(.secondary)
                } else {
                    Text(verbatim: Format.time(fill.start))
                }
            }
            .font(.callout.monospacedDigit())
            .frame(width: 120, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if fill.merges {
                    Text(verbatim: fill.earlierActivity)
                    Text("Becomes one Time Entry").foregroundStyle(.secondary)
                } else {
                    Text("\(fill.earlierActivity) until \(Format.time(fill.moment))")
                    Text("\(fill.laterActivity) from \(Format.time(fill.moment))")
                }
            }
            .font(.callout)
        }
    }
}
