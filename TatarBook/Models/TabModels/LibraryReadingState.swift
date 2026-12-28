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
        // The safe frame can already exclude the bar insets. Use whichever
        // native measurement reports the obstruction; don't add it twice.
        self.init(top: Double(max(safeHost.minY - viewport.minY, innerTop)),
                  bottom: Double(max(viewport.maxY - safeHost.maxY, innerBottom)))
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

struct LibraryViewport: Equatable {
    var top = 0.0
    var maxTop = 0.0
    var visibleHeight = 0.0
    var visibleWidth = 0.0
    var readingClearance = LibraryReadingClearance.zero

    /// A fixed unobstructed reading band, even when the bars are hidden.
    var effectiveHeight: Double { max(0, visibleHeight - readingClearance.top - readingClearance.bottom) }
    var readingTop: Double { top + readingClearance.top }
    var readingBottom: Double { top + visibleHeight - readingClearance.bottom }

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
        let origin = max(0, firstContentTop)
        let meaningfulOffset = lastContentBottom.map { max(0, $0 - origin - effectiveHeight) } ?? maxTop
        return LibraryPageCount(top: max(0, readingTop - origin), maximumOffset: min(maxTop, meaningfulOffset),
                                viewportHeight: effectiveHeight)
    }

    /// The lazy stack may report an estimated zero scroll range before all
    /// rows are laid out. A real end also requires the measured final row.
    func reachedEnd(in extents: [String: LibraryParagraphExtent], revision: Int, lastRowID: String) -> Bool {
        guard effectiveHeight > 0, let final = extents[lastRowID], final.revision == revision,
              final.height > 0 else { return false }
        return final.top + final.height <= readingBottom + LibraryPageCount.layoutTolerance
    }

    func fitsInViewport(in extents: [String: LibraryParagraphExtent], revision: Int, rowIDs: [String]) -> Bool {
        guard effectiveHeight > 0, let lastID = rowIDs.last, let final = extents[lastID],
              rowIDs.allSatisfy({ extents[$0]?.revision == revision && (extents[$0]?.height ?? 0) > 0 })
        else { return false }
        return final.top + final.height <= visibleHeight - readingClearance.bottom + LibraryPageCount.layoutTolerance
    }

    func address(in extents: [String: LibraryParagraphExtent], revision: Int, lastRowID: String? = nil) -> LibraryReadingPosition? {
        guard effectiveHeight > 0 else { return nil }
        let atEnd = lastRowID.map { reachedEnd(in: extents, revision: revision, lastRowID: $0) } ?? self.atEnd
        let visible = extents.filter { $0.value.revision == revision && $0.value.height > 0 }
            .sorted { $0.value.top < $1.value.top }
        let line = readingTop + 8
        // Lazy layout may report prefetched rows while the visible rows have
        // not appeared yet. Never save a row outside the measured viewport.
        guard let entry = visible.first(where: {
            $0.value.top + $0.value.height > line && $0.value.top <= readingBottom
        }) ?? (atEnd ? visible.last(where: { $0.value.top + $0.value.height <= line }) : nil) else { return nil }
        return LibraryReadingPosition(paragraphID: entry.value.leadingParagraphID ?? entry.key,
                                      fraction: (line - entry.value.top) / entry.value.height, atEnd: atEnd,
                                      headingID: entry.value.leadingParagraphID == nil ? nil : entry.key)
    }

    func target(_ position: LibraryReadingPosition, extent: LibraryParagraphExtent, isFirstRow: Bool = false) -> Double {
        // A first-row address at the beginning is the actual scroll limit,
        // not an offset that would skip the clearance above that row.
        if isFirstRow, position.fraction == 0 { return 0 }
        return max(0, extent.top + extent.height * position.fraction - readingClearance.top - 8)
    }
}

/// Reading preferences and last positions are private and separate from the
/// downloaded package. Source-specific keys also prevent Dev/Prod mixups.
struct LibraryReadingState: Codable {
    private(set) var lastWorkID: String?
    private(set) var positions: [String: LibraryReadingPosition] = [:]
    private var progressByWork: [String: Double] = [:]
    var preferences = LibraryReadingPreferences()

    func position(for work: LibraryWork) -> LibraryReadingPosition? {
        LibraryWorkLayout(work).restored(positions[work.id])
    }

    /// The shelf never opens or decodes a work to calculate its progress.
    func progress(for workID: String) -> Double { progressByWork[workID] ?? 0 }

    mutating func remember(workID: String, position: LibraryReadingPosition, progress: Double) {
        lastWorkID = workID
        positions[workID] = position
        progressByWork[workID] = progress.isFinite ? min(1, max(0, progress)) : 0
    }

    static func load(source: String, defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: "library.reading." + source),
              let state = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return state
    }

    func save(source: String, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "library.reading." + source) }
    }

    /// Update one work without overwriting positions saved by another window.
    static func persist(source: String, workID: String, position: LibraryReadingPosition, progress: Double,
                        preferences: LibraryReadingPreferences, defaults: UserDefaults = .standard) {
        var latest = load(source: source, defaults: defaults)
        latest.preferences = preferences
        latest.remember(workID: workID, position: position, progress: progress)
        latest.save(source: source, defaults: defaults)
    }
}
