import SwiftUI

struct QuizResultView: View {
    let score: Int
    let total: Int
    let mistakes: [TestGameViewModel.Round]
    let wordScope: QuizWordScope?
    let onRetry: () -> Void
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(spacing: 8) {
                    Text("\(score) / \(total)")
                        .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.tint)
                    Text("Дөрес җаваплар")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                if mistakes.isEmpty {
                    Label("Барлык җаваплар дөрес!", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .frame(maxWidth: .infinity)
                } else {
                    Text("Хаталар · \(mistakes.count)")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(mistakes.indices, id: \.self) { index in
                        let round = mistakes[index]
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: 16) {
                                QuizQuestionContent(question: round.question, wordScope: wordScope)
                                ForEach(round.options.filter { $0.id == round.selectedOptionID || $0.isCorrect }) { option in
                                    AnswerRowView(option: option, isSelected: option.id == round.selectedOptionID,
                                                  isRevealed: true, onSelect: {})
                                }
                                if let explanation = round.question.explanation {
                                    QuizBlocksView(blocks: explanation)
                                }
                            }
                            .padding(.vertical, 8)
                        } label: {
                            Text("\(index + 1). \(round.testName)")
                                .foregroundStyle(.primary)
                        }
                        Divider()
                    }
                }
            }
            .padding()
        }
        .modifier(QuizBottomBar {
            VStack(spacing: 8) {
                if !mistakes.isEmpty {
                    Button(action: onRetry) {
                        Text("Хаталарны кабатларга").frame(maxWidth: .infinity)
                    }
                    .buttonBorderShape(.capsule)
                    .modifier(NeutralActionButtonStyle())
                    Button("Тәмамларга", action: onDone)
                        .modifier(NeutralActionButtonStyle())
                } else {
                    Button(action: onDone) {
                        Text("Тәмамларга").frame(maxWidth: .infinity)
                    }
                    .buttonBorderShape(.capsule)
                    .modifier(NeutralActionButtonStyle())
                }
            }
        })
    }
}
