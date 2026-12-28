import SwiftUI

/// All authored quiz blocks go through the existing book renderer, with no
/// separate Arabic paragraph, rule, list or table implementation.
struct QuizBlocksView: View {
    let blocks: [ContentModel]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(blocks) { block in ContentView(content: block, scriptAwareLines: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct QuizQuestionContent: View {
    let question: Question

    var body: some View {
        if let context = question.context {
            QuizBlocksView(blocks: context)
            Divider()
        }
        QuizBlocksView(blocks: question.prompt)
            .accessibilityAddTraits(.isHeader)
    }
}

struct QuizFeedbackView: View {
    let correct: Bool
    let correctOption: Question.Option?
    let explanation: [ContentModel]?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(correct ? "Дөрес!" : "Ялгыш җавап", systemImage: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.headline)
                .foregroundStyle(correct ? Color.green : Color.red)
            if !correct, let correctOption {
                Text("Дөрес җавап")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TextView(textContent: correctOption.content, verbatim: true, scriptAwareLines: true)
            }
            if let explanation {
                QuizBlocksView(blocks: explanation)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
