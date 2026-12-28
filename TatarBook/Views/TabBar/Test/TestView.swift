import SwiftUI

enum TestRoute: Hashable {
    case category(Test.Category)
    case session([Test], QuizMode)
}

struct TestView: View {
    @Environment(AppManager.self) private var appManager
    @State private var mode: QuizMode = .learning
    @State private var path: [TestRoute] = []

    private var tests: [Test] { appManager.course?.tests.content ?? [] }

    var body: some View {
        NavigationStack(path: $path) {
            TestContentView(tests: tests) { category in
                guard path.isEmpty else { return }
                path.append(.category(category))
            }
            .navigationTitle("Тест")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(BookNavigationBackground())
            .modifier(QuizBottomBar(visible: !tests.isEmpty) {
                VStack(spacing: 8) {
                    Text(mode.explanation)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Picker("Режим", selection: $mode) {
                        ForEach(QuizMode.allCases, id: \.self) { value in
                            Text(value.title).tag(value)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.bottom)
            })
            .navigationDestination(for: TestRoute.self) { route in
                switch route {
                case let .category(category):
                    TestCategoryView(tests: tests.filter { $0.category == category }, category: category, onStart: start)
                case let .session(selected, mode):
                    TestGameView(tests: selected, mode: mode)
                }
            }
        }
    }

    private func start(_ selection: [Test]) {
        guard !selection.isEmpty, case let .category(category)? = path.last,
              selection.allSatisfy({ $0.category == category }) else { return }
        // A second rapid tap cannot append a duplicate session; the category
        // must still be the current route. Value snapshot: refreshing the package can't mutate a running attempt.
        path.append(.session(selection, mode))
    }
}

#Preview {
    TestView().environment(AppManager())
}
