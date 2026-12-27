import SwiftUI
import TimetrackMockData

/// Projects as coloured segments, each as wide as its Project Share.
struct ProjectShareBar: View {
    let shares: [(project: MockProject?, share: Double)]

    var body: some View {
        let shares = shares.filter { $0.share > 0 }
        GeometryReader { geometry in
            let available = geometry.size.width - CGFloat(max(shares.count - 1, 0))
            HStack(spacing: 1) {
                ForEach(Array(shares.enumerated()), id: \.offset) { _, share in
                    Rectangle().fill(Color.project(share.project))
                        .frame(width: max(available * share.share, 0))
                }
            }
        }
        .frame(height: 8)
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}
