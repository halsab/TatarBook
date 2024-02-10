//
//  TextView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI

struct TextView: View {

    private let text: String
    private let style: Font.TextStyle
    private let weight: Font.Weight
    private let color: Color
    private let lineLimit: Int?

    init(
        _ text: String,
        style: Font.TextStyle,
        weight: Font.Weight = .medium,
        color: Color = .text.primary,
        lineLimit: Int? = nil
    ) {
        self.text = text
        self.style = style
        self.weight = weight
        self.color = color
        self.lineLimit = lineLimit
    }

    var body: some View {
        Text(text)
            .font(.app(style, weight: weight))
            .foregroundStyle(color)
            .lineLimit(lineLimit)
    }
}

#Preview {
    TextView("Test text", style: .body)
}
