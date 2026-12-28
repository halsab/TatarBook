import SwiftUI

enum AppTab: Hashable {
    case book, reading, test, dictionary, settings
}

struct TabBarView: View {
    @Binding var selection: AppTab

    var body: some View {
        TabView(selection: $selection) {
            Tab("Китап", systemImage: "books.vertical", value: .book) { BookView() }
            Tab("Уку", systemImage: "book", value: .reading) { LibraryView() }
            Tab("Тест", systemImage: "list.number", value: .test) { TestView() }
            Tab("Сүзлек", systemImage: "textformat", value: .dictionary) { DictionaryView() }
            Tab("Көйләнеш", systemImage: "gear", value: .settings) { SettingsView() }
        }
    }
}
