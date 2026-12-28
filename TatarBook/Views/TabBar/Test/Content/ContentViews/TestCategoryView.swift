import SwiftUI

struct TestCategoryView: View {
    let tests: [Test]
    let category: Test.Category
    let onStart: ([Test]) -> Void
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<Test.ID>()

    private var isSelecting: Bool { editMode.isEditing }
    private var selected: [Test] { tests.filter { selection.contains($0.id) } }
    private var count: Int { selected.reduce(0) { $0 + $1.questions.count } }

    var body: some View {
        list
            .environment(\.editMode, $editMode)
            .navigationTitle(category.title)
            .navigationBarTitleDisplayMode(.inline)
            .modifier(BookNavigationBackground())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isSelecting ? "Баш тартырга" : "Сайларга") {
                        withAnimation(AppMotion.change) {
                            if isSelecting { stopSelecting() }
                            else { editMode = .active }
                        }
                    }
                    .disabled(tests.isEmpty)
                }
            }
            .overlay {
                if tests.isEmpty {
                    ContentUnavailableView("Әлегә тестлар юк", systemImage: "list.number")
                }
            }
            .onChange(of: tests.map(\.id)) { _, ids in
                selection.formIntersection(ids)
            }
    }

    private var list: some View {
        rows.modifier(QuizBottomBar(visible: isSelecting) {
            Button {
                let snapshot = selected
                guard !snapshot.isEmpty else { return }
                stopSelecting()
                onStart(snapshot)
            } label: {
                Text(count == 0 ? "Тестны башларга" : "Башларга · \(count) сорау")
                    .frame(maxWidth: .infinity)
            }
            .buttonBorderShape(.capsule)
            .modifier(NeutralActionButtonStyle())
            .disabled(selected.isEmpty)
        })
    }

    private var rows: some View {
        List(selection: $selection) {
            ForEach(TestCatalogGroup.groups(tests, category: category)) { group in
                Section(group.title) {
                    ForEach(group.tests) { test in
                        if isSelecting {
                            TestSelectionRowView(test: test)
                                .tag(test.id)
                        } else {
                            Button { onStart([test]) } label: {
                                TestSelectionRowView(test: test)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Тестны башларга")
                        }
                    }
                }
            }
        }
    }

    private func stopSelecting() {
        selection.removeAll()
        editMode = .inactive
    }
}
