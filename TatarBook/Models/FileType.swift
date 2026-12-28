enum FileType: String, CaseIterable, Codable {
    case book, test, dictionary, library

    static let required: Set<Self> = [.book, .test, .dictionary]
}
