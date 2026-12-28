//
//  DictionaryView.swift
//  TatarBook
//
//  Created by Ha Sab on 25.03.2022.
//

import SwiftUI

struct DictionaryView: View {
    
    @Environment(AppManager.self) private var appManager
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var vm = DictionaryViewModel()
    
    var body: some View {
        @Bindable var model = vm
        NavigationStack {
            DictionaryContentView(
                filteredWords: vm.filteredWords,
                searchQuery: $model.searchQuery,
                isSearching: vm.isSearching
            )
            .navigationTitle(Text("Сүзлек"))
            .navigationBarTitleDisplayMode(.inline)
            .modifier(BookNavigationBackground())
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
        .onChange(of: appManager.course?.manifest.file(.dictionary)?.sha256, initial: true) { _, _ in
            let words = appManager.course?.dictionary.content ?? []
            #if DEBUG
            AppDebugLog.event("dictionary", "index preparation requested words=\(words.count)")
            #endif
            vm.setWords(words)
        }
    }
    
    private var dictionaryNavigationLabel: some View {
        let title = Text("Сүзлек").foregroundColor(.primary)
        let count = vm.isSearching
            ? Text("Эзләү…").foregroundColor(.secondary)
            : Text(vm.filteredWords.count, format: .number).foregroundColor(.secondary)

        return Text("\(title) \(count)")
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .contentTransition(sizeClass == .regular && !vm.isSearching ? .numericText(value: Double(vm.filteredWords.count)) : .identity)
            .animation(sizeClass == .regular && !vm.isSearching ? AppMotion.fade : nil, value: vm.filteredWords.count)
    }

}

#Preview {
    DictionaryView()
        .environment(AppManager())
}
