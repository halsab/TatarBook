import SwiftUI

struct TestCategoryView: View {
    let tests: [Test]
    let category: Test.Category
    @Binding var mode: QuizMode

    var body: some View {
        List {
            TestModeSection(mode: $mode)
            ForEach(TestCatalogGroup.groups(tests, category: category)) { group in
                Section(group.title) {
                    ForEach(group.tests) { test in
                        NavigationLink(value: TestRoute.session([test], mode)) {
                            TestSelectionRowView(test: test)
                        }
                        .accessibilityHint("Тестны башларга")
                    }
                }
            }
        }
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if tests.isEmpty {
                ContentUnavailableView("Әлегә тестлар юк", systemImage: "list.number")
            }
        }
    }
}

