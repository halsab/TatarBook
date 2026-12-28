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
