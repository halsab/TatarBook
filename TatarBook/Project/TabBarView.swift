import SwiftUI

struct TabBarView: View {
    @EnvironmentObject private var appManager: AppManager

    var body: some View {
        TabView {
            Tab("Китап", systemImage: "books.vertical") { BookView() }
            Tab("Тест", systemImage: "list.number") { TestView() }
            Tab("Сүзлек", systemImage: "textformat") { DictionaryView() }
            Tab("Көйләнеш", systemImage: "gear") { SettingsView() }
        }
        #if DEBUG
        .safeAreaInset(edge: .bottom) {
            if appManager.source == .dev, let failure = appManager.updateFailure {
                VStack(spacing: 4) {
                    Text("Dev: " + failure.message).font(.footnote)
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
