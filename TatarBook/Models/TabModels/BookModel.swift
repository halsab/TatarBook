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
    enum Kind: String, Codable { case chapter, block, test, question, word }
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
