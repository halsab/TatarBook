//
//  ListView.swift
//  TatarBook
//
//  Created by Ha Sab on 24.03.2022.
//

import SwiftUI

struct ListView: View {
    let textContent: TextContent
    var body: some View {
        VStack(alignment: .leading) {
            if let title = textContent.title {
                BookMatchText(value: title)
                    .bookField(.listTitle)
                    .font(.system(.headline, design: .serif))
                    .padding(.horizontal, 40)
                    .frame(minHeight: 40)
            }
            
            if let texts = textContent.texts {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(texts.indices, id: \.self) { index in
                        HStack {
                            VStack {
                                Circle()
                                    .frame(width: 8, height: 8)
                                    .foregroundStyle(.tint)
                                    .padding(.top)
                                Spacer()
                            }
                            BookMatchText(value: texts[index])
                                .bookField(.listItem(index))
                                .font(.system(.body, design: .serif))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                        if index != texts.count - 1 {
                            Divider()
                        }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity)
                .overlay { Rectangle().strokeBorder(.tint, lineWidth: 1) }
            }
            
            if let footer = textContent.footer {
                BookMatchText(value: footer)
                    .bookField(.listFooter)
                    .font(.system(.callout, design: .serif))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

#Preview {
    ListView(textContent: TextContent(
        title: "Исемлек",
        texts: ["Беренче", "Озынрак мисал", "Беренче"],
        footer: "Искәрмә"
    ))
    .preferredColorScheme(.dark)
    .padding()
}
