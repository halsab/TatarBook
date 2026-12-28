import SwiftUI

struct QuizResultView: View {
    let score: Int
    let total: Int
    let mistakes: [TestGameViewModel.Round]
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
                                QuizQuestionContent(question: round.question)
                                if let selected = round.selectedOption {
                                    Label("Синең җавабың", systemImage: "xmark.circle.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(.red)
                                    TextView(textContent: selected.content, verbatim: true, scriptAwareLines: true)
                                }
                                if let correct = round.correctOption {
                                    Label("Дөрес җавап", systemImage: "checkmark.circle.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(.green)
                                    TextView(textContent: correct.content, verbatim: true, scriptAwareLines: true)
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
                    .modifier(QuizPrimaryButtonStyle())
                    Button("Тәмамларга", action: onDone)
                        .modifier(QuizSecondaryButtonStyle())
                } else {
                    Button(action: onDone) {
                        Text("Тәмамларга").frame(maxWidth: .infinity)
                    }
                    .buttonBorderShape(.capsule)
                    .modifier(QuizPrimaryButtonStyle())
                }
            }
        })
    }
}
