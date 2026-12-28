import SwiftUI

struct TestContentView: View {
    let tests: [Test]
    @Binding var mode: QuizMode

    var body: some View {
        if tests.isEmpty {
            ContentUnavailableView("Әлегә тестлар юк", systemImage: "list.number")
        } else {
            List {
                TestModeSection(mode: $mode)
                Section("Юнәлешләр") {
                    ForEach(Test.Category.allCases, id: \.self) { category in
                        let selection = tests.filter { $0.category == category }
                        if !selection.isEmpty {
                            NavigationLink(value: TestRoute.category(category)) {
                                Label {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(category.title).font(.headline)
                                        Text("\(selection.count) тест")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                } icon: {
                                    Image(systemName: category.symbol).foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }
                Section {
                    NavigationLink(value: TestRoute.mixed) {
                        Label("Катнаш тест", systemImage: "checklist")
                    }
                } footer: {
                    Text("Берничә теманы үзең сайла.")
                }
            }
        }
    }
}

struct TestModeSection: View {
    @Binding var mode: QuizMode

    var body: some View {
        Section {
            Picker("Режим", selection: $mode) {
                ForEach(QuizMode.allCases, id: \.self) { value in
                    Text(value.title).tag(value)
                }
            }
            .pickerStyle(.segmented)
        } footer: {
            Text(mode.description)
        }
    }
}
