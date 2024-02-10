//
//  ListView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI

struct ListView: View {

    private let rows: [String]

    init(_ rows: [String]) {
        self.rows = rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows, id: \.self) { row in
                HStack(alignment: .top, spacing: 8) {
                    TextView("-", style: .body)
                    TextView(row, style: .body)
                }
            }
        }
        .padding()
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.text.primary, lineWidth: 2)
        )
    }
}

#Preview {
    ListView([
        "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua.",
        "Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat.",
        "Duis aute irure dolor in reprehenderit in voluptate velit esse cillum dolore eu fugiat nulla pariatur.",
        "Excepteur sint occaecat cupidatat non proident, sunt in culpa qui officia deserunt mollit anim id est laborum."
    ])
}
