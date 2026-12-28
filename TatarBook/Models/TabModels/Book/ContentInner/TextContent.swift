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

    struct ScriptRun: Hashable {
        let text: String
        let isArabic: Bool
    }

    static func isStandaloneArabic(_ value: String) -> Bool {
        value.range(of: #"\p{Arabic}"#, options: .regularExpression) != nil
            && value.range(of: #"[\p{Latin}\p{Cyrillic}]"#, options: .regularExpression) == nil
    }

    static func scriptRuns(_ value: String) -> [ScriptRun] {
        var runs: [ScriptRun] = []
        for line in value.components(separatedBy: "\n") {
            let arabic = isStandaloneArabic(line)
            if let last = runs.last, last.isArabic == arabic {
                runs[runs.count - 1] = ScriptRun(text: last.text + "\n" + line, isArabic: arabic)
            } else {
                runs.append(ScriptRun(text: line, isArabic: arabic))
            }
        }
        return runs
    }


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
