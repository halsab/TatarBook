//
//  TextView.swift
//  TatarBook
//
//  Created by Ha Sab on 24.03.2022.
//

import SwiftUI

struct TextView: View {
    let textContent: TextContent
    var body: some View {
        VStack {
            if let title = textContent.title {
                BookMatchText(value: title)
                    .font(.system(.title3, design: .serif))
                    .padding(.horizontal, 40)
                    .frame(minHeight: 40)
                    .bold()
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 8)
            }
            
            if let texts = textContent.texts {
                VStack(alignment: .leading) {
                    if textContent.usesArabicLayout {
                        ArabicTextBlock(paragraphs: texts)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(texts.indices, id: \.self) { index in
                                BookMatchText(value: texts[index])
                                    .font(.system(.body, design: .serif))
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .leftToRight)
                    }
                    
                    if let footer = textContent.footer {
                        Divider()
                        BookMatchText(value: footer)
                            .font(.system(.callout, design: .serif))
                            .foregroundColor(.gray)
                    }
                }
            }
        }
    }
}

private struct ArabicTextBlock: View {
    let paragraphs: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(paragraphs.indices, id: \.self) { index in
                BookMatchText(value: paragraphs[index], verbatim: true)
                    .font(.system(.title2, design: .serif))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // Leading is visually right only inside the actual old-script content.
        .environment(\.layoutDirection, .rightToLeft)
    }
}

struct TextView_Previews: PreviewProvider {
    static var previews: some View {
        TextView(textContent: TextContent(
            title: "Text Title",
            texts: [
            	"Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua.",
                "Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat.",
                "Duis aute irure dolor in reprehenderit in voluptate velit esse cillum dolore eu fugiat nulla pariatur. Excepteur sint occaecat cupidatat non proident, sunt in culpa qui officia deserunt mollit anim id est laborum."
            ],
            footer: "Text Footer")
        )
        .preferredColorScheme(.dark)
    }
}
