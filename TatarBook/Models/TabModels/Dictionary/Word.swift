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
        ru = try? values.decodeIfPresent([String].self, forKey: .ru)
        explanationTt = try? values.decodeIfPresent(String.self, forKey: .explanationTt)
        readingTt = try? values.decodeIfPresent(String.self, forKey: .readingTt)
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
        var values = [tatar, oldTatar] + (ru ?? [])
        if let explanation = explanationTt { values.append(explanation) }
        if let reading = readingTt { values.append(reading) }
        if let reading = visibleReadingTt { values.append("[" + reading + "]") }
        return values.map(Self.searchForm).filter { !$0.isEmpty }
    }

    static func searchForm(_ value: String) -> String {
        let canonical = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
            .lowercased()
        // Ignore optional vowel marks and formatting, but keep letters and hamza.
        let unmarked = String(String.UnicodeScalarView(canonical.unicodeScalars.filter {
            !(0x064B...0x0652).contains($0.value) && $0.value != 0x0670 &&
                $0.value != 0x0640 && $0.value != 0x200C && $0.value != 0x200D
        }))
        return unmarked.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

// Immutable index: prepare normalized keys once per dictionary revision.
struct DictionarySearchIndex: Sendable {
    private static let alphabet = Array("аәбвгдеёжҗзийклмнңоөпрстуүфхһцчшщъыьэюя".unicodeScalars)
    private static let ranks = Dictionary(uniqueKeysWithValues:
        alphabet.enumerated().map { ($0.element, UInt32($0.offset)) }
    )

    private struct Entry: Sendable {
        let word: Word
        let forms: [String]
        let sortKey: [UInt32]

        init(_ word: Word) {
            self.word = word
            forms = word.indexedSearchForms
            sortKey = Word.searchForm(word.tatar).unicodeScalars.map {
                DictionarySearchIndex.ranks[$0] ?? (100 + $0.value)
            }
        }
    }

    private let entries: [Entry]
    let words: [Word]

    init(_ content: [Word]) {
        entries = content.map(Entry.init).sorted { lhs, rhs in
            if lhs.sortKey != rhs.sortKey {
                return lhs.sortKey.lexicographicallyPrecedes(rhs.sortKey)
            }
            return lhs.word.id < rhs.word.id
        }
        words = entries.map(\.word)
    }

    func matches(_ query: String, isCancelled: () -> Bool = { false }) -> [Word]? {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return words
        }
        let form = Word.searchForm(query)
        guard !form.isEmpty else { return [] }
        var result: [Word] = []
        for entry in entries {
            if isCancelled() { return nil }
            if entry.forms.contains(where: { $0.contains(form) }) {
                result.append(entry.word)
            }
        }
        return result
    }
}
