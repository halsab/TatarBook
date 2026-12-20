//
//  TestView.swift
//  TatarBook
//
//  Created by halsab on 28.03.2022.
//

import SwiftUI

struct TestView: View {
    
    @EnvironmentObject var appManager: AppManager
    @StateObject private var vm: TestViewModel
    let session: ReadingDataSession

    init(session: ReadingDataSession = ReadingDataSession(source: .prod)) {
        self.session = session
        _vm = StateObject(wrappedValue: TestViewModel(session: session))
    }
    
    var body: some View {
            NavigationView {
                MainContentView(
                    isLoading: $vm.isLoading,
                    showReloadButton: $vm.needData,
                    contentView: AnyView(
                        TestContentView(
                            tests: $vm.tests,
                            selectedTests: $vm.selectedTests
                        )
                    )
                ) {
                    updateIfNeed()
                }
                .navigationTitle(Text("Тест"))
                .navigationBarTitleDisplayMode(.inline)
            }
            .navigationViewStyle(.stack)
            .onAppear {
                updateIfNeed()
            }
        .onChange(of: appManager.readingVersion(for: .test)) { _ in updateIfNeed() }
        #if DEBUG
        .safeAreaInset(edge: .bottom) {
            if session.source == .dev && (vm.devLoadFailed || appManager.devConfigFailed) {
                VStack(spacing: 4) {
                    Text("Dev: мәгълүматны йөкләп булмады.")
                        .font(.footnote)
                    Button("Кабатларга") {
                        if appManager.devConfigFailed {
                            appManager.refreshDevReadingConfig()
                        }
                        if vm.devLoadFailed { updateIfNeed() }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(.regularMaterial)
            }
        }
        #endif
    }

    private func updateIfNeed() {
        appManager.updateReadingFileIfNeed(.test, session: session, currentVersion: vm.currentVersion,
                                           isNoInfo: vm.needData) { expectedVersion in
            vm.update(expectedVersion: expectedVersion) {
                let version = appManager.readingVersion(for: .test)
                return version.isEmpty ? nil : version
            }
        }
    }
}

struct TestView_Previews: PreviewProvider {
    static var previews: some View {
        TestView()
    }
}
