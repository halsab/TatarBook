//
//  TestView.swift
//  TatarBook
//
//  Created by halsab on 28.03.2022.
//

import SwiftUI

struct TestView: View {
    
    @Environment(AppManager.self) private var appManager
    @State private var selectedTestIDs: Set<Test.ID> = []
    @State private var activeTests: [Test] = []
    @State private var isPlaying = false
    var body: some View {
        NavigationStack {
            TestContentView(
                tests: appManager.course?.tests.content ?? [],
                selectedTestIDs: $selectedTestIDs,
                onStart: { selection in
                    activeTests = selection
                    isPlaying = true
                }
            )
            .navigationDestination(isPresented: $isPlaying) {
                TestGameView(tests: activeTests)
            }
            .navigationTitle(Text("Тест"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .onChange(of: appManager.course?.manifest.file(.test)?.sha256) { _, _ in
            selectedTestIDs.formIntersection((appManager.course?.tests.content ?? []).map(\.id))
        }
    }
}

#Preview {
    TestView()
        .environment(AppManager())
}
