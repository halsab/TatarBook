import Foundation
import Observation

enum QuizMode: String, Hashable, CaseIterable {
    case learning, exam

    var title: String {
        switch self {
        case .learning: "Өйрәнү"
        case .exam: "Тикшерү"
        }
    }

    var explanation: String {
        switch self {
        case .learning: "Җавапны тикшергәч, дөрес җавап күрсәтелә."
        case .exam: "Нәтиҗә тест тәмамлангач кына күрсәтелә."
        }
    }
}

@MainActor
@Observable
final class TestGameViewModel {
    struct Round {
        let question: Question
        let testName: String
        let options: [Question.Option]
        var selectedOptionID: String?
        var checked = false

        var selectedOption: Question.Option? { options.first { $0.id == selectedOptionID } }
        var correctOption: Question.Option? { options.first(where: \.isCorrect) }
    }

    private(set) var rounds: [Round] = []
    private(set) var position = 0
    private(set) var mode: QuizMode = .learning
    /// Change on every visit; an old UI action cannot affect a different question.
    private(set) var visitID = UUID()
    private(set) var hasFinished = false

    var round: Round? { rounds.indices.contains(position) ? rounds[position] : nil }
    var number: Int { position + 1 }
    var questionsCount: Int { rounds.count }
    var canGoBack: Bool { mode == .exam && position > 0 && !hasFinished }
    var canAdvance: Bool { !hasFinished && round?.selectedOption != nil }
    var hasStarted: Bool { rounds.contains { $0.selectedOptionID != nil } }
    var needsExitConfirmation: Bool { hasStarted && !hasFinished }
    var hasRevealedAnswer: Bool { mode == .learning && round?.checked == true }
    var score: Int { hasFinished ? rounds.filter { $0.selectedOption?.isCorrect == true }.count : 0 }
    var mistakes: [Round] { hasFinished ? rounds.filter { $0.selectedOption?.isCorrect != true } : [] }

    func start(tests: [Test], mode: QuizMode) {
        guard rounds.isEmpty, !tests.isEmpty else { return }
        self.mode = mode
        var seen = Set<String>()
        func makeRounds(_ test: Test) -> [Round] {
            test.questions.compactMap { question in
                guard seen.insert(question.id).inserted else { return nil }
                return Round(question: question, testName: test.name, options: question.options.shuffled())
            }
        }

        // Rule practice can be shuffled across selected topics. Reading is
        // evaluated in its authored order, keeping whole sets together.
        let ruleRounds = tests.filter { $0.category == .rules }.flatMap(makeRounds).shuffled()
        let readingRounds = tests.filter { $0.category == .reading }.flatMap(makeRounds)
        rounds = ruleRounds + readingRounds
        position = 0
        visitID = UUID()
    }

    func select(optionID: String, visit: UUID) {
        guard visitID == visit, !hasFinished, let round,
              !(mode == .learning && round.checked),
              round.options.contains(where: { $0.id == optionID }) else { return }
        rounds[position].selectedOptionID = optionID
    }

    func advance(visit: UUID) {
        guard visitID == visit, canAdvance, let round else { return }
        if mode == .learning && !round.checked {
            rounds[position].checked = true
            visitID = UUID()
            return
        }

        if position == rounds.count - 1 {
            guard rounds.allSatisfy({ $0.selectedOptionID != nil }) else { return }
            hasFinished = true
        } else {
            position += 1
        }
        visitID = UUID()
    }

    func previous(visit: UUID) {
        guard visitID == visit && canGoBack else { return }
        position -= 1
        visitID = UUID()
    }

    /// Revisit only mistakes, in the same relative order, with fresh options
    /// and immediate feedback; the original attempt never leaks into scoring.
    func retryMistakes() {
        guard hasFinished, !mistakes.isEmpty else { return }
        rounds = mistakes.map {
            Round(question: $0.question, testName: $0.testName, options: $0.options.shuffled())
        }
        mode = .learning
        position = 0
        hasFinished = false
        visitID = UUID()
    }

    var advanceTitle: String {
        if mode == .learning && !hasRevealedAnswer { return "Тикшерергә" }
        return number == questionsCount ? "Тәмамларга" : "Киләсе сорау"
    }
}
