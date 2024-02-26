//
//  TabBarView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI

struct TabBarView: View {

    @StateObject private var navigation = NavigationStore<Route>()

    var body: some View {
        TabView {
            BookView()
                .tabItem { Label("Book", systemImage: "books.vertical.fill") }
                .environmentObject(navigation)
            DictionaryView()
                .tabItem { Label("Dictionary", systemImage: "book.pages") }
        }
    }
}

#Preview {
    TabBarView()
}
