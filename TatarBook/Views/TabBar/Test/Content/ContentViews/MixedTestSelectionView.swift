import SwiftUI

struct MixedTestSelectionView: View {
    let tests: [Test]
    @Binding var mode: QuizMode
    let onStart: ([Test]) -> Void
    @State private var selection = Set<Test.ID>()

    private var selected: [Test] { tests.filter { selection.contains($0.id) } }
    private var count: Int { selected.reduce(0) { $0 + $1.questions.count } }

    var body: some View {
        List(selection: $selection) {
            ForEach(Test.Category.allCases, id: \.self) { category in
                ForEach(TestCatalogGroup.groups(tests, category: category)) { group in
                    Section(category.title + " · " + group.title) {
                        ForEach(group.tests) { test in
                            TestSelectionRowView(test: test)
                                .tag(test.id)
                        }
                    }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Катнаш тест")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Режим", selection: $mode) {
                        ForEach(QuizMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } label: {
                    Text(mode.title)
                }
            }
        }
        .modifier(QuizBottomBar {
            VStack(spacing: 4) {
                Text("\(selected.count) тест · \(count) сорау")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    onStart(selected)
                } label: {
                    Text("Тестны башларга").frame(maxWidth: .infinity)
                }
                .buttonBorderShape(.capsule)
                .modifier(QuizPrimaryButtonStyle())
                .disabled(selected.isEmpty)
            }
        })
        .onChange(of: tests.map(\.id)) { _, ids in
            selection.formIntersection(ids)
        }
    }
}
