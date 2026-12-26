import SwiftUI

struct TestGameView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var vm = TestGameViewModel()
    let tests: [Test]

    private enum ScrollAnchor: Hashable { case top }

    var body: some View {
        @Bindable var model = vm
        ScrollViewReader { proxy in
            ScrollView {
                if let round = vm.round {
                    VStack(spacing: 16) {
                        ProgressView(value: Double(round.number), total: Double(vm.questionsCount)) {
                            Text("\(round.number)/\(vm.questionsCount)")
                                .contentTransition(.numericText(value: Double(round.number)))
                        }
                        .progressViewStyle(TestProgressStyle())
                        .accessibilityLabel("Сорау")
                        .accessibilityValue(Text("\(round.number)/\(vm.questionsCount)"))

                        VStack(spacing: 16) {
                            Text(verbatim: round.question.text)
                                .font(.system(.headline, design: .serif))
                                .multilineTextAlignment(.center)
                                .accessibilityAddTraits(.isHeader)

                            ForEach(round.options) { option in
                                AnswerRowView(
                                    answer: option.text,
                                    isSelected: round.selectedOptionID == option.id,
                                    isCorrect: option.isCorrect,
                                    isRevealed: round.selectedOptionID != nil
                                ) {
                                    withAnimation(AppMotion.change) {
                                        vm.select(optionID: option.id, roundID: round.id)
                                    }
                                }
                            }

                            if round.selectedOptionID != nil && !vm.hasFinished {
                                Button {
                                    withAnimation(AppMotion.change) {
                                        vm.nextQuestion(roundID: round.id)
                                    }
                                } label: {
                                    Text(round.number == vm.questionsCount ? "Тәмамларга" : "Киләсе сорау")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .id(round.id)
                    }
                    .padding()
                    .id(ScrollAnchor.top)
                } else {
                    ContentUnavailableView("Әлегә сораулар юк", systemImage: "list.number")
                }
            }
            .onChange(of: vm.round?.id) { _, id in
                guard id != nil else { return }
                // Keep the bar's identity stable so its value can animate,
                // while returning to the start of each new question.
                proxy.scrollTo(ScrollAnchor.top, anchor: .top)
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

// Retains the original rounded, tinted progress design, using SwiftUI's
// ProgressView configuration for the value and label.
private struct TestProgressStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        let progress = CGFloat(configuration.fractionCompleted ?? 0)
        let shape = RoundedRectangle(cornerRadius: 8)

        return ZStack {
            if let label = configuration.label {
                label
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background {
            GeometryReader { proxy in
                shape
                    .fill(.tint.opacity(0.3))
                    .frame(width: proxy.size.width * progress)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .overlay {
            shape.strokeBorder(.tint.opacity(0.3), lineWidth: 2)
        }
        .animation(AppMotion.change, value: progress)
    }
}

#Preview {
    TestGameView(tests: [])
}

#Preview("Progress") {
    VStack(spacing: 16) {
        ForEach([1, 3, 6], id: \.self) { number in
            ProgressView(value: Double(number), total: 6) {
                Text("\(number)/6")
            }
            .progressViewStyle(TestProgressStyle())
        }
    }
    .padding()
}
