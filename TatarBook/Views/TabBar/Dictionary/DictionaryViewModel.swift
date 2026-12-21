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
    
    @Published var model: DictionaryModel = DictionaryModel(version: "", content: [])
    @Published var currentVersion: String = ""
    @Published var filteredWords: [Word] = []
    @Published var searchQuery = ""
    @Published var isLoading = false
    @Published var needData = false
    
    private var words: [IndexedWord] = []

    private struct IndexedWord {
        let word: Word
        let forms: [String]

        init(_ word: Word) {
            self.word = word
            var values = [word.tatar, word.oldTatar] + (word.ru ?? [])
            if let explanation = word.explanationTt {
                values.append(explanation)
            }
            forms = values.map(DictionaryViewModel.searchForm).filter { !$0.isEmpty }
        }
    }

    private static func searchForm(_ value: String) -> String {
        let canonical = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
            .lowercased()
        // Ignore Arabic vowel, shadda and sukun marks, not letters or hamza.
        return String(String.UnicodeScalarView(canonical.unicodeScalars.filter {
            !(0x064B...0x0652).contains($0.value) && $0.value != 0x0670
        }))
    }

    private func filter(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            filteredWords = words.map(\.word)
            return
        }

        let form = Self.searchForm(trimmed)
        filteredWords = form.isEmpty ? [] : words.compactMap { entry in
            entry.forms.contains(where: { $0.contains(form) }) ? entry.word : nil
        }
    }
    private var cancellabels: Set<AnyCancellable> = []
    
    init() {
        model = DataManager.shared.getLocalFile(type: .dictionary) ?? DictionaryModel(version: "", content: [])
        $model
            .sink { [unowned self] sinkModel in
                words = sinkModel.content
                    .sorted { $0.tatar.lowercased() < $1.tatar.lowercased() }
                    .map(IndexedWord.init)
                needData = words.isEmpty
                filter(searchQuery)
                currentVersion = sinkModel.version
            }
            .store(in: &cancellabels)
        $searchQuery
            .sink(receiveValue: { [unowned self] searchQueryValue in
                filter(searchQueryValue)
            })
            .store(in: &cancellabels)
    }
    
    func update() {
        isLoading = true
        NetworkManager.shared.getModel(of: .dictionary) { [weak self] (model: DictionaryModel?) in
            DispatchQueue.main.async {
                self?.isLoading = false
                if let model = model {
                    self?.model = model
                }
            }
        }
    }
}
