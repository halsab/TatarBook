//
//  BookView.swift
//  TatarBook
//
//  Created by Ha Sab on 23.03.2022.
//

import SwiftUI

struct BookView: View {
    
    @EnvironmentObject var appManager: AppManager
    var body: some View {
        NavigationView {
            MainContentView(
                isLoading: .constant(appManager.isLoading && appManager.course == nil),
                showReloadButton: .constant(appManager.course == nil),
                contentView: AnyView(BookContentView(contents: .constant(appManager.course?.book.content ?? [])))
            ) {
                appManager.updateConfig()
            }
        }
        .navigationViewStyle(.stack)
        #if DEBUG
        .safeAreaInset(edge: .bottom) {
            if appManager.updateFailed && appManager.source == .dev {
                VStack(spacing: 4) {
                    Text("Dev: мәгълүматны йөкләп булмады.").font(.footnote)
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

struct BookView_Previews: PreviewProvider {
    static var previews: some View {
        BookView()
    }
}
