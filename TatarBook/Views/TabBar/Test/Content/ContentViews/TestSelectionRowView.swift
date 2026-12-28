import SwiftUI

/// The same content-only row in a lesson, direct launch and list multi-selection.
struct TestSelectionRowView: View {
    let test: Test

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: test.name)
                .font(.system(.body, design: .serif))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
            Text("\(test.questions.count) сорау")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
