import CoreGraphics
import Foundation
import Combine

struct ReadingPlace: Hashable, Codable {
    let chapter: String
    var block: String?
    var fraction: Double = 0
    var parents: [String] = []
    // An explicit answer destination never becomes a separate reading page.
    var reveal: String? = nil
    var revealBlock: String? = nil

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
        [title, text?.title, list?.title].compactMap { $0 }.first {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var bookmarkExcerpt: String? {
        let headings = [title, text?.title, list?.title].compactMap { $0 }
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
        for field in [text, list].compactMap({ $0 }) {
            if let title = field.title { lines.append(title) }
            lines += field.texts ?? []
            if let footer = field.footer { lines.append(footer) }
        }
        lines += rule ?? []
        for cell in (vTable ?? []) + (hTable ?? []) {
            lines.append(cell.head)
            lines += cell.rows ?? []
        }
        return lines
    }
}

// Normalize only the index. Highlight against original character boundaries.
enum BookSearch {
    static func normalize(_ text: String) -> String {
        let lower = text.lowercased().precomposedStringWithCanonicalMapping
        return String(String.UnicodeScalarView(lower.unicodeScalars.filter {
            switch $0.value {
            case 0x2066...0x2069, 0x200E, 0x200F, 0x061C, 0x064B...0x0652, 0x0670: return false
            default: return true
            }
        }))
    }

    static func match(_ query: String, in text: String) -> Range<String.Index>? {
        let needle = normalize(query)
        guard !needle.isEmpty else { return nil }
        if let range = text.range(of: query, options: .caseInsensitive) { return range }
        var offsets: [String.Index] = []
        var folded = ""
        for i in text.indices {
            let value = normalize(String(text[i]))
            offsets += Array(repeating: i, count: value.utf16.count)
            folded.append(value)
        }
        guard let range = folded.range(of: needle) else { return nil }
        let ns = NSRange(range, in: folded)
        guard ns.length > 0, ns.location + ns.length <= offsets.count else { return nil }
        return offsets[ns.location]..<text.index(after: offsets[ns.location + ns.length - 1])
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
        // Explicit targets are validated against siblings, independent of order.
        // Old cached courses have no revealFor and retain the original adjacency
        // rule. A malformed or duplicate helper stays readable instead of being lost.
        let visibleSiblings = Set(items.filter { $0.revealKind == nil }.map(\.id))
        var preceding: String?
        for node in items {
            if !insideReveal, let kind = node.revealKind {
                let anchor: String?
                if let explicit = node.revealFor {
                    anchor = visibleSiblings.contains(explicit) ? explicit : nil
                } else {
                    anchor = preceding ?? path.last
                }
                if let anchor, revealsByAnchor[anchor] == nil {
                    revealAnchors[node.id] = anchor
                    revealsByAnchor[anchor] = RevealItem(id: node.id, kind: kind, title: node.bookmarkHeading)
                }
            } else if node.revealKind == nil {
                preceding = node.id
            }
            nodes[node.id] = node
            parents[node.id] = path
            if node.kind == .chapter {
                chapters.append(node.id)
                if let title = node.title { add(title, node.id, rank: 1) }
                visit(node.contents ?? [], parents: path + [node.id], insideReveal: insideReveal || revealAnchors[node.id] != nil)
            } else {
                if let heading = node.heading { add(heading, node.id, rank: 2) }
                for text in node.passages where text != node.heading {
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
        guard !needle.isEmpty else { return [] }
        var best: [String: Hit] = [:]
        for (i, f) in fields.enumerated() where f.normalized.contains(needle) {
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
        return ids.compactMap { nodes[$0]?.title }.joined(separator: " › ")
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
        let ordered = frames.filter { $0.value.height > 0 }.sorted { $0.value.minY < $1.value.minY }
        guard let entry = ordered.first(where: { $0.value.maxY > line }) ?? ordered.last,
              var target = place(entry.key), target.chapter == chapter else { return nil }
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

final class BookViewModel: ObservableObject {
    @Published private(set) var index: BookIndex
    @Published var path: [BookRoute] = []
    @Published private(set) var saved: [String]
    @Published private(set) var last: ReadingPlace?
    private let defaults: UserDefaults
    private let prefix: String

    init(_ book: BookModel, source: String, defaults: UserDefaults = .standard) {
        let key = "reading." + source + "."
        let index = BookIndex(book)
        self.index = index
        self.defaults = defaults
        prefix = key
        saved = defaults.stringArray(forKey: key + "marks") ?? []
        let position = defaults.data(forKey: key + "place").flatMap {
            try? JSONDecoder().decode(ReadingPlace.self, from: $0)
        }
        last = index.restored(position)
    }

    func remember(_ place: ReadingPlace) {
        let place = place.withoutReveal
        guard place != last, let data = try? JSONEncoder().encode(place) else { return }
        last = place
        defaults.set(data, forKey: prefix + "place")
    }

    func toggle(_ id: String) {
        if saved.contains(id) { saved.removeAll { $0 == id } }
        else if index.nodes[id]?.kind == .block { saved.insert(id, at: 0) }
        defaults.set(saved, forKey: prefix + "marks")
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
                   prior.block == target.block, prior.reveal == target.reveal { continue }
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
        path[path.count - 1] = .page(target)
    }

    func open(_ id: String, query: String? = nil) {
        guard let place = index.place(id) else { return }
        path.append(.page(place, query: query))
    }
}
