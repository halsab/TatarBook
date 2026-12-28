enum FileType: String, CaseIterable, Codable, Sendable {
    case book, test, dictionary, library

    static let required: Set<Self> = [.book, .test, .dictionary]
}
