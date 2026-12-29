import Foundation

/// Startup downloads only this independently versioned catalogue. A work's
/// immutable payload is fetched, verified and cached when the user opens it.
struct LibraryModel: Serializable {
    let version: String
    let works: [LibraryWorkDescriptor]

    struct AuthorGroup: Identifiable {
        let author: String
        let works: [LibraryWorkDescriptor]

        var id: String { author }
    }

    /// Keep the catalogue's authored order within each author, independent of
    /// reading difficulty. The shelf alphabet does not depend on device locale.
    var authorGroups: [AuthorGroup] {
        let locale = Locale(identifier: "tt")
        return Dictionary(grouping: works, by: \.author)
            .map { AuthorGroup(author: $0.key, works: $0.value) }
            .sorted { lhs, rhs in
                let order = lhs.author.compare(rhs.author, options: .caseInsensitive, locale: locale)
                return order == .orderedSame ? lhs.author < rhs.author : order == .orderedAscending
            }
    }
}

struct LibraryWorkDescriptor: Serializable, Identifiable {
    let id: String
    let title: String
    let author: String
    let kind: LibraryWork.Kind
    let level: LibraryWork.Level
    let version: String
    let path: String
    let sha256: String

    func validate() throws {
        guard Course.validID(id), Course.visible(title), Course.visible(author),
              CourseVersion(version) != nil,
              sha256.utf8.count == 64,
              sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              path == "library/works/\(id)/\(sha256).json" else { throw CourseError.invalidContent }
    }
}

/// The wire body contains no duplicate catalogue metadata. Its exact bytes
/// are authenticated by the descriptor's SHA-256 before decoding.
struct LibraryWorkPayload: Serializable {
    let id: String
    let version: String
    let sections: [LibrarySection]
    let links: [CourseLink]

    private static let arabicLetter = try? NSRegularExpression(pattern: #"(?=\p{L})\p{Arabic}"#)
    private static let cyrillicLetter = try? NSRegularExpression(pattern: #"(?=\p{L})\p{Cyrillic}"#)
    private static let anyLetter = try? NSRegularExpression(pattern: #"\p{L}"#)

    func resolve(descriptor: LibraryWorkDescriptor, isReserved: (String) -> Bool, words: [String: Word]) throws -> LibraryWork {
        guard id == descriptor.id, version == descriptor.version else { throw CourseError.invalidContent }
        var ids = Set<String>()
        var paragraphs: [String: String] = [:]
        var arabicLetters = 0, allLetters = 0
        func register(_ id: String) throws {
            guard Course.validID(id), !isReserved(id), ids.insert(id).inserted else { throw CourseError.invalidContent }
        }
        func isScript(_ value: String, _ pattern: NSRegularExpression?) -> Bool {
            pattern?.firstMatch(in: value, range: NSRange(value.startIndex..<value.endIndex, in: value)) != nil
        }
        func visit(_ sections: [LibrarySection], root: Bool) throws {
            guard !sections.isEmpty else { throw CourseError.invalidContent }
            for section in sections {
                guard section.title.map(Course.visible) ?? (root && sections.count == 1),
                      !section.paragraphs.isEmpty || section.sections?.isEmpty == false else { throw CourseError.invalidContent }
                try register(section.id)
                for paragraph in section.paragraphs {
                    let block = paragraph.original
                    guard block.kind == .block, block.role == nil, block.title == nil,
                          block.contents == nil, block.reveal == nil, block.revealFor == nil,
                          block.list == nil, block.hTable == nil, block.vTable == nil, block.rule == nil,
                          let text = block.text, text.usesArabicLayout, text.title == nil, text.footer == nil,
                          let texts = text.texts, texts.count == 1,
                          Course.visible(texts[0]), isScript(texts[0], Self.arabicLetter),
                          Course.visible(paragraph.readingTt), isScript(paragraph.readingTt, Self.cyrillicLetter),
                          !isScript(paragraph.readingTt, Self.arabicLetter) else { throw CourseError.invalidContent }
                    // Original historical editions may quote Cyrillic or Latin words verbatim.
                    let range = NSRange(texts[0].startIndex..<texts[0].endIndex, in: texts[0])
                    arabicLetters += Self.arabicLetter?.numberOfMatches(in: texts[0], range: range) ?? 0
                    allLetters += Self.anyLetter?.numberOfMatches(in: texts[0], range: range) ?? 0
                    try register(block.id)
                    paragraphs[block.id] = texts[0]
                }
                if let children = section.sections { try visit(children, root: false) }
            }
        }
        try visit(sections, root: true)
        guard arabicLetters > allLetters - arabicLetters else { throw CourseError.invalidContent }
        var seen = Set<CourseLink>()
        var rangesByParagraph: [String: [Range<String.Index>]] = [:]
        for link in links {
            guard link.kind == .word, let anchor = link.anchor, anchor.paragraph == 0,
                  let surface = link.surface, let paragraph = paragraphs[link.from],
                  words[link.to] != nil, seen.insert(link).inserted else { throw CourseError.invalidContent }
            let ranges: [Range<String.Index>]
            if let cached = rangesByParagraph[link.from] { ranges = cached }
            else { ranges = InlineWordTokens.ranges(in: paragraph); rangesByParagraph[link.from] = ranges }
            guard InlineWordTokens.exactRange(surface: surface, token: anchor.token, in: paragraph,
                                               ranges: ranges) != nil else { throw CourseError.invalidContent }
        }
        return LibraryWork(id: descriptor.id, title: descriptor.title, author: descriptor.author,
                           kind: descriptor.kind, level: descriptor.level, sections: sections, links: links)
    }
}

/// Resolved reader snapshot. Never decoded as a second wire format.
struct LibraryWork: Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Hashable, CaseIterable, Sendable { case poem, prose }
    enum Level: Int, Codable, Hashable, CaseIterable, Sendable { case beginner = 1, intermediate, advanced }

    let id: String
    let title: String
    let author: String
    let kind: Kind
    let level: Level
    let sections: [LibrarySection]
    var links: [CourseLink] = []
}

struct LibrarySection: Serializable, Identifiable {
    let id: String
    let title: String?
    let paragraphs: [LibraryParagraph]
    /// Genuine nested source sections only. Local paragraphs precede children.
    let sections: [LibrarySection]?
}

struct LibraryParagraph: Serializable, Identifiable {
    let original: ContentModel
    let readingTt: String

    var id: String { original.id }
    var arabic: String { original.text?.texts?.first ?? "" }
}

extension LibrarySection {
    private enum CodingKeys: String, CodingKey { case id, title, paragraphs, sections }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(String.self, forKey: .id),
                  title: try values.decodePresent(String.self, forKey: .title),
                  paragraphs: try values.decode([LibraryParagraph].self, forKey: .paragraphs),
                  sections: try values.decodePresent([LibrarySection].self, forKey: .sections))
    }
}
