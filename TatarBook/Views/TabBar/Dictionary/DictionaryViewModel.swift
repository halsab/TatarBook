//
//  DictionaryViewModel.swift
//  TatarBook
//
//  Created by Ha Sab on 25.03.2022.
//

import SwiftUI
import Combine
import Foundation

class DictionaryViewModel: ObservableObject {
    
    @Published var filteredWords: [Word] = []
    @Published var searchQuery = "" {
        didSet { filter(searchQuery) }
    }

    private var words: [IndexedWord] = []

    private struct IndexedWord {
        let word: Word
        let forms: [String]

        init(_ word: Word) {
            self.word = word
            forms = word.indexedSearchForms
        }
    }

    private func filter(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            filteredWords = words.map(\.word)
            return
        }

        let form = Word.searchForm(trimmed)
        filteredWords = form.isEmpty ? [] : words.compactMap { entry in
            entry.forms.contains(where: { $0.contains(form) }) ? entry.word : nil
        }
    }

    func setWords(_ content: [Word]) {
        words = content.sorted { $0.tatar.lowercased() < $1.tatar.lowercased() }.map(IndexedWord.init)
        filter(searchQuery)
    }
}
