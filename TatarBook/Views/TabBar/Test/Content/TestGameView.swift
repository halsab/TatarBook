import SwiftUI

struct TestGameView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum FocusTarget: Hashable {
        case question(UUID)
        case result(UUID, String)
    }

    @AccessibilityFocusState private var focused: FocusTarget?
    @State private var vm = TestGameViewModel()
    let tests: [Test]

    var body: some View {
        @Bindable var model = vm
        ScrollViewReader { proxy in
            ScrollView {
                if let round = vm.round {
                    VStack(spacing: 16) {
                        let answered = round.number - (round.selectedOptionID == nil ? 1 : 0)
                        ProgressView(value: Double(answered), total: Double(vm.questionsCount)) {
                            Text("\(round.number)/\(vm.questionsCount)")
                                .font(.caption.monospacedDigit())
                        }
                        .accessibilityLabel("Сорау")
                        .accessibilityValue(Text("\(round.number)/\(vm.questionsCount)"))

                        Text(verbatim: round.question.text)
                            .font(.system(.headline, design: .serif))
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityFocused($focused, equals: .question(round.id))

                        ForEach(round.options) { option in
                            AnswerRowView(
                                answer: option.text,
                                isSelected: round.selectedOptionID == option.id,
                                isCorrect: option.isCorrect,
                                isRevealed: round.selectedOptionID != nil
                            ) {
                                withAnimation(reduceMotion ? nil : AppMotion.change) {
                                    vm.select(optionID: option.id, roundID: round.id)
                                }
                            }
                            .accessibilityFocused($focused, equals: .result(round.id, option.id))
                        }

                        if round.selectedOptionID != nil && !vm.hasFinished {
                            Button {
                                withAnimation(reduceMotion ? nil : AppMotion.change) {
                                    vm.nextQuestion(roundID: round.id)
                                }
                            } label: {
                                Text(round.number == vm.questionsCount ? "Тәмамларга" : "Киләсе сорау")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding()
                    .id(round.id)
                } else {
                    ContentUnavailableView("Әлегә сораулар юк", systemImage: "list.number")
                }
            }
            .onChange(of: vm.round?.id) { _, id in
                guard let id else { return }
                // Follow the new round, rather than retaining the preceding
                // answer list's scroll offset (especially with large text).
                proxy.scrollTo(id, anchor: .top)
                focused = .question(id)
            }
            .onChange(of: vm.round?.selectedOptionID) { _, selected in
                guard let selected, let round = vm.round else { return }
                // Restore assistive focus on the answer, now a static result.
                focused = .result(round.id, selected)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { vm.start(tests: tests) }
        .alert("Тест тәмам!", isPresented: $model.gameOver, actions: {
            Button("Яхшы", role: .cancel) { dismiss() }
        }, message: {
            Text("Дөрес җаваплар: \(vm.score)\nБарлыгы сораулар: \(vm.questionsCount)")
        })
    }
}

#Preview {
    TestGameView(tests: [])
}
