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
        return fields.headwords + fields.translations + fields.explanations
    }

    fileprivate var searchFields: (headwords: [String], translations: [String], explanations: [String]) {
        var headwords = [tatar, oldTatar]
        if let reading = readingTt { headwords.append(reading) }
        if let reading = visibleReadingTt { headwords.append("[" + reading + "]") }
        return (
            headwords.map(Self.searchForm).filter { !$0.isEmpty },
            (ru ?? []).map(Self.searchForm).filter { !$0.isEmpty },
            [explanationTt].compactMap { $0 }.map(Self.searchForm).filter { !$0.isEmpty }
        )
    }

    static func searchForm(_ value: String) -> String {
        SearchNormalization.key(value)
    }
}

// Empty input browses the dictionary; formatting-only input must not do so.
enum DictionarySearchQuery: Equatable, Sendable {
    case all
    case text(String)

    init(_ raw: String) {
        self = raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? .all : .text(Word.searchForm(raw))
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
        let translations: [String]
        let explanations: [String]

        init(_ word: Word) {
            self.word = word
            let fields = word.searchFields
            headwords = fields.headwords
            translations = fields.translations
            explanations = fields.explanations
        }

        func relevance(_ query: String) -> Int? {
            if headwords.contains(query) { return 0 }
            if translations.contains(query) { return 1 }
            if headwords.contains(where: { $0.hasPrefix(query) }) { return 2 }
            if translations.contains(where: { Self.containsWholeTerm(query, in: $0) }) { return 3 }
            if headwords.contains(where: { $0.contains(query) }) { return 4 }
            if translations.contains(where: { $0.contains(query) }) { return 5 }
            if explanations.contains(where: { $0.contains(query) }) { return 6 }
            return nil
        }

        // Match a whole Russian word or phrase even inside a longer gloss.
        // Punctuation is a boundary; letters and numbers on either side are not.
        private static func containsWholeTerm(_ query: String, in gloss: String) -> Bool {
            var start = gloss.startIndex
            while start < gloss.endIndex,
                  let match = gloss.range(of: query, range: start..<gloss.endIndex) {
                let left = match.lowerBound == gloss.startIndex ||
                    !Self.isWordCharacter(gloss[gloss.index(before: match.lowerBound)])
                let right = match.upperBound == gloss.endIndex ||
                    !Self.isWordCharacter(gloss[match.upperBound])
                if left && right { return true }
                // A failed boundary isn't proof that a later occurrence is partial.
                start = gloss.index(after: match.lowerBound)
            }
            return false
        }

        private static func isWordCharacter(_ character: Character) -> Bool {
            character.isLetter || character.isNumber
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
        matches(query: DictionarySearchQuery(query), isCancelled: isCancelled)
    }

    func matches(query: DictionarySearchQuery, isCancelled: () -> Bool = { false }) -> [Word]? {
        guard !isCancelled() else { return nil }
        guard case let .text(form) = query else { return words }
        guard !form.isEmpty else { return [] }
        var groups = [[Word]](repeating: [], count: 7)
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
