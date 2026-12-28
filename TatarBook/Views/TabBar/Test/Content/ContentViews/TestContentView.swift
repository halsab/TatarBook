import SwiftUI

struct TestContentView: View {
    let tests: [Test]
    let onOpen: (Test.Category) -> Void

    var body: some View {
        if tests.isEmpty {
            ContentUnavailableView("Әлегә тестлар юк", systemImage: "list.number")
        } else {
            List {
                ForEach(Test.Category.allCases, id: \.self) { category in
                    let count = tests.filter { $0.category == category }.count
                    Button { onOpen(category) } label: {
                        HStack(alignment: .top, spacing: 16) {
                            Image(systemName: icon(for: category))
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(.tint)
                                .frame(minWidth: 32)
                                .frame(minHeight: 44)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(category.title)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(explanation(for: category))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Text("\(count) тест")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(.tint)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .padding(.top, 6)
                        }
                        .multilineTextAlignment(.leading)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(count == 0)
                }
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
