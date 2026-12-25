//
//  SettingsView.swift
//  TatarBook
//
//  Created by halsab on 26.05.2022.
//

import SwiftUI

struct SettingsView: View {
    
    @EnvironmentObject var appManager: AppManager
    
    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    }
    
    var body: some View {
        NavigationView {
            VStack {
                Form {
                    Section {
                        ColorSchemePicker(colorScheme: $appManager.colorScheme)
                    } header: {
                        Text("Кушымтаның төс схемасы")
                            .font(.system(.footnote, design: .rounded))
                    }
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        Section {
                            TintColorPicker(tintColor: $appManager.tintColor)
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
                    }
                    #endif
                    Section("Мәгълүматны яңарту") {
                        if appManager.isLoading {
                            ProgressView("Яңартуларны тикшерү…")
                        } else if appManager.updateFailed {
                            Text("Мәгълүматны яңартып булмады. Сакланган мәгълүмат күрсәтелә.")
                                .foregroundStyle(.secondary)
                        }
                        if let lastSuccess = appManager.lastSuccess {
                            LabeledContent("Соңгы тикшерү", value: lastSuccess.formatted(date: .abbreviated, time: .shortened))
                        }
                        Button(appManager.updateFailed ? "Кабатларга" : "Яңартуларны тикшерергә") {
                            appManager.updateConfig()
                        }
                        .disabled(appManager.isLoading)
                    }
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
                // Versions of app and docs
                Text(
                """
                A(\(appVersion)) \
                B(\(appManager.readingVersion(for: .book))) \
                T(\(appManager.readingVersion(for: .test))) \
                D(\(appManager.readingVersion(for: .dictionary)))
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
        .navigationViewStyle(.stack)
    }
}

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
    }
}
