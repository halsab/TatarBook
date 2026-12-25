import CoreGraphics
import Foundation
import Combine
import Observation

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
    case page(ReadingPlace, query: String? = nil)
    case search(scope: String?)
    case bookmarks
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
        var lines: [String] = []
        if let field = text {
            if let title = field.title { lines.append(BookSearch.visible(title)) }
            lines += (field.texts ?? []).map { BookSearch.visible($0, verbatim: field.usesArabicLayout) }
            if let footer = field.footer { lines.append(BookSearch.visible(footer)) }
        }
        if let field = list {
            if let title = field.title { lines.append(BookSearch.visible(title)) }
            lines += (field.texts ?? []).map { BookSearch.visible($0) }
            if let footer = field.footer { lines.append(BookSearch.visible(footer)) }
        }
        lines += (rule ?? []).map { BookSearch.visible($0) }
        for cell in (vTable ?? []) + (hTable ?? []) {
            lines.append(BookSearch.visible(cell.head))
            lines += (cell.rows ?? []).map { BookSearch.visible($0) }
        }
        return lines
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
        let needle = normalize(query)
        let sign = needle.isEmpty ? signQuery(query) : nil
        guard !needle.isEmpty || sign != nil else { return nil }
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
        let range = (folded as NSString).range(of: sign ?? needle, options: .literal)
        guard range.location != NSNotFound, range.length > 0,
              range.location + range.length <= offsets.count else { return nil }
        return offsets[range.location]..<text.index(after: offsets[range.location + range.length - 1])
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

struct BookIndex {
    struct Hit: Identifiable {
        let id: String
        let text: String
        let rank: Int
        let order: Int
    }
    private struct Field {
        let id: String
        let text: String
        let normalized: String
        let rank: Int
    }
    private var fields: [Field] = []
    private(set) var nodes: [String: ContentModel] = [:]
    private(set) var parents: [String: [String]] = [:]
    private(set) var chapters: [String] = []
    private(set) var roots: [ContentModel] = []
    // Answer nodes and blocks retain their raw IDs for saved references and search.
    // Keyed by the stable visible question block or exercise chapter.
    private(set) var revealAnchors: [String: String] = [:]
    private var revealsByAnchor: [String: RevealItem] = [:]

    struct RevealItem: Identifiable {
        let id: String
        let kind: BookRevealKind
        let title: String?
        var heading: String { title ?? kind.label }
    }

    init(_ book: BookModel) {
        visit(book.content, parents: [])
        roots = book.content.filter { revealAnchors[$0.id] == nil }
        chapters = chapters.filter { revealContaining($0) == nil }
    }

    private mutating func visit(_ items: [ContentModel], parents path: [String], insideReveal: Bool = false) {
        // Course validation requires one explicit visible sibling owner per reveal.
        let visibleSiblings = Set(items.filter { $0.revealKind == nil }.map(\.id))
        for node in items {
            if !insideReveal, let kind = node.revealKind, let anchor = node.revealFor,
               visibleSiblings.contains(anchor), revealsByAnchor[anchor] == nil {
                revealAnchors[node.id] = anchor
                revealsByAnchor[anchor] = RevealItem(id: node.id, kind: kind, title: node.bookmarkHeading)
            }
            nodes[node.id] = node
            parents[node.id] = path
            if node.kind == .chapter {
                chapters.append(node.id)
                if let title = node.title { add(BookSearch.visible(title), node.id, rank: 1) }
                visit(node.contents ?? [], parents: path + [node.id], insideReveal: insideReveal || revealAnchors[node.id] != nil)
            } else {
                let heading = node.heading.map { BookSearch.visible($0) }
                if let heading { add(heading, node.id, rank: 2) }
                for text in node.passages where text != heading {
                    add(text, node.id, rank: node.rule != nil ? 3 : 4)
                }
            }
        }
    }

    private mutating func add(_ text: String, _ id: String, rank: Int) {
        fields.append(Field(id: id, text: text, normalized: BookSearch.normalize(text), rank: rank))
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

    func results(_ query: String, scope: String? = nil) -> [Hit] {
        let needle = BookSearch.normalize(query.trimmingCharacters(in: .whitespacesAndNewlines))
        let sign = needle.isEmpty ? BookSearch.signQuery(query) : nil
        guard !needle.isEmpty || sign != nil else { return [] }
        var best: [String: Hit] = [:]
        for (i, f) in fields.enumerated() {
            let haystack = sign == nil ? f.normalized : f.text
            guard (haystack as NSString).range(of: sign ?? needle, options: .literal).location != NSNotFound else { continue }
            if let scope {
                // Include answers attached to this exercise even if the raw answer node
                // is a sibling. Searching must follow the visible reading hierarchy.
                let anchor = revealContaining(f.id).flatMap { revealAnchors[$0] } ?? f.id
                guard anchor == scope || parents[anchor]?.contains(scope) == true else { continue }
            }
            let rank = f.normalized == needle && f.rank == 1 ? 0 : f.rank
            if let other = best[f.id], other.rank <= rank { continue }
            best[f.id] = Hit(id: f.id, text: f.text, rank: rank, order: i)
        }
        return best.values.sorted { ($0.rank, $0.order) < ($1.rank, $1.order) }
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

@Observable
final class BookViewModel {
    private(set) var index: BookIndex
    var path: [BookRoute] = []
    private(set) var saved: [String]
    private(set) var bookVersion: String
    @ObservationIgnored private var marksSubscription: AnyCancellable?
    private(set) var last: ReadingPlace?
    private let defaults: UserDefaults
    private let prefix: String

    init(_ book: BookModel, source: String, defaults: UserDefaults = .standard) {
        let key = "reading." + source + "."
        let index = BookIndex(book)
        self.index = index
        bookVersion = book.version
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
    }

    func remember(_ place: ReadingPlace) {
        let place = place.withoutReveal
        guard place != last, let data = try? JSONEncoder().encode(place) else { return }
        last = place
        defaults.set(data, forKey: prefix + "place")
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

    func replaceBook(_ book: BookModel) {
        let next = BookIndex(book)
        let previous = index
        var restoredPath: [BookRoute] = []
        routes: for (offset, route) in path.enumerated() {
            switch route {
            case let .page(place, query):
                // Preserve the actual viewport of the visible lesson, not just
                // the original place used to enter that route.
                let current = offset == path.count - 1 && place.reveal == nil && last?.chapter == place.chapter
                let viewport = current ? last ?? place : place
                guard let target = next.restored(viewport) else { break routes }
                // A removed chapter can resolve to its already visible parent.
                if case let .page(prior, _)? = restoredPath.last, prior.chapter == target.chapter,
                   prior.viewportAnchor == target.viewportAnchor, prior.reveal == target.reveal { continue }
                restoredPath.append(.page(target, query: query))
            case let .search(scope):
                if let scope {
                    guard let old = previous.place(scope), let target = next.restored(old) else { break routes }
                    restoredPath.append(.search(scope: target.chapter))
                } else {
                    restoredPath.append(route)
                }
            case .bookmarks:
                restoredPath.append(route)
            }
        }
        index = next
        bookVersion = book.version
        path = restoredPath
        if let target = next.restored(last) {
            remember(target)
        } else {
            last = nil
            defaults.removeObject(forKey: prefix + "place")
        }
    }

    func step(from chapter: String, step: Int) {
        guard case let .page(current, _)? = path.last, current.chapter == chapter,
              let next = index.neighbor(chapter, step: step), let target = index.place(next.id) else { return }
        if path.count > 1, case let .page(prior, _) = path[path.count - 2],
           prior.chapter == target.chapter {
            path.removeLast()
        } else {
            path[path.count - 1] = .page(target)
        }
    }

    func open(_ id: String, query: String? = nil) {
        guard let place = index.place(id) else { return }
        path.append(.page(place, query: query))
    }
}
