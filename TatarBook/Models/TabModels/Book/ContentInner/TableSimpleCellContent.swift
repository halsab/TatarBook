//
//  TableSimpleCellContent.swift
//  TatarBook
//
//  Created by Ha Sab on 25.03.2022.
//

import Foundation

struct TableSimpleCellContent: Serializable {
    let head: String
    let rows: [String]?

    private enum CodingKeys: String, CodingKey { case head, rows }
}

extension TableSimpleCellContent {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(head: try values.decode(String.self, forKey: .head),
                  rows: try values.decodePresent([String].self, forKey: .rows))
    }
}
