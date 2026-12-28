import SwiftUI

enum TestRoute: Hashable {
    case category(Test.Category)
    case mixed
    case session([Test], QuizMode)
}

struct TestView: View {

    @Environment(AppManager.self) private var appManager
    @State private var mode: QuizMode = .learning
    @State private var path: [TestRoute] = []

    private var tests: [Test] { appManager.course?.tests.content ?? [] }

    var body: some View {
        NavigationStack(path: $path) {
            TestContentView(tests: tests, mode: $mode)
            .navigationTitle("Тест")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: TestRoute.self) { route in
                switch route {
                case let .category(category):
                    TestCategoryView(tests: tests.filter { $0.category == category }, category: category, mode: $mode)
                case .mixed:
                    MixedTestSelectionView(tests: tests, mode: $mode, onStart: start)
                case let .session(selected, mode):
                    TestGameView(tests: selected, mode: mode)
                }
            }
        }
    }

    private func start(_ selection: [Test]) {
        guard !selection.isEmpty else { return }
        // Value snapshot: refreshing the package can't mutate a running attempt.
        path.append(.session(selection, mode))
    }
}

#Preview {
    TestView().environment(AppManager())
}
