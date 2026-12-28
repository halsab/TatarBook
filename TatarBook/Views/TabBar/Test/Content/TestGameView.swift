import SwiftUI

struct TestGameView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppManager.self) private var app
    @State private var vm = TestGameViewModel()
    @State private var confirmExit = false
    @State private var wordScope: QuizWordScope?
    @State private var wordScopeInitialized = false
    let tests: [Test]
    let mode: QuizMode

    private enum ScrollAnchor: Hashable { case top }

    var body: some View {
        Group {
            if vm.hasFinished {
                QuizResultView(score: vm.score, total: vm.questionsCount, mistakes: vm.mistakes,
                               wordScope: wordScope, onRetry: vm.retryMistakes, onDone: { dismiss() })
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
        .modifier(BookNavigationBackground())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { closeButton }
        }
        .onAppear {
            #if DEBUG
            AppDebugLog.event("quiz", "session opened mode=\(mode.rawValue) tests=\(tests.count) questions=\(tests.reduce(0) { $0 + $1.questions.count })")
            #endif
            if !wordScopeInitialized {
                wordScopeInitialized = true
                // A route may already hold an older value snapshot when a new
                // course is installed. Never use newer curated links with it.
                if let course = app.course, tests.allSatisfy({ selected in
                    course.tests.content.first { $0.id == selected.id } == selected
                }) {
                    wordScope = QuizWordScope(course: course, color: app.tint == .monochrome ? .blue : app.tintColor)
                }
            }
            vm.start(tests: tests, mode: mode)
        }
        #if DEBUG
        .onChange(of: vm.hasFinished) { _, finished in
            AppDebugLog.event("quiz", finished ? "session completed" : "retry started")
        }
        .onDisappear { AppDebugLog.event("quiz", "session closed") }
        #endif
    }

    @ViewBuilder private var closeButton: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            confirmClose(Button(role: .close) { requestExit() })
        } else {
            confirmClose(oldCloseButton)
        }
        #else
        confirmClose(oldCloseButton)
        #endif
    }

    private var oldCloseButton: some View {
        Button("Ябарга", systemImage: "xmark", action: requestExit)
            .labelStyle(.iconOnly)
    }

    private func requestExit() {
        if vm.needsExitConfirmation { confirmExit = true }
        else { dismiss() }
    }

    private func confirmClose<V: View>(_ button: V) -> some View {
        button
            .accessibilityLabel("Ябарга")
            .confirmationDialog("Тестны тәмамламыйча чыгаргамы?", isPresented: $confirmExit, titleVisibility: .visible) {
                Button("Чыгарга", role: .destructive) { dismiss() }
                Button("Дәвам итәргә", role: .cancel) {}
            } message: {
                Text("Бу омтылыштагы җаваплар сакланмаячак.")
            }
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
                        QuizQuestionContent(question: round.question, wordScope: wordScope)
                            .id(round.question.id)
                        ForEach(round.options) { option in
                            AnswerRowView(option: option,
                                          isSelected: round.selectedOptionID == option.id,
                                          isRevealed: vm.hasRevealedAnswer) {
                                withAnimation(AppMotion.change) {
                                    vm.select(optionID: option.id, visit: visit)
                                }
                            }
                            .id(option.id)
                        }
                    }
                    .padding()
                    .id(ScrollAnchor.top)
                }
                .modifier(QuizBottomBar {
                    VStack(spacing: 4) {
                        if vm.hasRevealedAnswer, round.selectedOption?.isCorrect == false {
                            Label("Ялгыш җавап", systemImage: "xmark.circle.fill")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity)
                        }
                        HStack(spacing: 12) {
                            if vm.mode == .exam {
                                Button {
                                    withAnimation(AppMotion.change) { vm.previous(visit: visit) }
                                } label: {
                                    Label("Алдагы сорау", systemImage: "chevron.backward")
                                        .labelStyle(.iconOnly)
                                }
                                .buttonBorderShape(.capsule)
                                .modifier(NeutralActionButtonStyle())
                                .disabled(!vm.canGoBack)
                            }
                            Button {
                                withAnimation(AppMotion.change) { vm.advance(visit: visit) }
                            } label: {
                                Text(vm.advanceTitle).frame(maxWidth: .infinity)
                            }
                            .buttonBorderShape(.capsule)
                            .modifier(NeutralActionButtonStyle())
                            .disabled(!vm.canAdvance)
                        }
                    }
                })
                .onChange(of: vm.position) { _, _ in
                    proxy.scrollTo(ScrollAnchor.top, anchor: .top)
                }
                .onChange(of: vm.hasRevealedAnswer) { _, revealed in
                    if revealed, round.selectedOption?.isCorrect == false, let correct = round.correctOption {
                        // The correct option itself is the feedback; never duplicate the answer.
                        withAnimation(AppMotion.change) { proxy.scrollTo(correct.id, anchor: .center) }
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

#Preview { TestGameView(tests: [], mode: .learning).environment(AppManager()) }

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
