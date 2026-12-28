//
//  TextView.swift
//  TatarBook
//
//  Created by Ha Sab on 24.03.2022.
//

import SwiftUI

struct TextView: View {
    let textContent: TextContent
    var verbatim = false
    var scriptAwareLines = false
    var body: some View {
        VStack {
            if let title = textContent.title {
                BookMatchText(value: title)
                    .bookField(.textTitle)
                    .font(.system(.title3, design: .serif))
                    .padding(.horizontal, 40)
                    .frame(minHeight: 40)
                    .bold()
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 8)
            }
            
            VStack(alignment: .leading) {
                if let texts = textContent.texts, !texts.isEmpty {
                    if textContent.usesArabicLayout {
                        ArabicTextBlock(paragraphs: texts)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(texts.indices, id: \.self) { index in
                                paragraph(texts[index], index: index)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .leftToRight)
                    }
                }

                if let footer = textContent.footer {
                    if textContent.texts?.isEmpty == false { Divider() }
                    BookMatchText(value: footer)
                        .bookField(.textFooter)
                        .font(.system(.callout, design: .serif))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func paragraph(_ value: String, index: Int) -> some View {
        if scriptAwareLines, value.contains("\n") {
            let runs = TextContent.scriptRuns(value)
            if runs.contains(where: \.isArabic) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(runs.indices, id: \.self) { i in
                        if runs[i].isArabic {
                            ArabicTextBlock(paragraphs: [runs[i].text])
                        } else {
                            ordinaryParagraph(runs[i].text, index: index)
                        }
                    }
                }
            } else {
                ordinaryParagraph(value, index: index)
            }
        } else {
            ordinaryParagraph(value, index: index)
        }
    }

    private func ordinaryParagraph(_ value: String, index: Int) -> some View {
        BookMatchText(value: value, verbatim: verbatim)
            .bookField(.textParagraph(index))
            .font(.system(.body, design: .serif))
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

}

private struct ArabicTextBlock: View {
    let paragraphs: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(paragraphs.indices, id: \.self) { index in
                BookMatchText(value: paragraphs[index], verbatim: true, paragraph: index)
                    .bookField(.textParagraph(index))
                    .font(.system(.title2, design: .serif))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // Leading is visually right only inside the actual old-script content.
        .environment(\.layoutDirection, .rightToLeft)
    }
}

#Preview("Text and independent footer") {
    VStack(spacing: 16) {
        TextView(textContent: TextContent(
            title: "Текст",
            texts: ["Мисал өчен җөмлә."],
            footer: "Искәрмә"
        ))
        TextView(textContent: TextContent(title: nil, texts: nil, footer: "Аерым искәрмә"))
        TextView(textContent: TextContent(title: nil, texts: ["بِسْمِ اللَّهِ"], footer: nil, style: "arabic"))
    }
    .padding()
    .preferredColorScheme(.dark)
}
