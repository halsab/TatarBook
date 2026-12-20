//
//  BookView.swift
//  TatarBook
//
//  Created by Ha Sab on 23.03.2022.
//

import SwiftUI

struct BookView: View {
    
    @EnvironmentObject var appManager: AppManager
    @StateObject private var vm: BookViewModel
    let session: ReadingDataSession

    init(session: ReadingDataSession = ReadingDataSession(source: .prod)) {
        self.session = session
        _vm = StateObject(wrappedValue: BookViewModel(session: session))
    }
    
    var body: some View {
        NavigationView {
            MainContentView(
                isLoading: $vm.isLoading,
                showReloadButton: $vm.needData,
                contentView: AnyView(BookContentView(contents: $vm.contents))
            ) {
                updateIfNeed()
            }
        }
        .navigationViewStyle(.stack)
        .onAppear {
            updateIfNeed()
        }
        .onChange(of: appManager.readingVersion(for: .book)) { _ in updateIfNeed() }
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
        appManager.updateReadingFileIfNeed(.book, session: session, currentVersion: vm.currentVersion,
                                           isNoInfo: vm.needData) { expectedVersion in
            vm.update(expectedVersion: expectedVersion) {
                let version = appManager.readingVersion(for: .book)
                return version.isEmpty ? nil : version
            }
        }
    }
}

struct BookView_Previews: PreviewProvider {
    static var previews: some View {
        BookView()
    }
}
