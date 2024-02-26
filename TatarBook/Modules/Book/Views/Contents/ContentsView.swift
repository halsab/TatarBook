//
//  ContentsView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI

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
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    navigation.popToRoot()
                } label: {
                    Text("Root")
                }
            }
            if !navigation.path.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        navigation.path.removeLast()
                    } label: {
                        Image(systemName: "arrowshape.turn.up.backward")
                    }
                }
            }
        }
        .onAppear {
            print("navigation.path", navigation.path)
            if !navigation.path.isEmpty {
                path = navigation.encoded()
                print("path changed", path!.count)
            }
        }
    }
}

#Preview {
    ContentsView([
        .body(text: "Body text")
    ]).environmentObject(NavigationStore<Route>())
}
