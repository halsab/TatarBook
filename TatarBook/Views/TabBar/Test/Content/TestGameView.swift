import SwiftUI

struct TestGameView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var vm = TestGameViewModel()
    @State private var confirmExit = false
    let tests: [Test]
    let mode: QuizMode

    private enum ScrollAnchor: Hashable { case top, feedback }

    var body: some View {
        Group {
            if vm.hasFinished {
                QuizResultView(score: vm.score, total: vm.questionsCount, mistakes: vm.mistakes,
                               onRetry: vm.retryMistakes, onDone: { dismiss() })
            } else if let round = vm.round {
                questionScreen(round)
            } else {
                ContentUnavailableView("Әлегә сораулар юк", systemImage: "list.number")
            }
        }
        // An attempt is a focused task, not another tab. The system bar is
        // restored automatically on pop; all exit paths pass the same check.
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle(vm.hasFinished ? "Нәтиҗә" : (vm.round?.testName ?? "Тест"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    if vm.needsExitConfirmation { confirmExit = true }
                    else { dismiss() }
                } label: {
                    Label("Ябарга", systemImage: "xmark")
                }
                .labelStyle(.iconOnly)
            }
        }
        .confirmationDialog("Тестны тәмамламыйча чыгаргамы?", isPresented: $confirmExit, titleVisibility: .visible) {
            Button("Чыгарга", role: .destructive) { dismiss() }
            Button("Дәвам итәргә", role: .cancel) {}
        } message: {
            Text("Бу омтылыштагы җаваплар сакланмаячак.")
        }
        .onAppear {
            #if DEBUG
            AppDebugLog.event("quiz", "session opened mode=\(mode.rawValue) tests=\(tests.count) questions=\(tests.reduce(0) { $0 + $1.questions.count })")
            #endif
            vm.start(tests: tests, mode: mode)
        }
        #if DEBUG
        .onChange(of: vm.hasFinished) { _, finished in
            AppDebugLog.event("quiz", finished ? "session completed" : "retry started")
        }
        .onDisappear { AppDebugLog.event("quiz", "session closed") }
        #endif
    }

    private func questionScreen(_ round: TestGameViewModel.Round) -> some View {
        let visit = vm.visitID
        return VStack(spacing: 0) {
            ProgressView(value: Double(vm.number), total: Double(vm.questionsCount)) {
                Text("\(vm.number)/\(vm.questionsCount)")
                    .contentTransition(.numericText(value: Double(vm.number)))
            }
            .progressViewStyle(TestProgressStyle())
            .accessibilityLabel("Сорау")
            .accessibilityValue(Text("\(vm.number)/\(vm.questionsCount)"))
            .padding(.horizontal)
            .padding(.vertical, 8)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        QuizQuestionContent(question: round.question)
                        ForEach(round.options) { option in
                            AnswerRowView(option: option,
                                          isSelected: round.selectedOptionID == option.id,
                                          isRevealed: vm.hasRevealedAnswer) {
                                withAnimation(AppMotion.change) {
                                    vm.select(optionID: option.id, visit: visit)
                                }
                            }
                        }
                        if vm.hasRevealedAnswer, let selected = round.selectedOption {
                            QuizFeedbackView(correct: selected.isCorrect, correctOption: round.correctOption, explanation: round.question.explanation)
                                .id(ScrollAnchor.feedback)
                        }
                    }
                    .padding()
                    .id(ScrollAnchor.top)
                }
                .modifier(QuizBottomBar {
                    HStack(spacing: 12) {
                        if vm.mode == .exam {
                            Button {
                                withAnimation(AppMotion.change) { vm.previous(visit: visit) }
                            } label: {
                                Label("Алдагы сорау", systemImage: "chevron.backward")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonBorderShape(.capsule)
                            .modifier(QuizSecondaryButtonStyle())
                            .disabled(!vm.canGoBack)
                        }
                        Button {
                            withAnimation(AppMotion.change) { vm.advance(visit: visit) }
                        } label: {
                            Text(vm.advanceTitle).frame(maxWidth: .infinity)
                        }
                        .buttonBorderShape(.capsule)
                        .modifier(QuizPrimaryButtonStyle())
                        .disabled(!vm.canAdvance)
                    }
                })
                .onChange(of: vm.position) { _, _ in
                    proxy.scrollTo(ScrollAnchor.top, anchor: .top)
                }
                .onChange(of: vm.hasRevealedAnswer) { _, revealed in
                    if revealed {
                        // Only the result and verified explanation are exposed
                        // after the explicit check; keep them reachable on
                        // long questions without displacing the pinned action.
                        withAnimation(AppMotion.change) { proxy.scrollTo(ScrollAnchor.feedback, anchor: .bottom) }
                    }
                }
            }
        }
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

#Preview { TestGameView(tests: [], mode: .learning) }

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
