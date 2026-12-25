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
        Button(action: onSelect) {
            HStack(spacing: 0) {
                Image(systemName: feedback == nil ? "circle" : (isCorrect ? "checkmark.circle" : "xmark.circle"))
                    .foregroundColor(feedback)
                    .contentTransition(.symbolEffect(.replace))
                    .padding()
                    .accessibilityHidden(true)

                Text(answer)
                    .font(.system(.body, design: .serif))
                    .foregroundColor(.primary)
                    .padding([.top, .bottom, .trailing])
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(.secondary, lineWidth: 2)
            )
            .contentShape(Rectangle())
        }
        .background(feedback?.opacity(0.3) ?? .clear)
        .cornerRadius(8)
        .accessibilityValue(Text(feedback == nil ? "" : (isCorrect ? "Дөрес җавап" : "Ялгыш җавап")))
    }
}
