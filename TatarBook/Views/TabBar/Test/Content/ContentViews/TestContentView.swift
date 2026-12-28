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
                        VStack(alignment: .leading, spacing: 4) {
                            Text(category.title).font(.headline).foregroundStyle(.primary)
                            Text("\(count) тест")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(count == 0)
                }
            }
        }
    }
}
