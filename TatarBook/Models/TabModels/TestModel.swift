//
//  TestModel.swift
//  TatarBook
//
//  Created by halsab on 26.05.2022.
//

import Foundation

struct TestModel: Serializable {
    let version: String
    let content: [Test]
}

/// A single grouping definition shared by direct launch and in-category selection.
/// Topic/level order is intentional; the authored test order stays intact.
struct TestCatalogGroup: Identifiable {
    let id: String
    let title: String
    let tests: [Test]

    static func groups(_ values: [Test], category: Test.Category) -> [Self] {
        switch category {
        case .rules:
            Test.Topic.allCases.filter { $0.category == .rules }.compactMap { topic in
                let tests = values.filter { $0.category == category && $0.topic == topic }
                return tests.isEmpty ? nil : Self(id: topic.rawValue, title: topic.title, tests: tests)
            }
        case .reading:
            Test.Level.allCases.compactMap { level in
                let tests = values.filter { $0.category == category && $0.level == level }
                return tests.isEmpty ? nil : Self(id: "level-\(level.rawValue)", title: level.title, tests: tests)
            }
        }
    }
}
