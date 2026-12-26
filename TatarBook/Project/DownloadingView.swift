import SwiftUI

struct DownloadingView: View {
    @Environment(AppManager.self) private var appManager

    var body: some View {
        if appManager.updateFailed {
            Button {
                appManager.updateConfig()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 48, height: 48)
            }
            .accessibilityLabel("Кабатларга")
        } else {
            ScaledProgressView()
        }
    }
}
