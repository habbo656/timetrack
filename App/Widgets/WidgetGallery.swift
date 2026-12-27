import SwiftUI

/// All widgets in all their states, for the `widgets` snapshot.
struct WidgetGallery: View {
    private let now = LaunchOptions.now

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                tile { NowWidgetView(content: .tracking(now: now), now: now) }
                tile { NowWidgetView(content: .longText(now: now), now: now) }
                tile { NowWidgetView(content: .idle, now: now) }
            }
            HStack(spacing: 16) {
                ForEach([TodayWidgetContent.partial, .overtime, .empty, .dayOff].indexed, id: \.0) { _, content in
                    tile { TodayWidgetView(content: content, isMedium: false) }
                }
            }
            ForEach([[TodayWidgetContent.partial, .overtime], [.empty, .dayOff]].indexed, id: \.0) { _, row in
                HStack(spacing: 16) {
                    ForEach(row.indexed, id: \.0) { _, content in
                        tile(width: 345) { TodayWidgetView(content: content, isMedium: true) }
                    }
                }
            }
        }
        .padding(20)
        .background(.gray.opacity(0.3))
    }

    /// Size and margins of a widget on the Desktop.
    private func tile(width: CGFloat = 165, @ViewBuilder content: () -> some View) -> some View {
        content().padding(16).frame(width: width, height: 165)
            .background(.background, in: RoundedRectangle(cornerRadius: 24))
    }
}

private extension Array {
    var indexed: [(Int, Element)] { Array<(Int, Element)>(enumerated().map { ($0.offset, $0.element) }) }
}
