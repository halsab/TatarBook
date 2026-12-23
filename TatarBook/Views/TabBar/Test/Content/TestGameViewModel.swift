//
//  TestGameViewModel.swift
//  TatarBook
//
//  Created by halsab on 31.03.2022.
//

import SwiftUI
import Combine

class TestGameViewModel: ObservableObject {
    struct Round {
        let id = UUID()
        let number: Int
        let question: Question
        let options: [Question.Option]
        var selectedOptionID: String?

        var selectedOption: Question.Option? {
            options.first { $0.id == selectedOptionID }
        }
    }

    @Published private(set) var round: Round?
    @Published private(set) var score = 0
    @Published var gameOver = false

    private var questions: [Question] = []
    private var hasFinished = false

    var questionsCount: Int { questions.count }

    func start(tests: Set<Test>) {
        guard round == nil else { return }
        questions = tests.flatMap { $0.questions }.shuffled()
        showQuestion(number: 1)
    }

    func select(optionID: String, roundID: UUID) {
        guard !hasFinished, var active = round, active.id == roundID,
              active.selectedOptionID == nil, active.options.contains(where: { $0.id == optionID })
        else { return }

        active.selectedOptionID = optionID
        round = active
    }

    func nextQuestion(roundID: UUID) {
        guard !hasFinished, let active = round, active.id == roundID,
              let selected = active.selectedOption else { return }

        if selected.isCorrect { score += 1 }
        if active.number < questionsCount {
            showQuestion(number: active.number + 1)
        } else {
            hasFinished = true
            gameOver = true
        }
    }

    private func showQuestion(number: Int) {
        guard questions.indices.contains(number - 1) else { return }
        let question = questions[number - 1]
        round = Round(number: number, question: question, options: question.shuffledOptions)
    }
}
