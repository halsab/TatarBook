//
//  ContentModel.swift
//  TatarBook
//
//  Created by Ha Sab on 23.03.2022.
//

import Foundation

struct ContentModel: Serializable, Identifiable {
    enum Kind: String, Codable { case chapter, block }
    enum Role: String, Codable { case section, lesson, practice, answer, reading, reference }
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
    // Optional on the wire: old data has no marker and unknown future values
    // remain ordinary readable content instead of invalidating the course.
    var reveal: String? = nil
    // Required for a recognized reveal; ordinary content omits this field.
    var revealFor: String? = nil

    var revealKind: BookRevealKind? {
        if kind == .chapter, role == .answer { return .answer }
        guard kind == .block, let reveal else { return nil }
        return BookRevealKind(rawValue: reveal)
    }
}

enum BookRevealKind: String, Hashable {
    case answer, translation, hint

    var label: String {
        switch self {
        case .answer: return "Җавап"
        case .translation: return "Тәрҗемә"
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
