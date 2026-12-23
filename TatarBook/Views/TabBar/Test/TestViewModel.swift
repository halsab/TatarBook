import Combine

final class TestViewModel: ObservableObject {
    @Published var selectedTests: Set<Test> = []
}
