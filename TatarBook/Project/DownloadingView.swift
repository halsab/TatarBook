import SwiftUI

struct DownloadingView: View {
    @EnvironmentObject var appManager: AppManager

    var body: some View {
        Group {
            if appManager.updateFailed {
                LoadButton { appManager.updateConfig() }
                #if DEBUG
                if appManager.source == .prod {
                    Button("Dev") { appManager.selectReadingSource(.dev) }
                }
                #endif
            } else {
                ScaledProgressView()
            }
        }
        .onAppear { appManager.updateConfig() }
    }
}
