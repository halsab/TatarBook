//
//  BookContent.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import Foundation

enum BookContent: Decodable, Hashable {
    case title(text: String)
    case title2(text: String)
    case title3(text: String)
    case body(text: String)
    case callout(text: String)
    case list(rows: [String])
    case vTable(contents: [TableContent])
    case hTable(contents: [TableContent])
    case image(url: String)
    case divider
    case spacer
    case contents(title: String, contents: [BookContent])
}
