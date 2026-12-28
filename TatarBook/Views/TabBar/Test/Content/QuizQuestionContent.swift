import SwiftUI

/// Capture the installed, validated dictionary graph once per running attempt.
/// The same native attributed text runs and word sheet used in the reader are
/// used for curated Arabic context occurrences, never the question or answers.
struct QuizWordScope {
    let course: Course
    let presentation: InlineWordPresentation

    init(course: Course, color: Color) {
        self.course = course
        presentation = InlineWordPresentation(index: InlineWordIndex(course.book.links), color: color)
    }
}

/// All authored quiz blocks go through the existing book renderer, with no
/// separate Arabic paragraph, rule, list or table implementation.
struct QuizBlocksView: View {
    let blocks: [ContentModel]
    var linkedContext = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(blocks) { block in
                ContentView(content: block, scriptAwareLines: true)
                    .environment(\.bookFieldNode, linkedContext && block.text?.usesArabicLayout == true ? block.id : nil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct QuizQuestionContent: View {
    let question: Question
    var wordScope: QuizWordScope? = nil
    @State private var wordDestination: WordLookupDestination?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let context = question.context {
                QuizBlocksView(blocks: context, linkedContext: wordScope != nil)
                    .environment(\.inlineWordPresentation, wordScope?.presentation)
                    .environment(\.openURL, OpenURLAction { openWordURL($0) })
                Divider()
            }
            QuizBlocksView(blocks: question.prompt)
                .accessibilityAddTraits(.isHeader)
        }
        .sheet(item: $wordDestination) { destination in
            WordLookupSheet(words: destination.words)
        }
    }

    private func openWordURL(_ url: URL) -> OpenURLAction.Result {
        guard url.scheme == InlineWordReference.scheme else { return .systemAction }
        guard wordDestination == nil, let scope = wordScope,
              let reference = scope.presentation.index.reference(for: url),
              question.context?.contains(where: { $0.id == reference.blockID && $0.text?.usesArabicLayout == true }) == true,
              let words = scope.course.words(for: reference) else { return .discarded }
        #if DEBUG
        AppDebugLog.event("quiz", "context dictionary lookup opened; matches=\(words.count)")
        #endif
        wordDestination = WordLookupDestination(reference: reference, words: words)
        return .handled
    }
}
