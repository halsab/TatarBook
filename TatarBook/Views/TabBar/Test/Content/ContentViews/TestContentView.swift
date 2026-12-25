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
        return VStack {
            Text("Узарга теләгән тестларны сайлагыз")
                .font(.system(.body, design: .serif))
                .foregroundColor(.secondary)
            ScrollView {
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
            Spacer()
            if !selection.isEmpty {
                NavigationLink {
                    TestGameView(tests: selection)
                } label: {
                    Text(.init("Тестны башларга (\(selection.count)/\(tests.count))"))
                        .font(.system(.title3, design: .serif))
                        .bold()
                        .frame(maxWidth: .infinity)
                        .padding(8)
                }
                .buttonStyle(BorderedButtonStyle())
                .padding([.horizontal, .bottom])
                .padding(.top, 8)
            }
        }
    }
}

struct TestContentView_Previews: PreviewProvider {
    @State private static var selectedTestIDs: Set<Test.ID> = []
    static var previews: some View {
        TestContentView(tests: [], selectedTestIDs: $selectedTestIDs)
    }
}
