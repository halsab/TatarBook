import SwiftUI

struct TestContentView: View {
    @Environment(AppManager.self) private var app
    @ScaledMetric(relativeTo: .title2) private var iconColumnWidth = 44.0
    let tests: [Test]
    let onOpen: (Test.Category) -> Void

    var body: some View {
        if tests.isEmpty {
            ContentUnavailableView("Әлегә тестлар юк", systemImage: "list.number")
        } else {
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(Test.Category.allCases, id: \.self) { category in
                        let count = tests.filter { $0.category == category }.count
                        AppActionButton { onOpen(category) } label: {
                            HStack(alignment: .top, spacing: 16) {
                                Image(systemName: icon(for: category))
                                    .font(.title2.weight(.semibold))
                                    .foregroundStyle(app.tintColor)
                                    .frame(width: iconColumnWidth, height: iconColumnWidth)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(category.title)
                                        .font(.title3.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(explanation(for: category))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    Text("\(count) тест")
                                        .font(.footnote.weight(.medium))
                                        .foregroundStyle(app.tintColor)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .multilineTextAlignment(.leading)
                            }
                            .padding(.vertical, 8)
                        }
                        .buttonBorderShape(.roundedRectangle)
                        .disabled(count == 0)
                    }
                }
                .padding()
            }
        }
    }

    private func icon(for category: Test.Category) -> String {
        switch category {
        case .rules: "textformat.abc"
        case .reading: "book"
        }
    }

    private func explanation(for category: Test.Category) -> String {
        switch category {
        case .rules: "Хәрефләр, авазлар һәм язылыш кагыйдәләре."
        case .reading: "Иске имлядә сүзләр һәм текстлар уку."
        }
    }
}
