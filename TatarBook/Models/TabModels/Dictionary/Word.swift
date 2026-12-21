//
//  Word.swift
//  TatarBook
//
//  Created by halsab on 01.06.2022.
//

import Foundation

struct Word: Serializable {
    let tatar: String
    let oldTatar: String
    let ru: [String]?
    let explanationTt: String?

    init(tatar: String, oldTatar: String, ru: [String]? = nil, explanationTt: String? = nil) {
        self.tatar = tatar
        self.oldTatar = oldTatar
        self.ru = ru
        self.explanationTt = explanationTt
    }

    private enum CodingKeys: String, CodingKey {
        case tatar, oldTatar, ru, explanationTt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        tatar = try values.decode(String.self, forKey: .tatar)
        oldTatar = try values.decode(String.self, forKey: .oldTatar)
        ru = try? values.decodeIfPresent([String].self, forKey: .ru)
        explanationTt = try? values.decodeIfPresent(String.self, forKey: .explanationTt)
    }
    
    var searchString: String {
        (tatar + oldTatar).lowercased()
    }
}
