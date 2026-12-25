import SwiftUI

struct BookSearchMark: Equatable, Sendable {
    let query: String
    let strength: Double
}

private struct BookSearchMarkKey: EnvironmentKey {
    static let defaultValue: BookSearchMark? = nil
}

extension EnvironmentValues {
    var bookSearchMark: BookSearchMark? {
        get { self[BookSearchMarkKey.self] }
        set { self[BookSearchMarkKey.self] = newValue }
    }
}

// Implicitly animated native text rendering keeps the glyphs and metrics in
// place; only the background of matching runs changes.
private struct SearchMatchAttribute: TextAttribute {}

private struct SearchMatchRenderer: TextRenderer {
    var strength: Double
    var animatableData: Double {
        get { strength }
        set { strength = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line where run[SearchMatchAttribute.self] != nil {
                let rect = run.typographicBounds.rect
                context.fill(Path(roundedRect: rect, cornerRadius: 2),
                             with: .color(.yellow.opacity(0.42 * min(1, max(0, strength)))))
            }
            context.draw(line)
        }
    }
}

struct BookMatchText: View {
    @Environment(\.bookSearchMark) private var mark
    let value: String
    var verbatim = false

    var body: some View {
        if let mark, let highlighted = markedText(query: mark.query) {
            highlighted.textRenderer(SearchMatchRenderer(strength: mark.strength))
        } else if verbatim {
            Text(verbatim: value)
        } else {
            Text(.init(value))
        }
    }

    private func markedText(query: String) -> Text? {
        // Preserve inline Markdown and the exact old-script Unicode characters.
        let attributed = verbatim ? AttributedString(value) :
            ((try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(value))
        let plain = String(attributed.characters)
        var offset = 0
        var segments: [Text] = []
        var found = false
        while offset < plain.count {
            let suffixIndex = plain.index(plain.startIndex, offsetBy: offset)
            let suffix = String(plain[suffixIndex...])
            guard let match = BookSearch.match(query, in: suffix) else {
                let start = attributed.characters.index(attributed.characters.startIndex, offsetBy: offset)
                segments.append(Text(AttributedString(attributed[start...])))
                break
            }
            let startOffset = offset + suffix.distance(from: suffix.startIndex, to: match.lowerBound)
            let endOffset = offset + suffix.distance(from: suffix.startIndex, to: match.upperBound)
            guard endOffset > offset else { break }
            let from = attributed.characters.index(attributed.characters.startIndex, offsetBy: offset)
            let start = attributed.characters.index(attributed.characters.startIndex, offsetBy: startOffset)
            let end = attributed.characters.index(attributed.characters.startIndex, offsetBy: endOffset)
            if from < start { segments.append(Text(AttributedString(attributed[from..<start]))) }
            segments.append(Text(AttributedString(attributed[start..<end])).customAttribute(SearchMatchAttribute()))
            offset = endOffset
            found = true
        }
        guard found, let first = segments.first else { return nil }
        return segments.dropFirst().reduce(first) { Text("\($0)\($1)") }
    }
}

// Attach only to the actual destination of a search hit. No whole-block
// highlighting, scroll animation, or stored search state.
struct BookSearchPulse: ViewModifier {
    let query: String?
    @State private var strength = 0.0

    func body(content: Content) -> some View {
        if let query, !query.isEmpty {
            content
                .environment(\.bookSearchMark, BookSearchMark(query: query, strength: strength))
                .task(id: query) {
                    withAnimation(AppMotion.searchHighlight) { strength = 1 }
                    try? await Task.sleep(for: .milliseconds(1650))
                    guard !Task.isCancelled else { return }
                    withAnimation(AppMotion.searchHighlight) { strength = 0 }
                }
        } else {
            content
        }
    }
}
