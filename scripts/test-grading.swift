import Foundation

@main
struct GradingRegression {
    private static let rtl = "\u{2067}ب\u{2069}"
    private static let identicalLabels = fixture(text: "RTL choices", wrongAnswers: [rtl, "wrong"], correctAnswer: rtl)
    private static let ordinary = fixture(text: "Second question", wrongAnswers: ["wrong", "another"], correctAnswer: "correct")

    private static func fixture(text: String, wrongAnswers: [String], correctAnswer: String) -> Question {
        let options = wrongAnswers.enumerated().map {
            Question.Option(id: "wrong-\($0.offset)", text: $0.element, isCorrect: false)
        }
        return Question(id: text, text: text, options: options + [
            .init(id: "correct", text: correctAnswer, isCorrect: true)
        ])
    }

    @MainActor
    static func main() throws {
        for _ in 0..<24 {
            let vm = TestGameViewModel()
            let tests: [Test] = [Test(id: "test", name: "Regression", questions: [identicalLabels, ordinary])]
            vm.start(tests: [])
            precondition(vm.round == nil && vm.questionsCount == 0)
            vm.start(tests: tests)

            let first = vm.round!
            precondition(first.number == 1 && vm.questionsCount == 2)
            let correct = first.options.first { $0.isCorrect }!
            precondition(first.options.filter { $0.isCorrect }.count == 1)
            precondition(first.options.filter { $0.text == rtl }.count == (first.question.text == "RTL choices" ? 2 : 0))
            vm.nextQuestion(roundID: first.id)
            precondition(vm.round?.id == first.id && vm.score == 0)
            vm.select(optionID: correct.id, roundID: first.id)
            vm.start(tests: tests) // reappear: do not shuffle or erase selection
            precondition(vm.round?.id == first.id && vm.round?.selectedOption?.isCorrect == true)
            vm.nextQuestion(roundID: first.id)
            precondition(vm.score == 1 && vm.round?.number == 2)

            let last = vm.round!
            vm.select(optionID: last.options[0].id, roundID: first.id) // old interface action
            vm.nextQuestion(roundID: first.id)
            precondition(vm.round?.id == last.id && vm.round?.selectedOptionID == nil && vm.score == 1)

            let wrong = last.options.first { !$0.isCorrect }!
            vm.select(optionID: wrong.id, roundID: last.id)
            vm.select(optionID: last.options.first { $0.isCorrect }!.id, roundID: last.id)
            precondition(vm.round?.selectedOptionID == wrong.id && vm.round?.selectedOption?.isCorrect == false)
            vm.nextQuestion(roundID: last.id)
            precondition(vm.gameOver && vm.score == 1)
            vm.gameOver = false // dismissing the alert must not reopen grading
            vm.nextQuestion(roundID: last.id)
            precondition(!vm.gameOver && vm.score == 1)

            let correctFinish = TestGameViewModel()
            correctFinish.start(tests: [Test(id: "test", name: "Final", questions: [identicalLabels])])
            let only = correctFinish.round!
            let keyed = only.options.first { $0.isCorrect }!
            correctFinish.select(optionID: keyed.id, roundID: only.id)
            correctFinish.nextQuestion(roundID: only.id)
            correctFinish.nextQuestion(roundID: only.id)
            precondition(correctFinish.score == 1 && correctFinish.gameOver)
        }
        if CommandLine.arguments.count > 1 {
            let model = try JSONDecoder().decode(TestModel.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
            let game = TestGameViewModel()
            game.start(tests: model.content)
            let expected = model.content.flatMap(\.questions).count
            var questionIDs = Set<String>()
            while !game.hasFinished, let round = game.round {
                precondition(questionIDs.insert(round.question.id).inserted)
                precondition(round.options.filter(\.isCorrect).count == 1)
                let correct = round.options.first(where: \.isCorrect)!
                game.select(optionID: correct.id, roundID: round.id)
                game.nextQuestion(roundID: round.id)
            }
            precondition(game.gameOver && game.score == expected && questionIDs.count == expected)
            print("PASS: actual package, all \(expected) questions")
        }
        print("PASS: shuffled identity, RTL identical labels, stable reopen, stale taps and idempotent finish")
    }
}
