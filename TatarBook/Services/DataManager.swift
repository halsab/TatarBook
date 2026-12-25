import Foundation
import CryptoKit

// One atomic file per source. Keep exact downloaded bytes for validation and reuse.
struct CourseArchive: Codable {
    let manifest: Manifest
    let files: [String: Data]

    static func checksum(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func decode<T: Decodable>(_ type: FileType) throws -> T {
        guard let entry = manifest.file(type), let data = files[entry.path],
              Self.checksum(data) == entry.sha256 else { throw CourseError.invalidDownload }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func validated() throws -> Course {
        try manifest.validate()
        let course = Course(manifest: manifest, book: try decode(.book),
                            tests: try decode(.test), dictionary: try decode(.dictionary))
        try course.validate()
        return course
    }
}

struct Course {
    let manifest: Manifest
    let book: BookModel
    let tests: TestModel
    let dictionary: DictionaryModel

    func validate() throws {
        guard book.version == manifest.file(.book)?.version,
              tests.version == manifest.file(.test)?.version,
              dictionary.version == manifest.file(.dictionary)?.version,
              !tests.content.isEmpty, !dictionary.content.isEmpty else { throw CourseError.invalidContent }

        var ids: [String: CourseLink.Kind] = [:]
        var paragraphs: [String: [String]] = [:]
        var revealOwners = Set<String>()
        func register(_ id: String, _ kind: CourseLink.Kind) throws {
            guard !id.isEmpty, ids[id] == nil else { throw CourseError.invalidContent }
            ids[id] = kind
        }
        func visit(_ nodes: [ContentModel], insideReveal: Bool = false) throws {
            guard !nodes.isEmpty else { throw CourseError.invalidContent }
            let ordinary = nodes.filter { $0.revealKind == nil }
            let ordinaryIDs = Set(ordinary.map(\.id))
            let blockIDs = Set(ordinary.filter { $0.kind == .block }.map(\.id))
            for node in nodes {
                let isReveal = node.revealKind != nil
                if isReveal {
                    guard !insideReveal, let owner = node.revealFor,
                          ordinaryIDs.contains(owner), node.id != owner,
                          node.kind == .chapter || blockIDs.contains(owner),
                          revealOwners.insert(owner).inserted else { throw CourseError.invalidContent }
                } else {
                    guard node.revealFor == nil, node.reveal == nil else { throw CourseError.invalidContent }
                }
                let hasBody = node.text != nil || node.list != nil || node.rule != nil ||
                    node.vTable != nil || node.hTable != nil
                switch node.kind {
                case .chapter:
                    guard !hasBody, node.title?.isEmpty == false, let children = node.contents
                    else { throw CourseError.invalidContent }
                    try register(node.id, .chapter)
                    try visit(children, insideReveal: insideReveal || isReveal)
                case .block:
                    guard hasBody, node.title == nil, node.contents == nil else { throw CourseError.invalidContent }
                    try register(node.id, .block)
                    paragraphs[node.id] = node.text?.texts
                }
            }
        }
        try visit(book.content)
        for word in dictionary.content {
            guard !word.tatar.isEmpty, !word.oldTatar.isEmpty else { throw CourseError.invalidContent }
            try register(word.id, .word)
        }
        for test in tests.content {
            try register(test.id, .test)
            guard !test.name.isEmpty, !test.questions.isEmpty else { throw CourseError.invalidContent }
            for question in test.questions {
                try register(question.id, .question)
                let options = question.options
                guard !question.text.isEmpty, options.count >= 2,
                      options.allSatisfy({ !$0.id.isEmpty && !$0.text.isEmpty }),
                      Set(options.map(\.id)).count == options.count,
                      options.filter(\.isCorrect).count == 1 else { throw CourseError.invalidContent }
            }
        }
        var seen = Set<CourseLink>()
        for link in book.links {
            guard ids[link.from] != nil, link.from != link.to, ids[link.to] == link.kind,
                  seen.insert(link).inserted else { throw CourseError.invalidContent }
            if let surface = link.surface {
                guard link.kind == .word, !surface.isEmpty,
                      paragraphs[link.from]?.contains(where: { $0.contains(surface) }) == true
                else { throw CourseError.invalidContent }
            }
        }
    }
}

struct CourseStore {
    let file: URL

    init(source: ReadingDataSource, directory: URL = .applicationSupportDirectory) {
        file = directory.appendingPathComponent("course-" + source.rawValue + ".plist")
    }

    func read() throws -> CourseArchive {
        try PropertyListDecoder().decode(CourseArchive.self, from: Data(contentsOf: file))
    }

    func install(_ archive: CourseArchive) throws -> Course {
        let course = try archive.validated()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(archive).write(to: file, options: .atomic)
        return course
    }
}
