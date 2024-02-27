//
//  BookView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI

struct BookView: View {

    @EnvironmentObject var navigation: NavigationStore<Route>
    @AppStorage(SceneStorageKey.navigation.rawValue) private var path: Data?
    @State private var book: Book?

    var body: some View {
        NavigationStack(path: $navigation.path) {
            Group {
                if let book {
                    ScrollView {
                        ContentsView(book.conents)
                    }
                } else {
                    Text("Failed to load book")
                        .foregroundStyle(.red)
                        .bold()
                }
            }
            .navigationTitle("Book")
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .bookPage(let contents):
                    ContentsView(contents)
                }
            }
            .toolbar {
                if let path {
                    ToolbarItem(placement: .bottomBar) {
                        Button {
                            navigation.restore(from: path)
                        } label: {
                            Text("Continue reading")
                                .underline()
                        }
                    }
                }
            }
        }
        .task {
            book = try? "TestBook".readJSON()
        }
        .sheet(isPresented: $navigation.showTableOfContents) {
            TableOfContentsView()
        }
    }
}

#Preview {
    BookView()
        .environmentObject(NavigationStore<Route>())
}
