//
//  SettingsView.swift
//  TatarBook
//
//  Created by halsab on 26.05.2022.
//

import SwiftUI

struct SettingsView: View {
    
    @Environment(AppManager.self) private var appManager
    
    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    }
    
    var body: some View {
        @Bindable var appManager = appManager
        NavigationStack {
            VStack {
                Form {
                    Section {
                        ColorSchemePicker(scheme: $appManager.scheme)
                    } header: {
                        Text("Кушымтаның төс схемасы")
                            .font(.system(.footnote, design: .rounded))
                    }
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        Section {
                            TintColorPicker(tint: $appManager.tint)
                        }
                    }
                    #if DEBUG
                    Section {
                        Picker(selection: Binding(
                            get: { appManager.source },
                            set: { appManager.selectReadingSource($0) }
                        )) {
                            Text("Prod").tag(ReadingDataSource.prod)
                            Text("Dev").tag(ReadingDataSource.dev)
                        } label: {
                            Text("Мәгълүмат чыганагы")
                                .font(.system(.body, design: .rounded))
                        }
                        .pickerStyle(.menu)
                        if appManager.updateFailed {
                            Text("Мәгълүматны яңартып булмады.")
                                .foregroundStyle(.secondary)
                            Button("Кабатларга") { appManager.updateConfig() }
                        }
                    }
                    #endif
                    Section {
                        VStack(spacing: 8) {
                            Text("Бу кушымта «Иман» нәшрияте тарафыннан бастыралган «Иске татар имлясы буенча дәреслек» нигезендә ясалды.")
                            Text("Китапны төзүче: «Мөхәммәдия» мәдрәсәсе мөгаллиме, Апанай мәчетенең имамы, Әхмәт хәзрәт Сабыр.")
                            Text("Бастыру өчен җаваплы: тарих фәннәре кандидаты Нияз хәзрәт Сабиров.")
                        }
                        .font(.system(.callout, design: .rounded))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    }
                }
                .modifier(BookNavigationBackground())
                // Versions of app and docs
                Text(
                """
                A(\(appVersion)) \
                B(\(appManager.readingVersion(for: .book))) \
                T(\(appManager.readingVersion(for: .test))) \
                D(\(appManager.readingVersion(for: .dictionary))) \
                R(\(appManager.readingVersion(for: .library)))
                """
                )
                .font(.system(.footnote, design: .monospaced))
                .foregroundColor(.secondary)
                .padding([.horizontal, .bottom])
                .multilineTextAlignment(.center)
            }
            .navigationTitle(Text("Көйләнеш"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

#Preview {
    SettingsView().environment(AppManager())
}
