import SwiftUI

/// The row is presentation only. The native List, Button, or selection
/// container supplies interaction and the corresponding system affordance.
struct TestSelectionRowView: View {
    let test: Test

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: test.name)
                .font(.system(.body, design: .serif))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
            if test.category == .reading {
                Text(test.topic.title + " · " + "\(test.questions.count) сорау")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("\(test.questions.count) сорау")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}
