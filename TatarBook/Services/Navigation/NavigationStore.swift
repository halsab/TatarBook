//
//  NavigationStore.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 26.02.2024.
//

import SwiftUI

@MainActor final class NavigationStore<Route: Hashable>: ObservableObject {
    @Published var path: [Route] = []
    @Published var showTableOfContents = false

    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    func popToRoot() {
        path.removeAll()
    }
}

extension NavigationStore where Route: Codable {
    func encoded() -> Data? {
        try? encoder.encode(path)
    }

    func restore(from data: Data) {
        do {
            path = try decoder.decode([Route].self, from: data)
        } catch {
            path = []
        }
    }
}
