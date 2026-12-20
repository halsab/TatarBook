//
//  Question.swift
//  TatarBook
//
//  Created by halsab on 28.03.2022.
//

import Foundation

struct Question: Serializable {
    let text: String
    let wrongAnswers: [String]
    let correctAnswer: String
    
    struct Option: Identifiable {
        let id: Int
        let text: String
        let isCorrect: Bool
    }

    var shuffledOptions: [Option] {
        let distractors = wrongAnswers.enumerated().map {
            Option(id: $0.offset, text: $0.element, isCorrect: false)
        }
        let key = Option(id: wrongAnswers.count, text: correctAnswer, isCorrect: true)
        return (distractors + [key]).shuffled()
    }
}
