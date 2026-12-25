//
//  TatarBookApp.swift
//  TatarBook
//
//  Created by Ha Sab on 23.03.2022.
//

import SwiftUI

@main
struct TatarBookApp: App {
    @State private var appManager = AppManager()

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .preferredColorScheme(appManager.colorScheme)
                .tint(appManager.tintColor)
                .environment(appManager)
        }
    }
}

private struct AppRootView: View {
    @Environment(AppManager.self) private var appManager
    @State private var selection: AppTab = .book
    @State private var windowID = UUID()

    var body: some View {
        Group {
            if appManager.isOpening || appManager.course == nil {
                DownloadingView()
            } else {
                TabBarView(selection: $selection).id(appManager.source)
            }
        }
        .task { appManager.startOnce() }
        .onChange(of: selection, initial: true) { _, selected in
            appManager.setSettingsVisible(windowID, selected == .settings)
        }
        .onDisappear { appManager.setSettingsVisible(windowID, false) }
    }
}
