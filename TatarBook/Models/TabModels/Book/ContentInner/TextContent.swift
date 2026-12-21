//
//  TextContent.swift
//  TatarBook
//
//  Created by Ha Sab on 23.03.2022.
//

import Foundation

struct TextContent: Serializable {
    let title: String?
    let texts: [String]?
    let footer: String?
    let style: String?

    var usesArabicLayout: Bool { style == "arabic" }

    init(title: String?, texts: [String]?, footer: String?, style: String? = nil) {
        self.title = title
        self.texts = texts
        self.footer = footer
        self.style = style
    }

    private enum CodingKeys: String, CodingKey {
        case title, texts, footer, style
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        title = try values.decodeIfPresent(String.self, forKey: .title)
        texts = try values.decodeIfPresent([String].self, forKey: .texts)
        footer = try values.decodeIfPresent(String.self, forKey: .footer)
        style = try? values.decodeIfPresent(String.self, forKey: .style)
    }
}
