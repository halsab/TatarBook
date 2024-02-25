//
//  BookView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI

struct BookView: View {

    @State private var book: Book = .init(version: "", conents: [])

    var body: some View {
        NavigationStack {
            ScrollView {
                ContentsView(book.conents)
            }
        }
        .onAppear {
            book = try! "TestBook".readJSON()
        }
    }
}

#Preview {
    BookView()
}
