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

private struct BookNodeKey: EnvironmentKey {
    static let defaultValue: String? = nil
}
private struct BookTargetKey: EnvironmentKey {
    static let defaultValue: BookFieldAnchor? = nil
}
private struct BookCoordinateKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

struct BookFieldFrame: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        if let next = nextValue() { value = next }
    }
}

extension EnvironmentValues {
    var bookFieldNode: String? {
        get { self[BookNodeKey.self] }
        set { self[BookNodeKey.self] = newValue }
    }
    var bookFieldTarget: BookFieldAnchor? {
        get { self[BookTargetKey.self] }
        set { self[BookTargetKey.self] = newValue }
    }
    var bookFieldCoordinate: Namespace.ID? {
        get { self[BookCoordinateKey.self] }
        set { self[BookCoordinateKey.self] = newValue }
    }
}

private struct BookFieldIdentity: ViewModifier {
    @Environment(\.bookFieldNode) private var node
    @Environment(\.bookFieldTarget) private var target
    @Environment(\.bookFieldCoordinate) private var space
    let field: BookField
    @ViewBuilder
    func body(content: Content) -> some View {
        if let node {
            let anchor = BookFieldAnchor(node: node, field: field)
            content
                .id(anchor)
                .background {
                    if anchor == target, let space {
                        GeometryReader { geo in
                            Color.clear.preference(key: BookFieldFrame.self, value: geo.frame(in: .named(space)))
                        }
                    }
                }
        } else {
            content
        }
    }
}

extension View {
    func bookField(_ field: BookField) -> some View {
        modifier(BookFieldIdentity(field: field))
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

// Only the reader page installs this environment. Shared ContentView
// in quizzes and all other callers leave it nil, preventing answer leaks.
struct InlineWordPresentation {
    let index: InlineWordIndex
    let color: Color
}

private struct InlineWordPresentationKey: EnvironmentKey {
    static let defaultValue: InlineWordPresentation? = nil
}

extension EnvironmentValues {
    var inlineWordPresentation: InlineWordPresentation? {
        get { self[InlineWordPresentationKey.self] }
        set { self[InlineWordPresentationKey.self] = newValue }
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
            Text(BookSearch.displayed(value))
        }
    }

    private func markedText(query: String) -> Text? {
        // Preserve inline Markdown and the exact old-script Unicode characters.
        let attributed = BookSearch.displayed(value, verbatim: verbatim)
        let plain = String(attributed.characters)
        let matches = BookSearch.matches(query, in: plain)
        guard !matches.isEmpty else { return nil }
        var segments: [Text] = []
        var plainCursor = plain.startIndex
        var cursor = attributed.characters.startIndex
        for match in matches {
            let start = attributed.characters.index(cursor, offsetBy: plain.distance(from: plainCursor, to: match.lowerBound))
            let end = attributed.characters.index(start, offsetBy: plain.distance(from: match.lowerBound, to: match.upperBound))
            if cursor < start { segments.append(Text(AttributedString(attributed[cursor..<start]))) }
            segments.append(Text(AttributedString(attributed[start..<end])).customAttribute(SearchMatchAttribute()))
            cursor = end
            plainCursor = match.upperBound
        }
        if cursor < attributed.characters.endIndex {
            segments.append(Text(AttributedString(attributed[cursor...])))
        }
        guard let first = segments.first else { return nil }
        return segments.dropFirst().reduce(first) { Text("\($0)\($1)") }
    }
}

// Attach only to the actual destination of a search hit. No whole-block
// highlighting, scroll animation, or stored search state.
struct BookSearchPulse: ViewModifier {
    let query: String?
    @State private var strength = 0.0
    @State private var active = false

    func body(content: Content) -> some View {
        content
            .environment(\.bookSearchMark, active ? query.map { BookSearchMark(query: $0, strength: strength) } : nil)
            .task(id: query) {
                guard let query, !query.isEmpty else { active = false; return }
                strength = 0
                active = true
                withAnimation(AppMotion.searchHighlight) { strength = 1 }
                try? await Task.sleep(for: .milliseconds(1650))
                guard !Task.isCancelled else { return }
                withAnimation(AppMotion.searchHighlight) { strength = 0 }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                active = false
            }
    }
}
