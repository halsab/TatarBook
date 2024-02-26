//
//  BookView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI

struct BookView: View {

    @State private var book: Book?

    var body: some View {
        NavigationStack {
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
        .onAppear {
            book = try? "TestBook".readJSON()
        }
    }
}

#Preview {
    BookView()
}
