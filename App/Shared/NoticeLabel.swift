import SwiftUI

/// An inline notice (already localized) under a form's fields.
struct NoticeLabel: View {
    let text: String

    var body: some View {
        Label { Text(verbatim: text) } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        .font(.callout)
    }
}
