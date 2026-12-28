import Foundation

@main
struct GradingRegression {
    private static let rtl = "\u{2067}ب\u{2069}"

    private static func fixture(id: String, wrongAnswers: [String] = ["wrong", "another"], correctAnswer: String = "correct") -> Question {
        let options = wrongAnswers.enumerated().map {
            Question.Option(id: "wrong-\($0.offset)", text: $0.element, isCorrect: false)
        }
        let block = ContentModel(role: nil, id: id + "-prompt", kind: .block, title: nil,
            text: .init(title: nil, texts: [id], footer: nil),
            list: nil, vTable: nil, hTable: nil, rule: nil, contents: nil)
        return Question(id: id, context: nil, prompt: [block], explanation: nil, options: options + [
            .init(id: "correct", text: correctAnswer, isCorrect: true)
        ])
    }

    private static func test(_ id: String, category: Test.Category, questions: [Question]) -> Test {
        Test(id: id, name: "Independent title " + id, category: category,
             topic: category == .rules ? .alphabet : .comprehension,
             level: category == .reading ? .first : nil, questions: questions)
    }

    @MainActor
    static func main() throws {
        for _ in 0..<24 {
            let vm = TestGameViewModel()
            let a = fixture(id: "rtl", wrongAnswers: [rtl, "wrong"], correctAnswer: rtl)
            let b = fixture(id: "ordinary")
            let tests = [test("rule", category: .rules, questions: [a, b])]
            vm.start(tests: [], mode: .learning)
            precondition(vm.round == nil && vm.questionsCount == 0)
            vm.start(tests: tests, mode: .learning)

            let first = vm.round!
            let initialVisit = vm.visitID
            let correct = first.options.first(where: \.isCorrect)!
            let wrong = first.options.first { !$0.isCorrect }!
            precondition(vm.number == 1 && vm.questionsCount == 2 && !vm.canAdvance && vm.advanceTitle == "Тикшерергә")
            precondition(first.options.filter { $0.text == rtl }.count == (first.question.id == "rtl" ? 2 : 0))
            vm.advance(visit: initialVisit)
            precondition(vm.visitID == initialVisit)
            vm.select(optionID: wrong.id, visit: initialVisit)
            precondition(vm.canAdvance && vm.advanceTitle == "Тикшерергә" && !vm.hasRevealedAnswer && vm.needsExitConfirmation)
            vm.select(optionID: correct.id, visit: initialVisit)
            vm.start(tests: tests, mode: .exam) // reappear: do not shuffle or change mode
            precondition(vm.visitID == initialVisit && vm.mode == .learning && vm.round?.selectedOption?.isCorrect == true)
            vm.advance(visit: initialVisit) // check only
            precondition(vm.hasRevealedAnswer && vm.canAdvance && vm.advanceTitle == "Киләсе сорау" && vm.number == 1 && vm.visitID != initialVisit)
            vm.advance(visit: initialVisit) // duplicate check tap is stale
            precondition(vm.number == 1)
            vm.select(optionID: wrong.id, visit: vm.visitID)
            precondition(vm.round?.selectedOption?.isCorrect == true)
            vm.advance(visit: vm.visitID)
            precondition(vm.number == 2 && !vm.hasRevealedAnswer && !vm.canGoBack && !vm.canAdvance && vm.advanceTitle == "Тикшерергә")
            let unansweredVisit = vm.visitID
            vm.advance(visit: unansweredVisit)
            precondition(vm.visitID == unansweredVisit && vm.number == 2 && !vm.hasFinished)

            let last = vm.round!
            vm.select(optionID: last.options[0].id, visit: initialVisit)
            vm.advance(visit: initialVisit)
            precondition(vm.round?.selectedOptionID == nil)
            vm.select(optionID: last.options.first { !$0.isCorrect }!.id, visit: vm.visitID)
            vm.advance(visit: vm.visitID)
            precondition(vm.hasRevealedAnswer && vm.canAdvance && vm.advanceTitle == "Тәмамларга" && !vm.hasFinished)
            vm.advance(visit: vm.visitID)
            precondition(vm.hasFinished && !vm.canAdvance && vm.score == 1 && vm.mistakes.count == 1 && !vm.needsExitConfirmation)
            vm.advance(visit: vm.visitID)
            precondition(vm.score == 1)
            let mistake = vm.mistakes[0].question.id
            vm.retryMistakes()
            precondition(vm.mode == .learning && vm.questionsCount == 1 && !vm.hasFinished && vm.round?.question.id == mistake)
            precondition(vm.round?.selectedOptionID == nil && !vm.hasRevealedAnswer && !vm.canAdvance && vm.advanceTitle == "Тикшерергә")
            vm.select(optionID: vm.round!.correctOption!.id, visit: vm.visitID)
            vm.advance(visit: vm.visitID)
            vm.advance(visit: vm.visitID)
            precondition(vm.hasFinished && vm.score == 1 && vm.mistakes.isEmpty)
            vm.retryMistakes()
            precondition(vm.hasFinished) // no empty retry
        }

        let reading = [fixture(id: "r1"), fixture(id: "r2"), fixture(id: "r3")]
        let exam = TestGameViewModel()
        exam.start(tests: [test("read", category: .reading, questions: reading)], mode: .exam)
        let first = exam.round!
        let wrong = first.options.first { !$0.isCorrect }!
        precondition(first.question.id == "r1" && !exam.canAdvance && exam.advanceTitle == "Киләсе сорау")
        let emptyExamVisit = exam.visitID
        exam.advance(visit: emptyExamVisit)
        precondition(exam.visitID == emptyExamVisit && exam.number == 1)
        exam.select(optionID: wrong.id, visit: exam.visitID)
        precondition(exam.canAdvance)
        exam.advance(visit: exam.visitID)
        precondition(exam.number == 2 && exam.round?.question.id == "r2" && !exam.canAdvance)
        precondition(exam.canGoBack && !exam.hasRevealedAnswer && exam.score == 0 && exam.mistakes.isEmpty)
        let secondVisit = exam.visitID
        exam.previous(visit: secondVisit)
        precondition(exam.round?.selectedOptionID == wrong.id && exam.round?.options == first.options && exam.canAdvance)
        exam.select(optionID: first.correctOption!.id, visit: exam.visitID)
        exam.advance(visit: exam.visitID)
        exam.select(optionID: exam.round!.correctOption!.id, visit: exam.visitID)
        exam.advance(visit: exam.visitID)
        precondition(!exam.canAdvance && exam.advanceTitle == "Тәмамларга")
        let emptyFinalVisit = exam.visitID
        exam.advance(visit: emptyFinalVisit)
        precondition(exam.visitID == emptyFinalVisit && !exam.hasFinished)
        exam.select(optionID: exam.round!.correctOption!.id, visit: exam.visitID)
        precondition(!exam.hasRevealedAnswer && !exam.hasFinished && exam.canAdvance)
        exam.advance(visit: exam.visitID)
        precondition(exam.hasFinished && !exam.canAdvance && exam.score == 3 && exam.mistakes.isEmpty)

        let mixed = TestGameViewModel()
        mixed.start(tests: [test("r1", category: .reading, questions: reading),
                            test("r2", category: .reading, questions: [fixture(id: "r4")]),
                            test("rules", category: .rules, questions: [fixture(id: "a1"), fixture(id: "a2")])], mode: .exam)
        precondition(mixed.rounds.map(\.question.id).suffix(4).elementsEqual(["r1", "r2", "r3", "r4"]))
        precondition(Set(mixed.rounds.map(\.question.id).prefix(2)) == ["a1", "a2"])
        precondition(Question.Option(id: "a", text: "آول", isCorrect: true).content.usesArabicLayout)
        precondition(!Question.Option(id: "a", text: "آول — авыл", isCorrect: true).content.usesArabicLayout)
        let mixedLines = "Укы:\n\u{2067}آول\u{2069}\n\u{2067}منه كيچ\u{2069}\nҖавапны тап."
        let runs = TextContent.scriptRuns(mixedLines)
        precondition(runs.map(\.isArabic) == [false, true, false])
        precondition(runs.map(\.text).joined(separator: "\n") == mixedLines)
        precondition(TextContent.scriptRuns("آول — авыл").map(\.isArabic) == [false])


        if CommandLine.arguments.count > 1 {
            let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
            let model = try JSONDecoder().decode(TestModel.self, from: data)
            // The lesson footer and catalogue consume the same validated package and
            // start the same engine. Verify single/multiple/absent links, a duplicate
            // question+test link, and a complete learning attempt from a lesson.
            let root = URL(fileURLWithPath: CommandLine.arguments[1]).deletingLastPathComponent()
            let manifestURL = root.appendingPathComponent("manifest.json")
            if FileManager.default.fileExists(atPath: manifestURL.path) {
                let decoder = JSONDecoder()
                let manifest = try decoder.decode(Manifest.self, from: Data(contentsOf: manifestURL))
                let library = manifest.file(.library) == nil ? nil : try decoder.decode(LibraryModel.self, from: Data(contentsOf: root.appendingPathComponent("library.json")))
                let course = Course(manifest: manifest,
                    book: try decoder.decode(BookModel.self, from: Data(contentsOf: root.appendingPathComponent("book.json"))),
                    tests: model,
                    dictionary: try decoder.decode(DictionaryModel.self, from: Data(contentsOf: root.appendingPathComponent("dictionary.json"))), library: library)
                try course.validate()
                precondition(course.tests(linkedTo: "l006").map(\.id).contains("t001"))
                let multiple = course.tests(linkedTo: "l008")
                precondition(multiple.map(\.id).contains("t002") && multiple.filter { $0.id == "t003" }.count == 1)
                precondition(course.tests(linkedTo: "l-c02").isEmpty)
                precondition(course.tests(linkedTo: "nonexistent-lesson").isEmpty)
                let selected = course.tests(linkedTo: "l006").first { $0.id == "t001" }!
                let lessonGame = TestGameViewModel()
                lessonGame.start(tests: [selected], mode: .learning)
                precondition(!lessonGame.needsExitConfirmation)
                if let round = lessonGame.round {
                    lessonGame.select(optionID: round.options.first { !$0.isCorrect }!.id, visit: lessonGame.visitID)
                    precondition(lessonGame.needsExitConfirmation && !lessonGame.hasRevealedAnswer)
                    lessonGame.advance(visit: lessonGame.visitID)
                    precondition(lessonGame.hasRevealedAnswer)
                    lessonGame.advance(visit: lessonGame.visitID)
                }
                while !lessonGame.hasFinished, let round = lessonGame.round {
                    lessonGame.select(optionID: round.correctOption!.id, visit: lessonGame.visitID)
                    lessonGame.advance(visit: lessonGame.visitID)
                    lessonGame.advance(visit: lessonGame.visitID)
                }
                precondition(lessonGame.hasFinished && lessonGame.mistakes.count == 1 && !lessonGame.needsExitConfirmation)
                lessonGame.retryMistakes()
                precondition(lessonGame.questionsCount == 1 && lessonGame.mode == .learning)
                lessonGame.select(optionID: lessonGame.round!.correctOption!.id, visit: lessonGame.visitID)
                lessonGame.advance(visit: lessonGame.visitID)
                lessonGame.advance(visit: lessonGame.visitID)
                precondition(lessonGame.hasFinished && lessonGame.score == 1)
                print("PASS: lesson links, single test, multiple without duplicates, absent links, learning exit and retry")
            }
            for category in Test.Category.allCases {
                let groups = TestCatalogGroup.groups(model.content, category: category)
                let expected = model.content.filter { $0.category == category }.map(\.id)
                let actual = groups.flatMap(\.tests).map(\.id)
                precondition(Set(expected) == Set(actual) && expected.count == actual.count)
                // Category-local multi-selection launches the same engine, not a
                // separate mixed-test screen. Only the chosen sets participate.
                let selected = Array(model.content.filter { $0.category == category }.prefix(2))
                precondition(selected.count == 2)
                let selectedIDs = selected.flatMap(\.questions).map(\.id)
                for mode in QuizMode.allCases {
                    let categoryGame = TestGameViewModel()
                    categoryGame.start(tests: selected, mode: mode)
                    precondition(categoryGame.mode == mode && categoryGame.questionsCount == selectedIDs.count)
                    precondition(Set(categoryGame.rounds.map(\.question.id)) == Set(selectedIDs))
                    if category == .reading {
                        precondition(categoryGame.rounds.map(\.question.id) == selectedIDs)
                    }
                }
            }
            for mode in QuizMode.allCases {
                let game = TestGameViewModel()
                game.start(tests: model.content, mode: mode)
                let expected = model.content.flatMap(\.questions).count
                var questionIDs = Set<String>()
                while !game.hasFinished, let round = game.round {
                    precondition(questionIDs.insert(round.question.id).inserted)
                    precondition(round.options.filter(\.isCorrect).count == 1)
                    game.select(optionID: round.correctOption!.id, visit: game.visitID)
                    game.advance(visit: game.visitID)
                    if mode == .learning {
                        precondition(game.hasRevealedAnswer)
                        game.advance(visit: game.visitID)
                    } else { precondition(!game.hasRevealedAnswer) }
                }
                precondition(game.hasFinished && game.score == expected && questionIDs.count == expected)
                let readingIDs = model.content.filter { $0.category == .reading }.flatMap(\.questions).map(\.id)
                precondition(game.rounds.map(\.question.id).suffix(readingIDs.count).elementsEqual(readingIDs))
                print("PASS: actual package, \(mode.rawValue), all \(expected) questions")
            }
        }
        print("PASS: explicit check, stale taps, exam revision, scoring, ordered reading, mixed sets, stable options, retry and catalogue")
    }
}
