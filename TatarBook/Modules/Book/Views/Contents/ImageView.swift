//
//  ImageView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI

struct ImageView: View {

    private let url: String
    private let height: CGFloat = 200

    init(url: String) {
        self.url = url
    }

    var body: some View {
        AsyncImage(
            url: URL(string: url),
            content: { image in
                image
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, minHeight: height, idealHeight: height, maxHeight: height)
                    .background(Color.red)
            },
            placeholder: {
                Color.secondary
                    .frame(maxWidth: .infinity, minHeight: height, idealHeight: height, maxHeight: height)
            }
        )
    }
}

#Preview {
    ImageView(url: "https://www.hackingwithswift.com/img/books/quick-start/swiftui/how-to-draw-a-border-around-a-view-4~dark@2x.png")
}
