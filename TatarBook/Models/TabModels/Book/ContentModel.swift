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
}
