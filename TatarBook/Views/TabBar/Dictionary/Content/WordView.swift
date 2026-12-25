//
//  WordView.swift
//  TatarBook
//
//  Created by halsab on 02.06.2022.
//

import SwiftUI

struct WordView: View {
    let word: Word
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    lemmaAndTranslation
                    historicalSpelling
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    lemmaAndTranslation
                    Spacer(minLength: 8)
                    historicalSpelling
                }
            }

            if let explanation = word.explanationTt?.trimmingCharacters(in: .whitespacesAndNewlines),
               !explanation.isEmpty {
                Text(verbatim: explanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lemmaAndTranslation: some View {
        let translations = (word.ru ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let lemma = Text(verbatim: word.tatar).foregroundColor(.primary)
        let translation = Text(verbatim: translations.joined(separator: "; "))
            .foregroundColor(.secondary)
        let line = translations.isEmpty ? lemma : Text("\(lemma) — \(translation)")

        return line
            .font(.system(.body, design: .serif))
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var historicalSpelling: some View {
        if let reading = word.visibleReadingTt {
            VStack(alignment: .trailing, spacing: 4) {
                historicalWord
                Text(verbatim: "[" + reading + "]")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .environment(\.layoutDirection, .leftToRight)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(Text("Укылышы: \(reading)"))
                    .textSelection(.enabled)
            }
        } else {
            historicalWord
        }
    }

    private var historicalWord: some View {
        Text(verbatim: word.oldTatar)
            .font(.system(.title, design: .serif))
            .foregroundColor(.accentColor)
            .multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }
}

struct WordView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            WordView(word: Word(id: "example", tatar: "tatar", oldTatar: "old tatar"))
                .previewLayout(.sizeThatFits)
            WordView(word: Word(id: "example", tatar: "белем", oldTatar: "عِلْم", ru: ["знание"], explanationTt: "Кеше туплаган мәгълүмат.", readingTt: "гыйлем"))
                .frame(width: 320)
                .previewLayout(.sizeThatFits)
            WordView(word: Word(id: "example", tatar: "тереклек суы", oldTatar: "آب حيات", ru: ["живая вода", "вода бессмертия"], readingTt: "аб-и хәят"))
                .frame(width: 320)
                .environment(\.dynamicTypeSize, .accessibility2)
                .previewLayout(.sizeThatFits)
        }
    }
}
