import Foundation

/// An address in the source, independent of screen size, script and font.
struct LibraryReadingPosition: Codable, Equatable {
    let paragraphID: String
    let fraction: Double
    let atEnd: Bool
    /// A real section heading immediately before this source paragraph.
    let headingID: String?

    var rowID: String { headingID ?? paragraphID }

    init(paragraphID: String, fraction: Double = 0, atEnd: Bool = false, headingID: String? = nil) {
        self.paragraphID = paragraphID
        self.fraction = fraction.isFinite ? min(1, max(0, fraction)) : 0
        self.atEnd = atEnd
        self.headingID = headingID
    }
}

enum LibraryScript: String, Codable { case arabic, cyrillic }

struct LibraryReadingPreferences: Codable, Equatable {
    static let minimumSize = 16
    static let maximumSize = 36
    static let defaultArabicSize = 24
    static let defaultCyrillicSize = 18

    var script: LibraryScript = .arabic
    private(set) var arabicSize = LibraryReadingPreferences.defaultArabicSize
    private(set) var cyrillicSize = LibraryReadingPreferences.defaultCyrillicSize

    var textSize: Int { size(for: script) }

    func size(for script: LibraryScript) -> Int {
        script == .arabic ? arabicSize : cyrillicSize
    }

    mutating func setTextSize(_ size: Int, for script: LibraryScript? = nil) {
        let clamped = Self.clamp(size)
        switch script ?? self.script {
        case .arabic: arabicSize = clamped
        case .cyrillic: cyrillicSize = clamped
        }
    }

    private static func clamp(_ size: Int) -> Int {
        min(maximumSize, max(minimumSize, size))
    }

    private enum CodingKeys: String, CodingKey { case script, arabicSize, cyrillicSize, textSize }

    init() {}

    // Keep saved positions when the earlier single reading size is replaced
    // with separate settings. The Cyrillic default is intentionally smaller.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        script = try container.decodeIfPresent(LibraryScript.self, forKey: .script) ?? .arabic
        let previous = try container.decodeIfPresent(Int.self, forKey: .textSize)
        arabicSize = Self.clamp(try container.decodeIfPresent(Int.self, forKey: .arabicSize) ?? previous ?? Self.defaultArabicSize)
        cyrillicSize = Self.clamp(try container.decodeIfPresent(Int.self, forKey: .cyrillicSize) ?? Self.defaultCyrillicSize)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(script, forKey: .script)
        try container.encode(arabicSize, forKey: .arabicSize)
        try container.encode(cyrillicSize, forKey: .cyrillicSize)
    }
}

/// Historical prose line breaks are the printed line ends, not paragraph
/// boundaries. Reflow these as ordinary spaces, but retain explicit blank
/// lines and every verse line. The source and word-token ordinal are unchanged.
extension LibraryParagraph {
    func displayText(script: LibraryScript, kind: LibraryWork.Kind) -> String {
        let text = script == .arabic ? arabic : readingTt
        guard kind == .prose else { return text }
        return text.replacingOccurrences(of: #"(?<!\n)\n(?!\n)"#, with: " ", options: .regularExpression)
    }
}

/// The same stable paragraph sequence drives reading, progress and the real
/// section outline. Source headings are metadata; no synthetic chapters.
struct LibraryWorkLayout {
    struct OutlineEntry: Identifiable {
        let id: String
        let title: String
        let firstParagraphID: String
        let children: [OutlineEntry]
    }

    enum Row: Identifiable {
        case heading(id: String, title: String, firstParagraphID: String)
        case paragraph(LibraryParagraph)

        var id: String {
            switch self {
            case let .heading(id, _, _): id
            case let .paragraph(paragraph): paragraph.id
            }
        }
        var leadingParagraphID: String? {
            if case let .heading(_, _, paragraphID) = self { return paragraphID }
            return nil
        }
    }

    let paragraphs: [LibraryParagraph]
    let rows: [Row]
    let rowIDs: [String]
    let outline: [OutlineEntry]
    private let index: [String: Int]
    private let sectionForParagraph: [String: String]
    private let headingParagraph: [String: String]
    private let weights: [Double]
    private let total: Double

    init(_ work: LibraryWork) {
        var ordered: [LibraryParagraph] = []
        var displayed: [Row] = []
        var sections: [String: String] = [:]
        var headings: [String: String] = [:]
        func firstParagraph(_ section: LibrarySection) -> LibraryParagraph? {
            if let first = section.paragraphs.first { return first }
            for child in section.sections ?? [] {
                if let first = firstParagraph(child) { return first }
            }
            return nil
        }
        func walk(_ nodes: [LibrarySection], parent: String? = nil) -> [OutlineEntry] {
            var entries: [OutlineEntry] = []
            for node in nodes {
                let start = ordered.count
                let isWorkContainer = parent == nil && nodes.count == 1 && node.title == work.title
                let sectionID = node.title == nil || isWorkContainer ? parent : node.id
                // Show only real authored source headings, never repeat the
                // work title or a heading already present as a paired paragraph.
                if let title = node.title, let first = firstParagraph(node),
                   !isWorkContainer, title != first.readingTt, title != first.arabic {
                    displayed.append(.heading(id: node.id, title: title, firstParagraphID: first.id))
                    headings[node.id] = first.id
                }
                ordered.append(contentsOf: node.paragraphs)
                displayed.append(contentsOf: node.paragraphs.map(Row.paragraph))
                if let sectionID {
                    for paragraph in node.paragraphs { sections[paragraph.id] = sectionID }
                }
                let nested = walk(node.sections ?? [], parent: sectionID)
                if let title = node.title, !isWorkContainer, ordered.indices.contains(start) {
                    entries.append(OutlineEntry(id: node.id, title: title,
                        firstParagraphID: ordered[start].id, children: nested))
                } else {
                    entries.append(contentsOf: nested)
                }
            }
            return entries
        }
        outline = walk(work.sections)
        paragraphs = ordered
        rows = displayed
        rowIDs = displayed.map(\.id)
        headingParagraph = headings
        index = Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($0.element.id, $0.offset) })
        sectionForParagraph = sections
        // Original source length is independent of literal Cyrillic, reflow
        // and font. Weighting by paragraph length avoids equal-step progress
        // for a one-line verse and a multi-page paragraph.
        var prefix = [0.0]
        for paragraph in ordered { prefix.append((prefix.last ?? 0) + Double(max(1, paragraph.arabic.count))) }
        weights = prefix
        total = prefix.last ?? 0
    }

    func restored(_ position: LibraryReadingPosition?) -> LibraryReadingPosition? {
        if let position, index[position.paragraphID] != nil {
            let heading = position.headingID.flatMap { headingParagraph[$0] == position.paragraphID ? $0 : nil }
            return LibraryReadingPosition(paragraphID: position.paragraphID,
                fraction: position.headingID != nil && heading == nil ? 0 : position.fraction,
                atEnd: position.atEnd, headingID: heading)
        }
        return paragraphs.first.map { first in
            let leadingHeading = rows.first.flatMap { $0.leadingParagraphID == first.id ? $0.id : nil }
            return LibraryReadingPosition(paragraphID: first.id, headingID: leadingHeading)
        }
    }

    func progress(_ position: LibraryReadingPosition?) -> Double {
        guard let position = restored(position), let i = index[position.paragraphID], total > 0 else { return 0 }
        if position.atEnd { return 1 }
        let fraction = position.headingID == nil ? position.fraction : 0
        return min(1, max(0, (weights[i] + (weights[i + 1] - weights[i]) * fraction) / total))
    }

    func sectionID(for paragraphID: String) -> String? { sectionForParagraph[paragraphID] }

    func position(in sectionID: String) -> LibraryReadingPosition? {
        firstParagraph(in: sectionID).map { LibraryReadingPosition(paragraphID: $0,
            headingID: headingParagraph[sectionID] == $0 ? sectionID : nil) }
    }

    func firstParagraph(in sectionID: String) -> String? {
        func find(_ entries: [OutlineEntry]) -> String? {
            for entry in entries {
                if entry.id == sectionID { return entry.firstParagraphID }
                if let result = find(entry.children) { return result }
            }
            return nil
        }
        return find(outline)
    }
}

/// A work is prepared once outside SwiftUI view construction. All fields are
/// immutable value snapshots (including AttributedString and link indexes);
/// the frozen object is safe to hand from the preparation task to the UI.
final class LibraryPreparedWork: @unchecked Sendable {
    struct Paragraph {
        let arabic: String
        let cyrillic: String
        let linkedArabic: AttributedString?

        func text(for script: LibraryScript) -> String {
            script == .arabic ? arabic : cyrillic
        }
    }

    let layout: LibraryWorkLayout
    let words: InlineWordIndex
    let paragraphs: [String: Paragraph]

    private init(layout: LibraryWorkLayout, words: InlineWordIndex, paragraphs: [String: Paragraph]) {
        self.layout = layout
        self.words = words
        self.paragraphs = paragraphs
    }

    /// Look up the already prepared counterpart of precisely one original
    /// source paragraph or stanza. Headings and Cyrillic mode have no reveal.
    func paragraphReading(for id: String, displayedScript: LibraryScript) -> String? {
        guard displayedScript == .arabic else { return nil }
        return paragraphs[id]?.cyrillic
    }

    static func prepare(_ work: LibraryWork, isCancelled: () -> Bool = { false }) -> LibraryPreparedWork? {
        guard !isCancelled() else { return nil }
        let layout = LibraryWorkLayout(work)
        let words = InlineWordIndex(work.links)
        var paragraphs: [String: Paragraph] = [:]
        paragraphs.reserveCapacity(layout.paragraphs.count)
        for paragraph in layout.paragraphs {
            guard !isCancelled() else { return nil }
            let arabic = paragraph.displayText(script: .arabic, kind: work.kind)
            let cyrillic = paragraph.displayText(script: .cyrillic, kind: work.kind)
            let linked = words.attributedParagraph(arabic, blockID: paragraph.id, paragraph: 0)
            paragraphs[paragraph.id] = Paragraph(arabic: arabic, cyrillic: cyrillic, linkedArabic: linked)
        }
        guard !isCancelled() else { return nil }
        return LibraryPreparedWork(layout: layout, words: words, paragraphs: paragraphs)
    }

    static func prepareAsync(_ work: LibraryWork) async throws -> LibraryPreparedWork {
        try Task.checkCancellation()
        let task = Task.detached(priority: .userInitiated) {
            prepare(work, isCancelled: { Task.isCancelled })
        }
        return try await withTaskCancellationHandler {
            let prepared = await task.value
            try Task.checkCancellation()
            guard let prepared else { throw CancellationError() }
            return prepared
        } onCancel: { task.cancel() }
    }

}

/// The native navigation host can move or change size when its bars hide.
/// Keep the reader positioned in the device viewport captured outside that
/// host, in both dimensions, regardless of its changing local origin.
struct LibraryReaderPlacement: Equatable {
    let viewport: CGRect
    let host: CGRect

    var size: CGSize { viewport.size }
    var center: CGPoint {
        CGPoint(x: viewport.midX - host.minX, y: viewport.midY - host.minY)
    }

    var frameInWindow: CGRect {
        CGRect(x: host.minX + center.x - size.width / 2,
               y: host.minY + center.y - size.height / 2,
               width: size.width, height: size.height)
    }
}

/// Content-only clearance derived from the native navigation host's safe
/// reading frame. It is captured while the native bars are visible and stays
/// constant when those bars hide, so no scroll origin or text layout changes.
struct LibraryReadingClearance: Equatable {
    let top: Double
    let bottom: Double

    static let zero = Self(top: 0, bottom: 0)

    init(top: Double, bottom: Double) {
        self.top = max(0, top)
        self.bottom = max(0, bottom)
    }

    init(viewport: CGRect, safeHost: CGRect, innerTop: CGFloat = 0, innerBottom: CGFloat = 0) {
        // The outer reader frame is already inside the device safe area.
        // Prefer the actual native content edge in the same coordinate
        // space: an inner inset can include status-bar space already
        // excluded from the outer viewport. Only use it when the host
        // actually extends to the reader's top edge.
        let topObstruction = safeHost.minY - viewport.minY
        self.init(top: Double(topObstruction > 0.5 ? topObstruction : innerTop),
                  bottom: Double(max(viewport.maxY - safeHost.maxY, innerBottom)))
    }

    /// The ScrollView can already contribute part of the top obstruction as
    /// a native content inset. Reserve only the remainder and a small reading
    /// margin; never stack a full duplicate safe-area padding on top.
    func topPadding(nativeInset: Double) -> Double {
        top + 8 - nativeInset
    }

    /// Keep the already-approved physical bottom clearance even if the
    /// system changes its own inset while the controls animate.
    func bottomPadding(nativeInset: Double, baselineInset: Double) -> Double {
        bottom + 16 + baselineInset - nativeInset
    }

    var hasBothBars: Bool { top > 0 && bottom > 0 }
}

/// Coupled measurement prevents a resize notification from carrying the
/// previous native host's bar geometry.
struct LibraryReadingMeasurement: Equatable {
    let viewportSize: CGSize
    let clearance: LibraryReadingClearance
}

/// Page numbers describe screens of rendered content, not character counts.
struct LibraryPageCount: Equatable {
    static let layoutTolerance = 0.5
    let current: Int
    let total: Int

    init(top: Double, maximumOffset: Double, viewportHeight: Double) {
        guard viewportHeight.isFinite, viewportHeight > 0,
              maximumOffset.isFinite, maximumOffset >= 0, top.isFinite else {
            current = 1; total = 1; return
        }
        // Tolerate sub-point layout rounding rather than adding an empty page.
        let tolerance = Self.layoutTolerance
        total = max(1, Int(ceil(max(0, maximumOffset - tolerance) / viewportHeight)) + 1)
        if top >= maximumOffset - tolerance {
            current = total
        } else {
            current = min(total, max(1, Int(floor(max(0, top) / viewportHeight)) + 1))
        }
    }
}

/// The geometry measurement is transient; only the source position is saved.
struct LibraryParagraphExtent: Equatable {
    let top: Double
    let height: Double
    let revision: Int
    var leadingParagraphID: String? = nil
}

/// The measured layout is frozen on a geometry preference change, never
/// sorted or scanned afresh for every scroll-offset notification.
struct LibraryMeasuredRows {
    private struct Entry {
        let id: String
        let extent: LibraryParagraphExtent
        var bottom: Double { extent.top + extent.height }
    }

    let revision: Int
    let hasEveryRow: Bool
    private let extents: [String: LibraryParagraphExtent]
    private let ordered: [Entry]
    private let monotonicBottom: Bool

    init(extents: [String: LibraryParagraphExtent], revision: Int, rowIDs: [String]? = nil) {
        self.revision = revision
        self.extents = extents
        func valid(_ id: String, _ extent: LibraryParagraphExtent) -> Entry? {
            guard extent.revision == revision, extent.height > 0 else { return nil }
            return Entry(id: id, extent: extent)
        }
        var entries: [Entry]
        if let rowIDs {
            // The actual VStack is already in source order. Normally no sort.
            entries = rowIDs.compactMap { id in extents[id].flatMap { valid(id, $0) } }
            hasEveryRow = entries.count == rowIDs.count
        } else {
            entries = extents.compactMap { valid($0.key, $0.value) }
            hasEveryRow = false
        }
        if !zip(entries, entries.dropFirst()).allSatisfy({ pair in pair.0.extent.top <= pair.1.extent.top }) {
            entries.sort { $0.extent.top < $1.extent.top }
        }
        ordered = entries
        monotonicBottom = zip(entries, entries.dropFirst()).allSatisfy { pair in pair.0.bottom <= pair.1.bottom }
    }

    func extent(for id: String) -> LibraryParagraphExtent? {
        guard let extent = extents[id], extent.revision == revision, extent.height > 0 else { return nil }
        return extent
    }

    func address(line: Double, visibleBottom: Double, atEnd: Bool) -> LibraryReadingPosition? {
        let entry: Entry?
        if monotonicBottom {
            // First row whose bottom is strictly after the reading line.
            // Non-overlapping source rows give monotonic bottom coordinates.
            var low = 0, high = ordered.count
            while low < high {
                let mid = low + (high - low) / 2
                if ordered[mid].bottom <= line { low = mid + 1 }
                else { high = mid }
            }
            if ordered.indices.contains(low), ordered[low].extent.top <= visibleBottom {
                entry = ordered[low]
            } else if atEnd, low > 0 {
                entry = ordered[low - 1]
            } else { entry = nil }
        } else {
            // A transient overlap during layout is unusual but must have the
            // same semantics as the previous sorted linear scan.
            entry = ordered.first { $0.bottom > line && $0.extent.top <= visibleBottom }
                ?? (atEnd ? ordered.last { $0.bottom <= line } : nil)
        }
        guard let entry else { return nil }
        return LibraryReadingPosition(paragraphID: entry.extent.leadingParagraphID ?? entry.id,
            fraction: (line - entry.extent.top) / entry.extent.height, atEnd: atEnd,
            headingID: entry.extent.leadingParagraphID == nil ? nil : entry.id)
    }
}

struct LibraryViewport: Equatable {
    var top = 0.0
    var maxTop = 0.0
    var visibleHeight = 0.0
    var visibleWidth = 0.0
    var readingClearance = LibraryReadingClearance.zero
    var nativeTopInset = 0.0
    var nativeBottomInset = 0.0

    /// A fixed unobstructed reading band, even when the bars are hidden.
    /// Row extents use the scroll content's coordinates (without its native
    /// inset); `top` is measured from the real, inset-inclusive scroll start.
    var effectiveHeight: Double { max(0, visibleHeight - readingClearance.top - readingClearance.bottom) }
    var readingTop: Double { top + readingClearance.top - nativeTopInset }
    var readingBottom: Double { top + visibleHeight - readingClearance.bottom - nativeTopInset }

    var atEnd: Bool { visibleHeight > 0 && top >= maxTop - LibraryPageCount.layoutTolerance }

    func resized(from old: LibraryViewport) -> Bool {
        old.visibleHeight > 0 &&
            (abs(old.visibleHeight - visibleHeight) > LibraryPageCount.layoutTolerance ||
             abs(old.visibleWidth - visibleWidth) > LibraryPageCount.layoutTolerance)
    }
    var pageCount: LibraryPageCount { pageCount(lastContentBottom: nil) }

    func pageCount(firstContentTop: Double = 0, lastContentBottom: Double?) -> LibraryPageCount {
        // Only meaningful text counts: neither leading clearance nor trailing
        // scroll padding creates a phantom page.
        // A native inset can exceed the required clearance; compensating
        // padding then places the first row before the raw content origin.
        let origin = firstContentTop
        let meaningfulOffset = lastContentBottom.map { max(0, $0 - origin - effectiveHeight) } ?? maxTop
        return LibraryPageCount(top: max(0, readingTop - origin), maximumOffset: min(maxTop, meaningfulOffset),
                                viewportHeight: effectiveHeight)
    }

    /// The lazy stack may report an estimated zero scroll range before all
    /// rows are laid out. A real end also requires the measured final row.
    func reachedEnd(in extents: [String: LibraryParagraphExtent], revision: Int, lastRowID: String) -> Bool {
        reachedEnd(in: LibraryMeasuredRows(extents: extents, revision: revision), lastRowID: lastRowID)
    }

    func fitsInViewport(in extents: [String: LibraryParagraphExtent], revision: Int, rowIDs: [String]) -> Bool {
        guard let lastID = rowIDs.last else { return false }
        return fitsInViewport(in: LibraryMeasuredRows(extents: extents, revision: revision, rowIDs: rowIDs),
                              lastRowID: lastID)
    }

    func address(in extents: [String: LibraryParagraphExtent], revision: Int, lastRowID: String? = nil) -> LibraryReadingPosition? {
        address(in: LibraryMeasuredRows(extents: extents, revision: revision), lastRowID: lastRowID)
    }

    func address(in measured: LibraryMeasuredRows, lastRowID: String? = nil) -> LibraryReadingPosition? {
        guard effectiveHeight > 0 else { return nil }
        let end = lastRowID.map { reachedEnd(in: measured, lastRowID: $0) } ?? atEnd
        return measured.address(line: readingTop + 8, visibleBottom: readingBottom, atEnd: end)
    }

    func reachedEnd(in measured: LibraryMeasuredRows, lastRowID: String) -> Bool {
        guard effectiveHeight > 0, let final = measured.extent(for: lastRowID) else { return false }
        return final.top + final.height <= readingBottom + LibraryPageCount.layoutTolerance
    }

    func fitsInViewport(in measured: LibraryMeasuredRows, lastRowID: String) -> Bool {
        guard effectiveHeight > 0, measured.hasEveryRow, let final = measured.extent(for: lastRowID) else { return false }
        return final.top + final.height + nativeTopInset <= visibleHeight - readingClearance.bottom + LibraryPageCount.layoutTolerance
    }

    func target(_ position: LibraryReadingPosition, extent: LibraryParagraphExtent, isFirstRow: Bool = false) -> Double {
        // A first-row address at the beginning is the actual scroll limit,
        // not an offset that would skip the clearance above that row.
        if isFirstRow, position.fraction == 0 { return 0 }
        return max(0, extent.top + extent.height * position.fraction + nativeTopInset - readingClearance.top - 8)
    }
}

/// Reading preferences and last positions are private and separate from the
/// downloaded package. Source-specific keys also prevent Dev/Prod mixups.
struct LibraryReadingState: Codable, Equatable {
    private(set) var lastWorkID: String?
    private(set) var positions: [String: LibraryReadingPosition] = [:]
    private var progressByWork: [String: Double] = [:]
    private var lastChapterByCollection: [String: String]?
    var preferences = LibraryReadingPreferences()

    func position(for work: LibraryWork) -> LibraryReadingPosition? {
        LibraryWorkLayout(work).restored(positions[work.id])
    }

    func position(for workID: String) -> LibraryReadingPosition? { positions[workID] }

    /// The shelf never opens or decodes a work to calculate its progress.
    func progress(for workID: String) -> Double { progressByWork[workID] ?? 0 }

    func lastChapter(for collectionID: String) -> String? { lastChapterByCollection?[collectionID] }

    func completedChapters(in collection: LibraryCollection, available: [LibraryWorkDescriptor]) -> Int {
        let ready = Set(available.map(\.id))
        return collection.chapters.filter { ready.contains($0.id) && progress(for: $0.id) >= 1 }.count
    }

    mutating func activate(workID: String, collectionID: String?) {
        lastWorkID = workID
        if let collectionID {
            var chapters = lastChapterByCollection ?? [:]
            chapters[collectionID] = workID
            lastChapterByCollection = chapters
        }
    }

    mutating func remember(workID: String, position: LibraryReadingPosition, progress: Double,
                           collectionID: String? = nil, makeCurrent: Bool = true) {
        if makeCurrent { activate(workID: workID, collectionID: collectionID) }
        positions[workID] = position
        progressByWork[workID] = progress.isFinite ? min(1, max(0, progress)) : 0
    }

    static func storedData(source: String, defaults: UserDefaults = .standard) -> Data? {
        defaults.data(forKey: "library.reading." + source)
    }

    static func decode(_ data: Data?) -> Self {
        guard let data, let state = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return state
    }

    static func load(source: String, defaults: UserDefaults = .standard) -> Self {
        decode(storedData(source: source, defaults: defaults))
    }

    func save(source: String, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "library.reading." + source) }
    }

    static func activate(source: String, workID: String, collectionID: String,
                         defaults: UserDefaults = .standard) {
        let previous = load(source: source, defaults: defaults)
        var latest = previous
        latest.activate(workID: workID, collectionID: collectionID)
        if latest != previous { latest.save(source: source, defaults: defaults) }
    }

    /// Update one work without overwriting positions saved by another window.
    @discardableResult
    static func persist(source: String, workID: String, position: LibraryReadingPosition, progress: Double,
                        preferences: LibraryReadingPreferences, collectionID: String? = nil,
                        makeCurrent: Bool = true, defaults: UserDefaults = .standard) -> Bool {
        let previous = load(source: source, defaults: defaults)
        var latest = previous
        if makeCurrent { latest.preferences = preferences }
        latest.remember(workID: workID, position: position, progress: progress,
                        collectionID: collectionID, makeCurrent: makeCurrent)
        guard latest != previous else { return false }
        latest.save(source: source, defaults: defaults)
        return true
    }
}
