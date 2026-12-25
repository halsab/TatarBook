//
//  DictionaryView.swift
//  TatarBook
//
//  Created by Ha Sab on 25.03.2022.
//

import SwiftUI

struct DictionaryView: View {
    
    @EnvironmentObject var appManager: AppManager
    @Environment(\.horizontalSizeClass) private var sizeClass
    @StateObject private var vm = DictionaryViewModel()
    
    var body: some View {
        NavigationView {
            MainContentView(
                isLoading: .constant(false),
                showReloadButton: .constant(appManager.course == nil),
                contentView: AnyView(
                    DictionaryContentView(
                        filteredWords: $vm.filteredWords,
                        searchQuery: $vm.searchQuery
                    )
                )
            ) {
                appManager.updateConfig()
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
        .onChange(of: appManager.course?.manifest.file(.dictionary)?.sha256, initial: true) { _, _ in
            vm.setWords(appManager.course?.dictionary.content ?? [])
        }
    }
    
    private var dictionaryNavigationLabel: some View {
        let title = Text("Сүзлек").foregroundColor(.primary)
        let count = Text(vm.filteredWords.count, format: .number).foregroundColor(.secondary)

        return Text("\(title) \(count)")
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .contentTransition(sizeClass == .regular ? .numericText(value: Double(vm.filteredWords.count)) : .identity)
            .animation(sizeClass == .regular ? AppMotion.fade : nil, value: vm.filteredWords.count)
            .accessibilityLabel(Text("Сүзлек. Сүзләр саны"))
            .accessibilityValue(Text(vm.filteredWords.count, format: .number))
    }

}

struct DictionaryView_Previews: PreviewProvider {
    static var previews: some View {
        DictionaryView()
    }
}
