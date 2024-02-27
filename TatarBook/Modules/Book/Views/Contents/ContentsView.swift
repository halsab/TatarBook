//
//  ContentsView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI
import OSLog

struct ContentsView: View {

    @EnvironmentObject var navigation: NavigationStore<Route>
    @AppStorage(SceneStorageKey.navigation.rawValue) private var path: Data?

    private let contents: [BookContent]

    init(_ contents: [BookContent]) {
        self.contents = contents
    }

    var body: some View {
        VStack {
            ForEach(contents, id: \.self) {
                ContentView($0)
            }
        }
        .navigationBarBackButtonHidden()
        .toolbar {
            if !navigation.path.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        navigation.path.removeLast()
                    } label: {
                        Image(systemName: "arrowshape.turn.up.backward")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    navigation.showTableOfContents.toggle()
                } label: {
                    Image(systemName: "list.dash")
                }
            }
        }
        .onAppear(perform: saveCurrentPath)
    }

    private func saveCurrentPath() {
        if !navigation.path.isEmpty {
            path = navigation.encoded()
        }
    }
}

#Preview {
    ContentsView([
        .body(text: "Body text")
    ]).environmentObject(NavigationStore<Route>())
}
