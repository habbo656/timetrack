import SwiftUI

/// Top of the menu: running Activity, its Project, running duration, booking and today's total.
struct MenuBarHeader: View {
    let status: MenuBarStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let running = status.running {
                HStack(spacing: 6) {
                    Image(systemName: "record.circle.fill").foregroundStyle(.red)
                    Text(running.activity).fontWeight(.semibold).lineLimit(1)
                    Spacer(minLength: 12)
                    Text(verbatim: Format.duration(minutes: running.minutes)).monospacedDigit()
                }
                HStack(spacing: 6) {
                    Circle().fill(Color.project(running.project)).frame(width: 8, height: 8)
                        .frame(width: 16)
                    Text(Format.projectName(running.project)).foregroundStyle(.secondary)
                }
                if let booking = status.bookingLine {
                    Text(booking).monospacedDigit().foregroundStyle(.secondary).padding(.leading, 22)
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "pause.circle").foregroundStyle(.secondary)
                    Text("Not tracking").fontWeight(.semibold)
                }
            }
            Text(status.todayLine)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.leading, 22)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(minWidth: 260, alignment: .leading)
    }
}
