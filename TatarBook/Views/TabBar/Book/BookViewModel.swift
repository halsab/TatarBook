import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(Combine)
import Combine
import Observation
#endif

struct ReadingPlace: Hashable, Codable {
    let chapter: String
    var block: String?
    var fraction: Double = 0
    var parents: [String] = []
    // An explicit answer destination never becomes a separate reading page.
    var reveal: String? = nil
    var revealBlock: String? = nil
    var child: String? = nil

    var viewportAnchor: String? { block ?? child }

    var withoutReveal: ReadingPlace {
        var copy = self
        copy.reveal = nil
        copy.revealBlock = nil
        return copy
    }

    func offset(in bounds: CGRect) -> CGFloat {
        max(0, bounds.minY + bounds.height * CGFloat(fraction) - 8)
    }
}

enum BookRoute: Hashable {
    case page(ReadingPlace, query: String? = nil, anchor: BookFieldAnchor? = nil)
    case practice(Test)
}

// Index and renderer share the address of each actual visible field.
enum BookField: Hashable, Sendable {
    case chapterTitle, textTitle, textParagraph(Int), textFooter
    case listTitle, listItem(Int), listFooter, ruleTitle, rule(Int)
    case table(Axis, row: Int, column: Int)
    enum Axis: Hashable, Sendable { case horizontal, vertical }
}

struct BookFieldAnchor: Hashable, Sendable {
    let node: String
    let field: BookField
}

extension ContentModel {
    var heading: String? { text?.title ?? list?.title ?? (rule == nil ? nil : "Кагыйдә") }
    var blockLabel: String {
        heading ?? ((hTable ?? vTable) != nil ? "Таблица" : "Өзек")
    }
    // Bookmarks use authored headings only, never the synthesized block label.
    var bookmarkHeading: String? {
        [title, text?.title, list?.title].compactMap { $0 }.map { BookSearch.visible($0) }.first {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    // A one-block answer sheet already has its native navigation heading.
    // Use the same omission in the renderer and search index: its internal
    // heading is redundant, whereas subheadings in a multi-block answer
    // still provide useful structure.
    var revealBodyHeadingToSuppress: String? {
        guard let revealKind else { return nil }
        if kind == .chapter, revealKind == .answer, let contents, contents.count == 1 {
            return contents.first?.bookmarkHeading
        }
        return bookmarkHeading
    }

    var bookmarkExcerpt: String? {
        let headings = [title, text?.title, list?.title].compactMap { $0 }.map { BookSearch.visible($0) }
        return passages.first {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !headings.contains($0)
        }
    }

    var inSequence: Bool {
        guard kind == .chapter else { return false }
        switch role {
        case .lesson, .practice, .reading: return true
        case .section, .answer, .reference: return false
        case nil: return contents?.contains { $0.kind == .block } == true
        }
    }

    var passages: [String] {
        searchFields().filter { $0.0 != .ruleTitle }.map { $0.1 }
    }

    // Only the headings actually suppressed by the sheet should be excluded.
    func searchFields(suppressHeading: String? = nil) -> [(BookField, String, Int)] {
        var fields: [(BookField, String, Int)] = []
        func add(_ field: BookField, _ value: String?, _ rank: Int, verbatim: Bool = false) {
            guard let value else { return }
            fields.append((field, BookSearch.visible(value, verbatim: verbatim), rank))
        }
        func addHeading(_ field: BookField, _ title: String?) {
            guard let title, BookSearch.visible(title) != suppressHeading else { return }
            add(field, title, 2)
        }
        addHeading(.textTitle, text?.title)
        addHeading(.listTitle, list?.title)
        if let text {
            for (i, paragraph) in (text.texts ?? []).enumerated() {
                add(.textParagraph(i), paragraph, 4, verbatim: text.usesArabicLayout)
            }
            add(.textFooter, text.footer, 4)
        }
        if let list {
            for (i, item) in (list.texts ?? []).enumerated() { add(.listItem(i), item, 4) }
            add(.listFooter, list.footer, 4)
        }
        if let rule {
            add(.ruleTitle, "Кагыйдә", 2)
            for (i, item) in rule.enumerated() { add(.rule(i), item, 3) }
        }
        for (row, cell) in (vTable ?? []).enumerated() {
            add(.table(.vertical, row: row, column: 0), cell.head, 4)
            for (i, value) in (cell.rows ?? []).enumerated() {
                add(.table(.vertical, row: row, column: i + 1), value, 4)
            }
        }
        for (column, cell) in (hTable ?? []).enumerated() {
            add(.table(.horizontal, row: 0, column: column), cell.head, 4)
            for (i, value) in (cell.rows ?? []).enumerated() {
                add(.table(.horizontal, row: i + 1, column: column), value, 4)
            }
        }
        return fields
    }
}

// Use exactly the visible text for indexing, previews and match ranges.
enum BookSearch {
    static func displayed(_ value: String, verbatim: Bool = false) -> AttributedString {
        verbatim ? AttributedString(value) :
            ((try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(value))
    }

    static func visible(_ value: String, verbatim: Bool = false) -> String {
        String(displayed(value, verbatim: verbatim).characters)
    }

    static func normalize(_ text: String) -> String { SearchNormalization.key(text) }

    // Only explicit teaching signs use the literal fallback; invisible bidi
    // controls or tatweel alone should not produce a result.
    static func signQuery(_ query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.unicodeScalars.allSatisfy({
            (0x064B...0x0652).contains($0.value) || $0.value == 0x0670
        }) else { return nil }
        return trimmed
    }

    static func match(_ query: String, in text: String) -> Range<String.Index>? {
        matches(query, in: text, firstOnly: true).first
    }

    static func matches(_ query: String, in text: String, firstOnly: Bool = false) -> [Range<String.Index>] {
        let needle = normalize(query)
        let sign = needle.isEmpty ? signQuery(query) : nil
        guard !needle.isEmpty || sign != nil else { return [] }
        var offsets: [String.Index] = []
        var folded = ""
        var pendingWhitespace: String.Index?
        for i in text.indices {
            let item = String(text[i])
            let value = sign == nil ? SearchNormalization.unmarked(item) : item
            if sign == nil && value.isEmpty { continue }
            if sign == nil && value.allSatisfy({ $0.isWhitespace }) {
                if !folded.isEmpty && pendingWhitespace == nil { pendingWhitespace = i }
                continue
            }
            if let whitespace = pendingWhitespace {
                folded += " "
                offsets.append(whitespace)
                pendingWhitespace = nil
            }
            folded.append(value)
            offsets += Array(repeating: i, count: value.utf16.count)
        }
        let source = folded as NSString
        var position = 0
        var matches: [Range<String.Index>] = []
        while position < source.length {
            let range = source.range(of: sign ?? needle, options: .literal,
                range: NSRange(location: position, length: source.length - position))
            guard range.location != NSNotFound, range.length > 0,
                  range.location + range.length <= offsets.count else { break }
            let start = offsets[range.location]
            let end = text.index(after: offsets[range.location + range.length - 1])
            // Several scalar matches may belong to one composed character.
            if let last = matches.last, start < last.upperBound {
                matches[matches.count - 1] = last.lowerBound..<max(last.upperBound, end)
            } else {
                matches.append(start..<end)
            }
            if firstOnly { break }
            position = range.location + range.length
        }
        return matches
    }

    // The clipping bounds must not split an embedded RTL/LTR isolate pair.
    static func excerptBounds(in text: String, match: Range<String.Index>) -> Range<String.Index> {
        let lower = text.index(match.lowerBound, offsetBy: -46, limitedBy: text.startIndex) ?? text.startIndex
        let upper = text.index(match.upperBound, offsetBy: 90, limitedBy: text.endIndex) ?? text.endIndex
        var start = lower
        var end = upper
        var stack: [String.Index] = []
        for i in text.indices {
            guard let scalar = text[i].unicodeScalars.first?.value else { continue }
            if (0x2066...0x2068).contains(scalar) { stack.append(i) }
            else if scalar == 0x2069, let opening = stack.popLast() {
                if opening < start && start <= i { start = opening }
                if opening < end && end <= i { end = text.index(after: i) }
            }
        }
        return start..<end
    }
}

/// Fast navigation and reveal graph. No book-wide Markdown or search work.
struct BookIndex: Sendable {
    let inlineWords: InlineWordIndex
    private(set) var orderedNodeIDs: [String] = []
    private var suppressedHeadings: [String: String] = [:]
    private(set) var nodes: [String: ContentModel] = [:]
    private(set) var parents: [String: [String]] = [:]
    private(set) var chapters: [String] = []
    private(set) var roots: [ContentModel] = []
    // Answer nodes and blocks retain their raw IDs for saved references and search.
    // Keyed by the stable visible question block or exercise chapter.
    private(set) var revealAnchors: [String: String] = [:]
    private var revealsByAnchor: [String: RevealItem] = [:]

    struct RevealItem: Identifiable, Sendable {
        let id: String
        let kind: BookRevealKind
        let title: String?
        var heading: String { title ?? kind.label }
    }

    init(_ book: BookModel, inlineWords: InlineWordIndex? = nil) {
        self.inlineWords = inlineWords ?? InlineWordIndex(book.links)
        visit(book.content, parents: [])
        roots = book.content.filter { revealAnchors[$0.id] == nil }
        chapters = chapters.filter { revealContaining($0) == nil }
    }

    private mutating func visit(_ items: [ContentModel], parents path: [String], insideReveal: Bool = false, sheetHeading: String? = nil) {
        // Course validation requires one explicit visible sibling owner per reveal.
        let visibleSiblings = Set(items.filter { $0.revealKind == nil }.map(\.id))
        for (position, node) in items.enumerated() {
            if !insideReveal, let kind = node.revealKind, let anchor = node.revealFor,
               visibleSiblings.contains(anchor), revealsByAnchor[anchor] == nil {
                revealAnchors[node.id] = anchor
                revealsByAnchor[anchor] = RevealItem(id: node.id, kind: kind, title: node.bookmarkHeading)
            }
            nodes[node.id] = node
            orderedNodeIDs.append(node.id)
            parents[node.id] = path
            if node.kind == .chapter {
                chapters.append(node.id)
                let isSheet = revealAnchors[node.id] != nil
                visit(node.contents ?? [], parents: path + [node.id], insideReveal: insideReveal || isSheet,
                      sheetHeading: isSheet ? node.revealBodyHeadingToSuppress : nil)
            } else {
                // A standalone reveal renders its heading in the sheet header.
                let hiddenHeading = revealAnchors[node.id] != nil ? node.revealBodyHeadingToSuppress : (position == 0 ? sheetHeading : nil)
                suppressedHeadings[node.id] = hiddenHeading
            }
        }
    }

    // Shared with targeted highlight restoration. Only the background search
    // index traverses these for every node; ordinary navigation never does.
    func visibleFields(of id: String) -> [(BookField, String, Int)] {
        guard let node = nodes[id] else { return [] }
        if node.kind == .chapter {
            return node.title.map { [(.chapterTitle, BookSearch.visible($0), 1)] } ?? []
        }
        let hidden = suppressedHeadings[id]
        var fields: [(BookField, String, Int)] = []
        if revealAnchors[id] != nil, let hidden { fields.append((.chapterTitle, hidden, 2)) }
        fields += node.searchFields(suppressHeading: hidden)
        return fields
    }

    func children(of id: String) -> [ContentModel] {
        (nodes[id]?.contents ?? []).filter { revealAnchors[$0.id] == nil }
    }

    func revealContaining(_ id: String) -> String? {
        ([id] + Array((parents[id] ?? []).reversed())).first { revealAnchors[$0] != nil }
    }

    func reveal(at anchor: String) -> RevealItem? {
        revealsByAnchor[anchor]
    }

    func matchAnchor(_ id: String, query: String?) -> BookFieldAnchor? {
        guard let query else { return nil }
        let needle = BookSearch.normalize(query)
        let sign = needle.isEmpty ? BookSearch.signQuery(query) : nil
        guard !needle.isEmpty || sign != nil else { return nil }
        return visibleFields(of: id).filter { field in
            let haystack = sign == nil ? BookSearch.normalize(field.1) : field.1
            return (haystack as NSString).range(of: sign ?? needle, options: .literal).location != NSNotFound
        }.min { $0.2 < $1.2 }.map { BookFieldAnchor(node: id, field: $0.0) }
    }

    func path(_ id: String) -> String {
        let ids: [String]
        if let reveal = revealContaining(id), let anchor = revealAnchors[reveal],
           let target = place(anchor) {
            ids = (parents[target.chapter] ?? []) + [target.chapter]
        } else {
            ids = parents[id] ?? []
        }
        return ids.compactMap { nodes[$0]?.title }.map { BookSearch.visible($0) }.joined(separator: " › ")
    }

    func place(_ id: String) -> ReadingPlace? {
        guard let item = nodes[id] else { return nil }
        if let reveal = revealContaining(id), let anchor = revealAnchors[reveal],
           var target = place(anchor) {
            target.reveal = reveal
            target.revealBlock = item.kind == .block && id != reveal ? id : nil
            return target
        }
        let chapter = item.kind == .chapter ? id : parents[id]?.last
        guard let chapter else { return nil }
        return ReadingPlace(chapter: chapter, block: item.kind == .block ? id : nil,
                            parents: parents[chapter] ?? [])
    }

    func restored(_ saved: ReadingPlace?) -> ReadingPlace? {
        guard let saved else { return nil }
        if let reveal = saved.reveal, let result = place(saved.revealBlock ?? reveal),
           result.reveal == reveal {
            return result
        }
        if let child = saved.child, children(of: saved.chapter).contains(where: { $0.id == child && $0.kind == .chapter }),
           var result = place(saved.chapter) {
            result.child = child
            result.fraction = min(1, max(0, saved.fraction))
            return result
        }
        if let id = saved.block, var result = place(id) {
            if result.reveal != nil { return result }
            if result.block != nil {
                result.fraction = min(1, max(0, saved.fraction))
                return result
            }
        }
        for id in [saved.chapter] + Array(saved.parents.reversed()) where nodes[id]?.kind == .chapter {
            return place(id)
        }
        return nil
    }

    func visiblePlace(chapter: String, top: CGFloat, frames: [String: CGRect]) -> ReadingPlace? {
        guard top > 1 else { return place(chapter) }
        let line = top + 8
        let anchors = Set(children(of: chapter).map(\.id))
        let ordered = frames.filter { anchors.contains($0.key) && $0.value.height > 0 }
            .sorted { $0.value.minY < $1.value.minY }
        guard let entry = ordered.first(where: { $0.value.maxY > line }) ?? ordered.last,
              parents[entry.key]?.last == chapter,
              let node = nodes[entry.key], var target = place(chapter) else { return nil }
        if node.kind == .chapter { target.child = node.id }
        else { target.block = node.id }
        target.fraction = Double(max(0, min(1, (line - entry.value.minY) / entry.value.height)))
        return target
    }

    func neighbor(_ id: String, step: Int) -> ContentModel? {
        guard let start = chapters.firstIndex(of: id), abs(step) == 1 else { return nil }
        var i = start + step
        while chapters.indices.contains(i) {
            if let chapter = nodes[chapters[i]], chapter.inSequence { return chapter }
            i += step
        }
        return nil
    }
}

/// Parsed fields and folded strings belong exclusively to an immutable
/// search snapshot, prepared only when the user enters a searchable query.
struct BookSearchIndex: Sendable {
    struct Hit: Identifiable, Sendable {
        let id: String
        let text: String
        let rank: Int
        let order: Int
        let anchor: BookFieldAnchor
    }
    private struct Field: Sendable {
        let text: String
        let normalized: String
        let rank: Int
        let anchor: BookFieldAnchor
    }
    private let navigation: BookIndex
    private let fields: [Field]

    init(_ navigation: BookIndex) throws {
        var built: [Field] = []
        for id in navigation.orderedNodeIDs {
            try Task.checkCancellation()
            for (field, text, rank) in navigation.visibleFields(of: id) {
                try Task.checkCancellation()
                built.append(Field(text: text, normalized: BookSearch.normalize(text), rank: rank,
                                   anchor: BookFieldAnchor(node: id, field: field)))
            }
        }
        self.navigation = navigation
        self.fields = built
    }

    func results(_ query: String, scope: String? = nil) throws -> [Hit] {
        let needle = BookSearch.normalize(query.trimmingCharacters(in: .whitespacesAndNewlines))
        let sign = needle.isEmpty ? BookSearch.signQuery(query) : nil
        guard !needle.isEmpty || sign != nil else { return [] }
        var best: [String: Hit] = [:]
        for (i, f) in fields.enumerated() {
            try Task.checkCancellation()
            let id = f.anchor.node
            let haystack = sign == nil ? f.normalized : f.text
            guard (haystack as NSString).range(of: sign ?? needle, options: .literal).location != NSNotFound else { continue }
            if let scope {
                let anchor = navigation.revealContaining(id).flatMap { navigation.revealAnchors[$0] } ?? id
                guard anchor == scope || navigation.parents[anchor]?.contains(scope) == true else { continue }
            }
            let rank = f.normalized == needle && f.rank == 1 ? 0 : f.rank
            if let other = best[id], other.rank <= rank { continue }
            best[id] = Hit(id: id, text: f.text, rank: rank, order: i, anchor: f.anchor)
        }
        return best.values.sorted { ($0.rank, $0.order) < ($1.rank, $1.order) }
    }
}

/// Separate UI presentation from search CPU work. Only the final color is
/// applied by SwiftUI; clipping and exact Unicode ranges are prepared here.
struct BookSearchExcerpt: Equatable, Sendable {
    let before: String
    let match: String
    let after: String

    init(_ text: String, query: String) {
        guard let range = BookSearch.match(query, in: text) else {
            before = text; match = ""; after = ""; return
        }
        let bounds = BookSearch.excerptBounds(in: text, match: range)
        before = (bounds.lowerBound != text.startIndex ? "…" : "") + String(text[bounds.lowerBound..<range.lowerBound])
        match = String(text[range])
        after = String(text[range.upperBound..<bounds.upperBound]) + (bounds.upperBound != text.endIndex ? "…" : "")
    }
}

struct BookSearchRow: Identifiable, Sendable {
    let id: String
    let path: String
    let title: String?
    let reveal: BookRevealKind?
    let excerpt: BookSearchExcerpt
    let anchor: BookFieldAnchor
}

struct BookBookmarkRow: Sendable {
    let path: String
    let title: String?
    let excerpt: String?
}

struct BookSearchKey: Hashable, Sendable {
    let source: String
    let sha256: String
}

/// A bounded, process-local cache. The requesting task owns cancellation,
/// including while waiting for this actor or scanning a large search result.
/// No search work is scheduled for a reader that never searches.
actor BookSearchStore {
    static let shared = BookSearchStore()
    private var cached: (key: BookSearchKey, index: BookSearchIndex)?
    private(set) var buildCount = 0

    func isPrepared(for key: BookSearchKey) -> Bool { cached?.key == key }

    func search(_ query: String, scope: String?, key: BookSearchKey, navigation: BookIndex) throws -> [BookSearchRow] {
        try Task.checkCancellation()
        guard !BookSearch.normalize(query).isEmpty || BookSearch.signQuery(query) != nil else { return [] }
        let index: BookSearchIndex
        if let cached, cached.key == key {
            index = cached.index
        } else {
            let start = AppLog.startTime()
            index = try BookSearchIndex(navigation)
            try Task.checkCancellation()
            cached = (key, index)
            buildCount += 1
            AppLog.reader.info("book search index ready nodes=\(navigation.orderedNodeIDs.count) duration=\(AppLog.elapsed(since: start))")
        }
        let start = AppLog.startTime()
        let hits = try index.results(query, scope: scope)
        let rows = try hits.map { hit in
            try Task.checkCancellation()
            let reveal = navigation.revealContaining(hit.id)
            let heading = reveal == nil ? navigation.nodes[hit.id]?.heading : nil
            return BookSearchRow(id: hit.id, path: navigation.path(hit.id),
                                 title: heading == hit.text ? nil : heading,
                                 reveal: reveal.flatMap { navigation.nodes[$0]?.revealKind },
                                 excerpt: BookSearchExcerpt(hit.text, query: query), anchor: hit.anchor)
        }
        AppLog.reader.debug("book search ready matches=\(rows.count) duration=\(AppLog.elapsed(since: start))")
        return rows
    }

    func bookmarks(_ ids: [String], navigation: BookIndex) throws -> [String: BookBookmarkRow] {
        var rows: [String: BookBookmarkRow] = [:]
        for id in ids {
            try Task.checkCancellation()
            if let item = navigation.nodes[id] {
                rows[id] = BookBookmarkRow(path: navigation.path(id), title: item.bookmarkHeading,
                                           excerpt: item.bookmarkExcerpt)
            }
        }
        return rows
    }
}

#if canImport(Combine)
/// Retain the per-window navigation instance for the same verified book.
/// SwiftUI may reconstruct input views for unrelated course updates; only a
/// genuinely different source or book digest should recreate this graph.
final class BookReaderStorage {
    private var current: BookViewModel?

    func reader(for key: BookSearchKey, book: BookModel, inlineWords: InlineWordIndex? = nil) -> BookViewModel {
        if let current, current.searchKey == key { return current }
        let renewed = BookViewModel(book, source: key.source, sha256: key.sha256, inlineWords: inlineWords)
        current = renewed
        return renewed
    }
}

@Observable
final class BookViewModel {
    let index: BookIndex
    var path: [BookRoute] = []
    private(set) var saved: [String]
    let bookVersion: String
    let searchKey: BookSearchKey
    @ObservationIgnored private var marksSubscription: AnyCancellable?
    private(set) var last: ReadingPlace?
    private let defaults: UserDefaults
    private let prefix: String

    init(_ book: BookModel, source: String, sha256: String? = nil, inlineWords: InlineWordIndex? = nil, defaults: UserDefaults = .standard) {
        let start = AppLog.startTime()
        let key = "reading." + source + "."
        let index = BookIndex(book, inlineWords: inlineWords)
        self.index = index
        bookVersion = book.version
        searchKey = BookSearchKey(source: source, sha256: sha256 ?? book.version)
        self.defaults = defaults
        prefix = key
        saved = defaults.stringArray(forKey: key + "marks") ?? []
        let position = defaults.data(forKey: key + "place").flatMap {
            try? JSONDecoder().decode(ReadingPlace.self, from: $0)
        }
        last = index.restored(position)
        // Each window owns navigation; only the persisted marks are shared.
        // Changes are synchronous for all reader instances in this process.
        marksSubscription = NotificationCenter.default.publisher(for: Self.marksChanged)
            .sink { [weak self] _ in self?.reloadMarks() }
        AppLog.reader.info("book navigation ready roots=\(index.roots.count) nodes=\(index.nodes.count) duration=\(AppLog.elapsed(since: start))")
    }

    func remember(_ place: ReadingPlace) {
        let place = place.withoutReveal
        if place != last { last = place }
        if place != storedPlace, let data = try? JSONEncoder().encode(place) {
            defaults.set(data, forKey: prefix + "place")
        }
    }

    private var storedPlace: ReadingPlace? {
        defaults.data(forKey: prefix + "place").flatMap { try? JSONDecoder().decode(ReadingPlace.self, from: $0) }
    }

    private static let marksChanged = Notification.Name("ReaderMarksChanged")

    private func reloadMarks() {
        let latest = defaults.stringArray(forKey: prefix + "marks") ?? []
        if latest != saved { saved = latest }
    }

    func toggle(_ id: String) {
        reloadMarks()
        if saved.contains(id) { saved.removeAll { $0 == id } }
        else if index.nodes[id]?.kind == .block { saved.insert(id, at: 0) }
        else { return }
        defaults.set(saved, forKey: prefix + "marks")
        NotificationCenter.default.post(name: Self.marksChanged, object: nil)
    }

    func step(from chapter: String, step: Int) {
        guard case let .page(current, _, _)? = path.last, current.chapter == chapter,
              let next = index.neighbor(chapter, step: step), let target = index.place(next.id) else { return }
        if path.count > 1, case let .page(prior, _, _) = path[path.count - 2],
           prior.chapter == target.chapter {
            path.removeLast()
        } else {
            path[path.count - 1] = .page(target)
        }
    }

    func selectOutline(_ id: String) {
        guard let target = index.place(id) else { return }
        if case let .page(current, _, _)? = path.last, current.chapter == target.chapter {
            // The chapter is already open. Change its route without extending Back history.
            path[path.count - 1] = .page(target)
        } else {
            path.append(.page(target))
        }
    }

    func open(_ id: String, query: String? = nil, anchor: BookFieldAnchor? = nil) {
        guard let place = index.place(id) else { return }
        path.append(.page(place, query: query, anchor: anchor))
    }
}

#endif
