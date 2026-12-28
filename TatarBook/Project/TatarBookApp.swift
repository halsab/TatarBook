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
        ZStack {
            if appManager.course == nil {
                DownloadingView()
            } else {
                TabBarView(selection: Binding(
                    get: { selection },
                    set: { selected in
                        guard selected != selection else { return }
                        // Cancel before changing the visible tab, not in a later
                        // onChange callback racing a completed network request.
                        appManager.setSettingsVisible(windowID, selected == .settings)
                        selection = selected
                        #if DEBUG
                        AppDebugLog.event("navigation", "tab selected: \(selected)")
                        #endif
                    }
                )).id(appManager.source)
            }
        }
        .task { appManager.startOnce() }
        .onDisappear { appManager.setSettingsVisible(windowID, false) }
    }
}
