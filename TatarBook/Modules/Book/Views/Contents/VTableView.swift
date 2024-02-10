//
//  VTableView.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import SwiftUI

struct VTableView: View {

    private let contents: [TableContent]

    init(_ contents: [TableContent]) {
        self.contents = contents
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(contents, id: \.self) { content in
                HStack {
                    if let head = content.head {
                        TextView(head, style: .body, lineLimit: 1)
                    }
                    HStack {
                        ForEach(content.rows, id: \.self) { row in
                            TextView(row, style: .body, lineLimit: 1)
                        }
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.text.primary, lineWidth: 2)
        )
    }
}

#Preview {
    VTableView((0..<5).map {
        .init(head: "Head \($0)", rows: (0..<[1,2,3,4,5,6].randomElement()!).map { "Row \($0)" })
    })
}
