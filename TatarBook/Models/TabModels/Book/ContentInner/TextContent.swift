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
    var usesOrderedList: Bool { style == "ordered" }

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
        title = values.contains(.title) ? try values.decode(String.self, forKey: .title) : nil
        texts = values.contains(.texts) ? try values.decode([String].self, forKey: .texts) : nil
        footer = values.contains(.footer) ? try values.decode(String.self, forKey: .footer) : nil
        style = values.contains(.style) ? try values.decode(String.self, forKey: .style) : nil
    }
}
