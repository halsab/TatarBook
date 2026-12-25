//
//  BookModel.swift
//  TatarBook
//
//  Created by halsab on 26.05.2022.
//

import Foundation

struct BookModel: Serializable {
    let version: String
    let links: [CourseLink]
    let content: [ContentModel]
}

struct CourseLink: Serializable {
    enum Kind: String, Codable { case chapter, block, test, question, word }
    let from: String
    let to: String
    let kind: Kind
    let surface: String?
}
