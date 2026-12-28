import Foundation

/// The independently versioned library belongs to the same validated course
/// snapshot. Its graph is scoped to library passages, not lesson or quiz IDs.
struct LibraryModel: Serializable {
    let version: String
    let works: [LibraryWork]
    let links: [CourseLink]
}

struct LibraryWork: Serializable, Identifiable {
    enum Kind: String, Codable, Hashable, CaseIterable { case poem, prose }
    enum Level: Int, Codable, Hashable, CaseIterable { case beginner = 1, intermediate, advanced }

    let id: String
    let title: String
    let author: String
    let kind: Kind
    let level: Level
    let sections: [LibrarySection]
}

struct LibrarySection: Serializable, Identifiable {
    let id: String
    let title: String?
    let paragraphs: [LibraryParagraph]
    /// Genuine nested source sections only. Local paragraphs precede children.
    let sections: [LibrarySection]?
}

struct LibraryParagraph: Serializable, Identifiable {
    let original: ContentModel
    let readingTt: String

    var id: String { original.id }
    var arabic: String { original.text?.texts?.first ?? "" }
}

extension LibrarySection {
    private enum CodingKeys: String, CodingKey { case id, title, paragraphs, sections }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(String.self, forKey: .id),
                  title: try values.decodePresent(String.self, forKey: .title),
                  paragraphs: try values.decode([LibraryParagraph].self, forKey: .paragraphs),
                  sections: try values.decodePresent([LibrarySection].self, forKey: .sections))
    }
}
