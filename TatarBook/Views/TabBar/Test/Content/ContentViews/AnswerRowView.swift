//
//  AnswerRowView.swift
//  TatarBook
//
//  Created by halsab on 31.03.2022.
//

import SwiftUI

struct AnswerRowView: View {
    let answer: String
    let isSelected: Bool
    let isCorrect: Bool
    let isRevealed: Bool
    let onSelect: () -> Void

    private var feedback: Color? {
        guard isRevealed else { return nil }
        if isCorrect { return .green }
        return isSelected ? .red : nil
    }

    var body: some View {
        if isRevealed {
            row
                .accessibilityElement(children: .combine)
                .accessibilityValue(Text(resultDescription))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            Button(action: onSelect) { row }
                .buttonStyle(.plain)
        }
    }

    private var resultDescription: String {
        if isSelected { return isCorrect ? "Сайланган, дөрес җавап" : "Сайланган, ялгыш җавап" }
        return isCorrect ? "Дөрес җавап" : "Ялгыш җавап"
    }

    private var row: some View {
        HStack(spacing: 0) {
            Image(systemName: feedback == nil ? "circle" : (isCorrect ? "checkmark.circle" : "xmark.circle"))
                .foregroundColor(feedback)
                .padding()
                .accessibilityHidden(true)

            Text(verbatim: answer)
                .font(.system(.body, design: .serif))
                .foregroundColor(.primary)
                .padding([.top, .bottom, .trailing])
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
        }
        .background(feedback?.opacity(0.3) ?? .clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(.secondary, lineWidth: 2)
        }
        .contentShape(Rectangle())
    }
}
