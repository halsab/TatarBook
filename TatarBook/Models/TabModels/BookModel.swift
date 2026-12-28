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
