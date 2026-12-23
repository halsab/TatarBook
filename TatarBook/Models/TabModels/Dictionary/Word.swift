//
//  Word.swift
//  TatarBook
//
//  Created by halsab on 01.06.2022.
//

import Foundation

struct Word: Serializable, Identifiable {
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
        // Ignore Arabic vowel, shadda and sukun marks, not letters or hamza.
        return String(String.UnicodeScalarView(canonical.unicodeScalars.filter {
            !(0x064B...0x0652).contains($0.value) && $0.value != 0x0670
        }))
    }

    var searchString: String {
        (tatar + oldTatar).lowercased()
    }
}
