//
//  TableContent.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import Foundation

struct TableContent: Decodable, Hashable {
    let head: String?
    let rows: [String]
}
