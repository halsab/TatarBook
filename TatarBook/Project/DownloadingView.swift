import SwiftUI

struct DownloadingView: View {
    @EnvironmentObject private var appManager: AppManager

    var body: some View {
        VStack(spacing: 16) {
            if let failure = appManager.updateFailure {
                ContentUnavailableView("Мәгълүматны йөкләп булмады",
                    systemImage: failure == .network ? "wifi.exclamationmark" : "exclamationmark.triangle",
                    description: Text(failure.message))
                Button("Кабатларга") { appManager.updateConfig() }
                    .buttonStyle(.bordered)
            } else {
                ProgressView("Мәгълүмат йөкләнә…")
            }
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
        }
        .padding()
    }
}
