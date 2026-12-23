//
//  TestView.swift
//  TatarBook
//
//  Created by halsab on 28.03.2022.
//

import SwiftUI

struct TestView: View {
    
    @EnvironmentObject var appManager: AppManager
    @StateObject private var vm = TestViewModel()
    var body: some View {
            NavigationView {
                MainContentView(
                    isLoading: .constant(appManager.isLoading && appManager.course == nil),
                    showReloadButton: .constant(appManager.course == nil),
                    contentView: AnyView(
                        TestContentView(
                            tests: .constant(appManager.course?.tests.content ?? []),
                            selectedTests: $vm.selectedTests
                        )
                    )
                ) {
                    appManager.updateConfig()
                }
                .navigationTitle(Text("Тест"))
                .navigationBarTitleDisplayMode(.inline)
            }
            .navigationViewStyle(.stack)
        .onChange(of: appManager.course?.manifest) { _, _ in
            vm.selectedTests.formIntersection(appManager.course?.tests.content ?? [])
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
