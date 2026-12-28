import Foundation

struct Test: Serializable, Identifiable {
    enum Category: String, Codable, Hashable, CaseIterable {
        case rules, reading

        var title: String {
            switch self {
            case .rules: "Кагыйдәләр"
            case .reading: "Уку"
            }
        }
        var symbol: String {
            switch self {
            case .rules: "textformat"
            case .reading: "book"
            }
        }
    }

    enum Topic: String, Codable, Hashable, CaseIterable {
        case alphabet, vowels, consonants, orthography, affixes, loanwords
        case decoding, comprehension, historical

        var category: Category {
            switch self {
            case .alphabet, .vowels, .consonants, .orthography, .affixes, .loanwords: .rules
            case .decoding, .comprehension, .historical: .reading
            }
        }

        var title: String {
            switch self {
            case .alphabet: "Әлифба һәм хәрефләр"
            case .vowels: "Сузыклар"
            case .consonants: "Тартыклар"
            case .orthography: "Язылыш кагыйдәләре"
            case .affixes: "Кушымчалар"
            case .loanwords: "Алынма сүзләр"
            case .decoding: "Сүзләр һәм сүзтезмәләр"
            case .comprehension: "Текстны аңлау"
            case .historical: "Тарихи басманы уку"
            }
        }
    }

    enum Level: Int, Codable, Hashable, CaseIterable {
        case first = 1, second, third

        var title: String {
            switch self {
            case .first: "I · Башлангыч"
            case .second: "II · Урта"
            case .third: "III · Катлаулы"
            }
        }
    }

    let id: String
    let name: String
    let category: Category
    let topic: Topic
    let level: Level?
    let questions: [Question]

    var hasValidCatalog: Bool {
        topic.category == category && (category == .reading) == (level != nil)
    }

    private enum CodingKeys: String, CodingKey { case id, name, category, topic, level, questions }
}

extension Test {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id),
                  name: try c.decode(String.self, forKey: .name),
                  category: try c.decode(Category.self, forKey: .category),
                  topic: try c.decode(Topic.self, forKey: .topic),
                  level: try c.decodePresent(Level.self, forKey: .level),
                  questions: try c.decode([Question].self, forKey: .questions))
    }
}
