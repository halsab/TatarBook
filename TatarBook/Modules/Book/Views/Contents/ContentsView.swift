//
//  ContentsView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI

struct ContentsView: View {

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
    }
}

#Preview {
    ContentsView([
        .body(text: "Body text")
    ])
}
