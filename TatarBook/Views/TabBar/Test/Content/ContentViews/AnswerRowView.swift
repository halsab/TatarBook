import SwiftUI

struct AnswerRowView: View {
    let option: Question.Option
    let isSelected: Bool
    let isRevealed: Bool
    let onSelect: () -> Void

    private var isMarked: Bool { isSelected || (isRevealed && option.isCorrect) }

    private var feedback: AnyShapeStyle {
        if isRevealed && option.isCorrect { return AnyShapeStyle(Color.green) }
        if isRevealed && isSelected { return AnyShapeStyle(Color.red) }
        if isSelected { return AnyShapeStyle(.tint) }
        return AnyShapeStyle(Color.secondary)
    }

    private var symbol: String {
        if isRevealed {
            if option.isCorrect { return "checkmark.circle.fill" }
            if isSelected { return "xmark.circle.fill" }
        }
        return isSelected ? "largecircle.fill.circle" : "circle"
    }

    private var feedbackLabel: String {
        if isRevealed {
            if option.isCorrect { return "Дөрес җавап" }
            if isSelected { return "Ялгыш җавап" }
        }
        return isSelected ? "Сайланган" : ""
    }

    var body: some View {
        if isRevealed {
            row.accessibilityValue(feedbackLabel)
        } else {
            Button(action: onSelect) { row }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }

    private var row: some View {
        let shape = RoundedRectangle(cornerRadius: 12)

        return HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(feedback)
                .accessibilityHidden(true)

            TextView(textContent: option.content, verbatim: true, scriptAwareLines: true)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(feedback.opacity(isMarked ? 0.15 : 0.12), in: shape)
        .overlay {
            shape.strokeBorder(feedback.opacity(isMarked ? 0.45 : 0.15), lineWidth: 1)
        }
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Answer states") {
    ScrollView {
        VStack(spacing: 16) {
            AnswerRowView(option: .init(id: "a1", text: "Каршыдагы кешенең ишарәсен күреп килә.", isCorrect: false), isSelected: true, isRevealed: false, onSelect: {})
            AnswerRowView(option: .init(id: "a2", text: "Аның тавышын ишетә дә көчкә-көчкә килә.", isCorrect: true), isSelected: false, isRevealed: true, onSelect: {})
            AnswerRowView(option: .init(id: "a3", text: "Ялгыш җавап", isCorrect: false), isSelected: true, isRevealed: true, onSelect: {})
            AnswerRowView(option: .init(id: "a4", text: "آول", isCorrect: true), isSelected: true, isRevealed: true, onSelect: {})
        }
        .padding()
    }
    .environment(\.dynamicTypeSize, .accessibility1)
}
