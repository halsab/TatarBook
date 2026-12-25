//
//  TestContentView.swift
//  TatarBook
//
//  Created by halsab on 02.06.2022.
//

import SwiftUI

struct TestContentView: View {
    let tests: [Test]
    @Binding var selectedTestIDs: Set<Test.ID>
    let onStart: ([Test]) -> Void

    private var selectedTests: [Test] {
        tests.filter { selectedTestIDs.contains($0.id) }
    }
    var body: some View {
        if tests.isEmpty {
            ContentUnavailableView("Әлегә тестлар юк", systemImage: "list.number")
        } else {
            testList
        }
    }

    private var testList: some View {
        let selection = selectedTests
        let questionCount = selection.reduce(0) { $0 + $1.questions.count }
        return VStack {
            Text("Узарга теләгән тестларны сайлагыз")
                .font(.system(.body, design: .serif))
                .foregroundColor(.secondary)
            ScrollView {
                LazyVStack {
                    ForEach(tests) { test in
                        TestSelectionRowView(
                            test: test,
                            isSelected: selectedTestIDs.contains(test.id)
                        ) {
                            if selectedTestIDs.contains(test.id) {
                                selectedTestIDs.remove(test.id)
                            } else {
                                selectedTestIDs.insert(test.id)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.top, 8)
                    }
                }
            }
            VStack(spacing: 8) {
                Text("Сайланган тестлар: \(selection.count)/\(tests.count) · Сораулар: \(questionCount)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    onStart(selection)
                } label: {
                    Text("Тестны башларга")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selection.isEmpty)
            }
            .padding([.horizontal, .bottom])
            .padding(.top, 8)
        }
    }
}

#Preview {
    TestContentView(tests: [], selectedTestIDs: .constant([]), onStart: { _ in })
}
