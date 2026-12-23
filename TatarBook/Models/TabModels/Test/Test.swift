//
//  Test.swift
//  TatarBook
//
//  Created by halsab on 28.03.2022.
//

import Foundation

struct Test: Serializable, Identifiable {
    let id: String
    let name: String
    let questions: [Question]
}
