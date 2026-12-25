//
//  TestGameView.swift
//  TatarBook
//
//  Created by halsab on 31.03.2022.
//

import SwiftUI

struct TestGameView: View {
    
    @Environment(\.presentationMode) var presentationMode
    @StateObject private var vm = TestGameViewModel()
    private let tests: Set<Test>
    
    init(tests: Set<Test>) {
        self.tests = tests
    }
    
    var body: some View {
        ScrollView {
            if let round = vm.round {
                VStack {
                    ZStack {
                        ProgressBar(progress: .constant(CGFloat(round.number) / CGFloat(vm.questionsCount)),
                                    color: .accentColor)
                        Text("\(round.number)/\(vm.questionsCount)")
                            .padding(.vertical, 8)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(.secondary)
                            .contentTransition(.numericText(value: Double(round.number)))
                    }
                    .padding([.horizontal, .top])

                    VStack {
                        Text(round.question.text)
                            .font(.system(.headline, design: .serif))
                            .multilineTextAlignment(.center)
                            .padding()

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
                            .padding(.horizontal)
                        }
                    }
                    .id(round.id)
                    .transition(.opacity)

                    if round.selectedOptionID != nil {
                        Button {
                            withAnimation(AppMotion.change) {
                                vm.nextQuestion(roundID: round.id)
                            }
                        } label: {
                            Text(round.number == vm.questionsCount ? "Тәмамларга" : "Киләсе сорау")
                                .capsuleButtonStyle()
                                .padding()
                        }
                        .transition(.opacity)
                    }
                    Spacer()
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { vm.start(tests: tests) }
        .alert("Тест тәмам!", isPresented: $vm.gameOver, actions: {
            Button("Яхшы", role: .cancel) {
                presentationMode.wrappedValue.dismiss()
            }
        }, message: {
            Text("Дөрес җаваплар: \(vm.score)\nБарлыгы сораулар: \(vm.questionsCount)")
        })
    }
}

struct TestGameView_Previews: PreviewProvider {
    static var previews: some View {
        TestGameView(tests: [])
    }
}
