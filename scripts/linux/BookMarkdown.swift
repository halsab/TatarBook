#if os(Linux)
import Foundation

// swift-foundation does not ship Apple Foundation's native Markdown parser
// on Linux (swift-foundation#44). This test-only shim intentionally returns
// plain text. The cross-platform tests exercise the real index, actor,
// cancellation and Unicode ranges, not Darwin Markdown rendering.
extension AttributedString {
    struct MarkdownParsingOptions {
        enum InterpretedSyntax { case inlineOnlyPreservingWhitespace }
        let interpretedSyntax: InterpretedSyntax
    }

    init(markdown value: String, options: MarkdownParsingOptions) throws {
        self.init(value)
    }
}
#endif
