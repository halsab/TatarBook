//
//  DictionaryView.swift
//  TatarBook
//
//  Created by Ha Sab on 25.03.2022.
//

import SwiftUI

struct DictionaryView: View {
    
    @EnvironmentObject var appManager: AppManager
    @StateObject private var vm = DictionaryViewModel()
    
    var body: some View {
        NavigationView {
            MainContentView(
                isLoading: $vm.isLoading,
                showReloadButton: $vm.needData,
                contentView: AnyView(
                    DictionaryContentView(
                        filteredWords: $vm.filteredWords,
                        searchQuery: $vm.searchQuery
                    )
                )
            ) {
                updateIfNeed()
            }
            .navigationTitle(Text("Сүзлек"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                #if compiler(>=6.2)
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .principal) {
                        dictionaryNavigationLabel
                    }
                    .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .principal) {
                        dictionaryNavigationLabel
                    }
                }
                #else
                ToolbarItem(placement: .principal) {
                    dictionaryNavigationLabel
                }
                #endif
            }
        }
        .navigationViewStyle(.stack)
        .onAppear {
            updateIfNeed()
        }
    }
    
    private var dictionaryNavigationLabel: some View {
        let title = Text("Сүзлек").foregroundColor(.primary)
        let count = Text(vm.filteredWords.count, format: .number).foregroundColor(.secondary)

        return Text("\(title) \(count)")
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .accessibilityLabel(Text("Сүзлек. Сүзләр саны"))
            .accessibilityValue(Text(vm.filteredWords.count, format: .number))
    }

    private func updateIfNeed() {
        appManager.updateFileIfNeed(.dictionary, vm.currentVersion, isNoInfo: vm.needData) {
            vm.update()
        }
    }
}

struct DictionaryView_Previews: PreviewProvider {
    static var previews: some View {
        DictionaryView()
    }
}
