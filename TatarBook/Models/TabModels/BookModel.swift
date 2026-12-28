//
//  BookModel.swift
//  TatarBook
//
//  Created by halsab on 26.05.2022.
//

import Foundation

struct BookModel: Serializable {
    let version: String
    let links: [CourseLink]
    let content: [ContentModel]
}

struct CourseLink: Serializable {
    enum Kind: String, Codable, Sendable { case chapter, block, test, question, word }
    let from: String
    let to: String
    let kind: Kind
    let surface: String?
    let anchor: WordAnchor?

    // Addresses a whole token in the untouched Arabic paragraph, not a
    // normalized string or character offset with ambiguous Unicode units.
    struct WordAnchor: Serializable {
        let paragraph: Int
        let token: Int
    }

    init(from: String, to: String, kind: Kind, surface: String?, anchor: WordAnchor? = nil) {
        self.from = from
        self.to = to
        self.kind = kind
        self.surface = surface
        self.anchor = anchor
    }

    private enum CodingKeys: String, CodingKey { case from, to, kind, surface, anchor }
}

extension CourseLink {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(from: try values.decode(String.self, forKey: .from),
                  to: try values.decode(String.self, forKey: .to),
                  kind: try values.decode(Kind.self, forKey: .kind),
                  surface: try values.decodePresent(String.self, forKey: .surface),
                  anchor: try values.decodePresent(WordAnchor.self, forKey: .anchor))
    }
}

// This scalar-based tokenizer is identical to tools/word-anchors.mjs.
// Marks, tatweel and Arabic joining controls belong to the same token,
// whereas bidi isolates, punctuation, and spaces separate tokens. Numbers
// are included in ordinal counting even if not eligible as a word link.
enum InlineWordTokens {
    private static func isToken(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.value == 0x200C || scalar.value == 0x200D { return true }
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .enclosingMark,
             .decimalNumber, .letterNumber, .otherNumber: return true
        default: return false
        }
    }

    static func hasLetter(_ value: String) -> Bool {
        value.unicodeScalars.contains {
            guard $0.value != 0x0640 else { return false } // tatweel alone isn't a word
            switch $0.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
            default: return false
            }
        }
    }

    static func ranges(in paragraph: String) -> [Range<String.Index>] {
        let scalars = paragraph.unicodeScalars
        var ranges: [Range<String.Index>] = []
        var start: String.Index?
        for index in scalars.indices {
            if isToken(scalars[index]) {
                if start == nil { start = index }
            } else if let first = start {
                ranges.append(first..<index)
                start = nil
            }
        }
        if let first = start { ranges.append(first..<scalars.endIndex) }
        return ranges
    }

    // Exact bytes are intentional. Swift String equality would otherwise
    // conflate canonically equivalent spellings and miss stale anchors.
    static func exactRange(surface: String, token: Int, in paragraph: String,
                           ranges: [Range<String.Index>]) -> Range<String.Index>? {
        guard ranges.indices.contains(token), hasLetter(surface) else { return nil }
        let range = ranges[token]
        guard String.Index(range.lowerBound, within: paragraph) != nil,
              String.Index(range.upperBound, within: paragraph) != nil,
              paragraph[range].utf8.elementsEqual(surface.utf8) else { return nil }
        return range
    }
}

// An address can own several authored entries; the source order determines
// display order. Never infer additional entries from a spelling at runtime.
struct InlineWordReference: Identifiable, Sendable {
    let blockID: String
    let anchor: CourseLink.WordAnchor
    let surface: String
    let wordIDs: [String]
    static let scheme = "tatarbook-word"

    let url: URL

    init?(blockID: String, anchor: CourseLink.WordAnchor, surface: String, wordIDs: [String]) {
        guard anchor.paragraph >= 0, anchor.token >= 0,
              let url = URL(string: "\(Self.scheme)://\(blockID)/\(anchor.paragraph)/\(anchor.token)")
        else { return nil }
        self.blockID = blockID
        self.anchor = anchor
        self.surface = surface
        self.wordIDs = wordIDs
        self.url = url
    }

    var id: URL { url }
}

struct InlineWordIndex: Sendable {
    private struct Field: Hashable, Sendable {
        let blockID: String
        let paragraph: Int
    }

    private let byField: [Field: [InlineWordReference]]
    private let byURL: [URL: InlineWordReference]

    init(_ links: [CourseLink]) {
        struct Key: Hashable {
            let from: String
            let anchor: CourseLink.WordAnchor
        }
        var groups: [Key: (surface: String, entries: [String])] = [:]
        for link in links {
            guard link.kind == .word, let anchor = link.anchor, let surface = link.surface else { continue }
            let key = Key(from: link.from, anchor: anchor)
            // Duplicate or contradictory entries have already been rejected
            // by Course.validate. This index uses no search or stem matching.
            if let group = groups[key] {
                groups[key] = (group.surface, group.entries + [link.to])
            } else {
                groups[key] = (surface, [link.to])
            }
        }
        let references = groups.compactMap { key, group in
            InlineWordReference(blockID: key.from, anchor: key.anchor, surface: group.surface, wordIDs: group.entries)
        }
        byField = Dictionary(grouping: references) {
            Field(blockID: $0.blockID, paragraph: $0.anchor.paragraph)
        }.mapValues { $0.sorted { $0.anchor.token < $1.anchor.token } }
        byURL = Dictionary(uniqueKeysWithValues: references.map { ($0.url, $0) })
    }

    func references(blockID: String, paragraph: Int) -> [InlineWordReference] {
        byField[Field(blockID: blockID, paragraph: paragraph)] ?? []
    }

    func reference(for url: URL) -> InlineWordReference? { byURL[url] }

    // Foundation-only so the exact link-run composition can be exercised
    // by the same Linux contract test as the data model.
    func attributedParagraph(_ value: String, blockID: String, paragraph: Int,
                             style: AttributeContainer = AttributeContainer()) -> AttributedString? {
        let references = references(blockID: blockID, paragraph: paragraph)
        guard !references.isEmpty else { return nil }
        let ranges = InlineWordTokens.ranges(in: value)
        var attributed = AttributedString(value)
        var linked = false
        for reference in references {
            guard let range = InlineWordTokens.exactRange(surface: reference.surface,
                    token: reference.anchor.token, in: value, ranges: ranges),
                  let start = AttributedString.Index(range.lowerBound, within: attributed),
                  let end = AttributedString.Index(range.upperBound, within: attributed)
            else { continue }
            var attributes = style
            attributes.link = reference.url
            attributed[start..<end].mergeAttributes(attributes, mergePolicy: .keepNew)
            linked = true
        }
        return linked ? attributed : nil
    }
}
