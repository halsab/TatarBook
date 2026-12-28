//
//  ContentModel.swift
//  TatarBook
//
//  Created by Ha Sab on 23.03.2022.
//

import Foundation

struct ContentModel: Serializable, Identifiable {
    enum Kind: String, Codable, Sendable { case chapter, block }
    enum Role: String, Codable, Sendable { case section, lesson, practice, answer, reading, reference }
    let role: Role?
    let id: String
    let kind: Kind
    let title: String?
    
    let text: TextContent?
    let list: TextContent?
    
    let vTable: [TableSimpleCellContent]?
    let hTable: [TableSimpleCellContent]?
    
    let rule: [String]?
    
    let contents: [ContentModel]?
    // Ordinary content has no reveal marker. Course validation requires
    // a recognized reveal type and an explicit owner for each helper.
    var reveal: String? = nil
    // Required for a recognized reveal; ordinary content omits this field.
    var revealFor: String? = nil

    private enum CodingKeys: String, CodingKey {
        case role, id, kind, title, text, list, vTable, hTable, rule, contents, reveal, revealFor
    }

    var revealKind: BookRevealKind? {
        if kind == .chapter, role == .answer { return .answer }
        guard kind == .block, let reveal else { return nil }
        return BookRevealKind(rawValue: reveal)
    }
}

// Keep the memberwise initializer for in-memory reader models and fixtures.
extension ContentModel {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            role: try values.decodePresent(Role.self, forKey: .role),
            id: try values.decode(String.self, forKey: .id),
            kind: try values.decode(Kind.self, forKey: .kind),
            title: try values.decodePresent(String.self, forKey: .title),
            text: try values.decodePresent(TextContent.self, forKey: .text),
            list: try values.decodePresent(TextContent.self, forKey: .list),
            vTable: try values.decodePresent([TableSimpleCellContent].self, forKey: .vTable),
            hTable: try values.decodePresent([TableSimpleCellContent].self, forKey: .hTable),
            rule: try values.decodePresent([String].self, forKey: .rule),
            contents: try values.decodePresent([ContentModel].self, forKey: .contents),
            reveal: try values.decodePresent(String.self, forKey: .reveal),
            revealFor: try values.decodePresent(String.self, forKey: .revealFor)
        )
    }
}

enum BookRevealKind: String, Hashable, Sendable {
    case answer, translation, hint

    var label: String {
        switch self {
        case .answer: return "Җавап"
        case .translation: return "Укылышы"
        case .hint: return "Ярдәм"
        }
    }

    var symbol: String {
        switch self {
        case .answer: return "checkmark.circle"
        case .translation: return "character.bubble"
        case .hint: return "lightbulb"
        }
    }
}
