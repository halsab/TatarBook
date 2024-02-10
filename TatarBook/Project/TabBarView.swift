//
//  TabBarView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI

struct TabBarView: View {
    var body: some View {
        TabView {
            BookView()
                .tabItem { Label("Book", systemImage: "books.vertical.fill") }
            DictionaryView()
                .tabItem { Label("Dictionary", systemImage: "book.pages") }
        }
    }
}

#Preview {
    TabBarView()
}
