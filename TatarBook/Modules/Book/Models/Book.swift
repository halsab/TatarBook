//
//  Book.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import Foundation

struct Book: Decodable {
    let version: String
    let conents: [BookContent]
}
