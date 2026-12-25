//
//  TestView.swift
//  TatarBook
//
//  Created by halsab on 28.03.2022.
//

import SwiftUI

struct TestView: View {
    
    @EnvironmentObject var appManager: AppManager
    @State private var selectedTestIDs: Set<Test.ID> = []
    var body: some View {
            NavigationView {
                TestContentView(
                    tests: appManager.course?.tests.content ?? [],
                    selectedTestIDs: $selectedTestIDs
                )
                .navigationTitle(Text("Тест"))
                .navigationBarTitleDisplayMode(.inline)
            }
            .navigationViewStyle(.stack)
        .onChange(of: appManager.course?.manifest) { _, _ in
            selectedTestIDs.formIntersection((appManager.course?.tests.content ?? []).map(\.id))
        }
        #if DEBUG
        .safeAreaInset(edge: .bottom) {
            if appManager.updateFailed && appManager.source == .dev {
                VStack(spacing: 4) {
                    Text("Dev: мәгълүматны йөкләп булмады.").font(.footnote)
                    Button("Кабатларга") { appManager.updateConfig() }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(.regularMaterial)
            }
        }
        #endif
    }
}

struct TestView_Previews: PreviewProvider {
    static var previews: some View {
        TestView()
    }
}
