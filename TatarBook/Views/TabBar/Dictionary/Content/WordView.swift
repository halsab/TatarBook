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
        let line = translations.isEmpty
            ? lemma
            : lemma + Text(verbatim: " — " + translations.joined(separator: "; "))
                .foregroundColor(.secondary)

        return line
            .font(.system(.body, design: .serif))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var historicalSpelling: some View {
        Text(.init(word.oldTatar))
            .font(.system(.title, design: .serif))
            .foregroundColor(.accentColor)
            .multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct WordView_Previews: PreviewProvider {
    static var previews: some View {
        WordView(word: Word(tatar: "tatar", oldTatar: "old tatar"))
    }
}
