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
        } else {
            Button(action: onSelect) { row }
                .buttonStyle(.plain)
        }
    }

    private var row: some View {
        let shape = RoundedRectangle(cornerRadius: 12)

        return HStack(spacing: 12) {
            Image(systemName: feedback == nil ? "circle" : (isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill"))
                .font(.body.weight(.medium))
                .foregroundStyle(feedback ?? Color.secondary)
                .accessibilityHidden(true)

            Text(verbatim: answer)
                .font(.system(.body, design: .serif))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(feedback?.opacity(0.15) ?? Color.secondary.opacity(0.12), in: shape)
        .overlay {
            shape.strokeBorder(feedback?.opacity(0.45) ?? Color.secondary.opacity(0.15), lineWidth: 1)
        }
        .contentShape(shape)
    }
}

#Preview("Answer states") {
    ScrollView {
        VStack(spacing: 16) {
            AnswerRowView(answer: "Каршыдагы кешенең ишарәсен күреп килә.", isSelected: false, isCorrect: false, isRevealed: false, onSelect: {})
            AnswerRowView(answer: "Аның тавышын ишетә дә көчкә-көчкә килә.", isSelected: false, isCorrect: true, isRevealed: true, onSelect: {})
            AnswerRowView(answer: "Ялгыш җавап", isSelected: true, isCorrect: false, isRevealed: true, onSelect: {})
            AnswerRowView(answer: "Укылыш: آول — авыл", isSelected: true, isCorrect: true, isRevealed: true, onSelect: {})
        }
        .padding()
    }
    .environment(\.dynamicTypeSize, .accessibility1)
}
