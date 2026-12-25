//
//  TatarBookApp.swift
//  TatarBook
//
//  Created by Ha Sab on 23.03.2022.
//

import SwiftUI

@main
struct TatarBookApp: App {
    
    @StateObject private var appManager = AppManager()
    
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if appManager.course == nil {
                    DownloadingView()
                } else {
                    TabBarView().id(appManager.source)
                }
            }
            .preferredColorScheme(appManager.colorScheme)
            .accentColor(appManager.tintColor)
            .tint(appManager.tintColor)
            .environmentObject(appManager)
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { appManager.refreshIfNeeded() }
            }
        }
    }
}
