//
//  Word.swift
//  TatarBook
//
//  Created by halsab on 01.06.2022.
//

import Foundation

struct Word: Serializable, Identifiable, Sendable {
    let id: String
    let tatar: String
    let oldTatar: String
    let ru: [String]?
    let explanationTt: String?
    let readingTt: String?

    init(id: String, tatar: String, oldTatar: String, ru: [String]? = nil, explanationTt: String? = nil, readingTt: String? = nil) {
        self.id = id
        self.tatar = tatar
        self.oldTatar = oldTatar
        self.ru = ru
        self.explanationTt = explanationTt
        self.readingTt = readingTt
    }

    private enum CodingKeys: String, CodingKey {
        case id, tatar, oldTatar, ru, explanationTt, readingTt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        tatar = try values.decode(String.self, forKey: .tatar)
        oldTatar = try values.decode(String.self, forKey: .oldTatar)
        ru = values.contains(.ru) ? try values.decode([String].self, forKey: .ru) : nil
        explanationTt = values.contains(.explanationTt) ? try values.decode(String.self, forKey: .explanationTt) : nil
        readingTt = values.contains(.readingTt) ? try values.decode(String.self, forKey: .readingTt) : nil
    }
    
    // The label may be omitted when the lemma already gives the same reading.
    var visibleReadingTt: String? {
        guard let reading = readingTt?.trimmingCharacters(in: .whitespacesAndNewlines),
              !reading.isEmpty, Self.comparableReading(reading) != Self.comparableReading(tatar) else {
            return nil
        }
        return reading
    }

    private static func comparableReading(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping.lowercased()
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    var indexedSearchForms: [String] {
        let fields = searchFields
        return fields.headwords + fields.descriptions
    }

    fileprivate var searchFields: (headwords: [String], descriptions: [String]) {
        var headwords = [tatar, oldTatar]
        if let reading = readingTt { headwords.append(reading) }
        if let reading = visibleReadingTt { headwords.append("[" + reading + "]") }
        var descriptions = ru ?? []
        if let explanation = explanationTt { descriptions.append(explanation) }
        return (
            headwords.map(Self.searchForm).filter { !$0.isEmpty },
            descriptions.map(Self.searchForm).filter { !$0.isEmpty }
        )
    }

    static func searchForm(_ value: String) -> String {
        SearchNormalization.key(value)
    }
}

// Immutable index: normalized fields are prepared once per dictionary revision.
// Temporary collation keys are released when the build completes.
struct DictionarySearchIndex: Sendable {
    private static let alphabet = Array("аәбвгдеёжҗзийклмнңоөпрстуүфхһцчшщъыьэюя".unicodeScalars)
    private static let ranks = Dictionary(uniqueKeysWithValues:
        alphabet.enumerated().map { ($0.element, UInt32($0.offset)) }
    )

    private struct Entry: Sendable {
        let word: Word
        let headwords: [String]
        let descriptions: [String]

        init(_ word: Word) {
            self.word = word
            let fields = word.searchFields
            headwords = fields.headwords
            descriptions = fields.descriptions
        }

        func relevance(_ query: String) -> Int? {
            if headwords.contains(query) { return 0 }
            if headwords.contains(where: { $0.hasPrefix(query) }) { return 1 }
            if headwords.contains(where: { $0.contains(query) }) { return 2 }
            if descriptions.contains(where: { $0.contains(query) }) { return 3 }
            return nil
        }

        var sortKey: [UInt32] {
            (headwords.first ?? "").unicodeScalars.map {
                DictionarySearchIndex.ranks[$0] ?? (100 + $0.value)
            }
        }
    }

    private let entries: [Entry]
    let words: [Word]

    private init(entries: [Entry]) {
        self.entries = entries
        words = entries.map(\.word)
    }

    static func prepare(_ content: [Word], isCancelled: () -> Bool = { false }) -> Self? {
        try? build(content, isCancelled: isCancelled)
    }

    private static func build(_ content: [Word], isCancelled: () -> Bool) throws -> Self {
        var keyed: [(entry: Entry, key: [UInt32])] = []
        keyed.reserveCapacity(content.count)
        for word in content {
            guard !isCancelled() else { throw CancellationError() }
            let entry = Entry(word)
            keyed.append((entry, entry.sortKey))
        }
        try keyed.sort { lhs, rhs in
            guard !isCancelled() else { throw CancellationError() }
            if lhs.key != rhs.key {
                return lhs.key.lexicographicallyPrecedes(rhs.key)
            }
            return lhs.entry.word.id < rhs.entry.word.id
        }
        guard !isCancelled() else { throw CancellationError() }
        return Self(entries: keyed.map(\.entry))
    }

    func matches(_ query: String, isCancelled: () -> Bool = { false }) -> [Word]? {
        guard !isCancelled() else { return nil }
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return words
        }
        let form = Word.searchForm(query)
        guard !form.isEmpty else { return [] }
        var groups = [[Word]](repeating: [], count: 4)
        for entry in entries {
            guard !isCancelled() else { return nil }
            if let rank = entry.relevance(form) {
                groups[rank].append(entry.word)
            }
        }
        guard !isCancelled() else { return nil }
        return groups.flatMap { $0 }
    }
}
