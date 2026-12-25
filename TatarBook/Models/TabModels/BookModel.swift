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

    private enum CodingKeys: String, CodingKey { case from, to, kind, surface }
}

extension CourseLink {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(from: try values.decode(String.self, forKey: .from),
                  to: try values.decode(String.self, forKey: .to),
                  kind: try values.decode(Kind.self, forKey: .kind),
                  surface: try values.decodePresent(String.self, forKey: .surface))
    }
}
