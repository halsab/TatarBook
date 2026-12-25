import SwiftUI

struct DownloadingView: View {
    @EnvironmentObject var appManager: AppManager

    var body: some View {
        VStack(spacing: 16) {
            if appManager.updateFailed {
                ContentUnavailableView("Мәгълүматны йөкләп булмады", systemImage: "wifi.exclamationmark",
                    description: Text("Интернетка тоташуны тикшерегез һәм кабатлагыз."))
                LoadButton { appManager.updateConfig() }
                #if DEBUG
                Picker("Мәгълүмат чыганагы", selection: Binding(
                    get: { appManager.source },
                    set: { appManager.selectReadingSource($0) }
                )) {
                    Text("Prod").tag(ReadingDataSource.prod)
                    Text("Dev").tag(ReadingDataSource.dev)
                }
                .pickerStyle(.segmented)
                #endif
            } else {
                ScaledProgressView()
            }
        }
        .padding()
        .onAppear { appManager.updateConfig() }
    }
}
