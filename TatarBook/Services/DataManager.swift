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

    private static func displayKey(_ value: String) -> String {
        let visible = String(String.UnicodeScalarView(value.precomposedStringWithCanonicalMapping.unicodeScalars.filter {
            !$0.properties.isDefaultIgnorableCodePoint &&
                ($0.properties.generalCategory != .control || $0.properties.isWhitespace)
        }))
        return visible.precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func visible(_ value: String) -> Bool { !displayKey(value).isEmpty }

    private static func validID(_ value: String) -> Bool {
        let bytes = value.utf8
        func alphanumeric(_ byte: UInt8) -> Bool {
            (97...122).contains(byte) || (48...57).contains(byte)
        }
        guard let first = bytes.first, alphanumeric(first) else { return false }
        return bytes.allSatisfy { alphanumeric($0) || $0 == 45 }
    }

    private static func validStrings(_ values: [String]) -> Bool {
        !values.isEmpty && values.allSatisfy(visible)
    }

    private static func validText(_ text: TextContent) -> Bool {
        guard text.style == nil || text.style == "arabic",
              text.title != nil || text.texts != nil || text.footer != nil else { return false }
        return text.title.map(visible) != false && text.footer.map(visible) != false &&
            text.texts.map(validStrings) != false
    }

    private static func validTable(_ cells: [TableSimpleCellContent]) -> Bool {
        !cells.isEmpty && cells.allSatisfy { visible($0.head) && $0.rows.map(validStrings) != false }
    }

    func validate() throws {
        guard book.version == manifest.file(.book)?.version,
              tests.version == manifest.file(.test)?.version,
              dictionary.version == manifest.file(.dictionary)?.version,
              !tests.content.isEmpty, !dictionary.content.isEmpty else { throw CourseError.invalidContent }

        var ids: [String: CourseLink.Kind] = [:]
        var paragraphs: [String: [String]] = [:]
        var revealOwners = Set<String>()
        func register(_ id: String, _ kind: CourseLink.Kind) throws {
            guard Self.validID(id), ids[id] == nil else { throw CourseError.invalidContent }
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
                    guard !insideReveal, !hasBody, node.reveal == nil, node.title.map(Self.visible) == true, let children = node.contents
                    else { throw CourseError.invalidContent }
                    try register(node.id, .chapter)
                    try visit(children, insideReveal: insideReveal || isReveal)
                case .block:
                    guard hasBody, node.title == nil, node.contents == nil, node.role == nil,
                          node.text.map(Self.validText) != false, node.list.map(Self.validText) != false,
                          node.rule.map(Self.validStrings) != false,
                          node.hTable.map(Self.validTable) != false, node.vTable.map(Self.validTable) != false else { throw CourseError.invalidContent }
                    try register(node.id, .block)
                    paragraphs[node.id] = node.text?.texts
                }
            }
        }
        try visit(book.content)
        for word in dictionary.content {
            guard Self.visible(word.tatar), Self.visible(word.oldTatar),
                  word.ru.map(Self.validStrings) != false,
                  word.readingTt.map(Self.visible) != false,
                  word.explanationTt.map(Self.visible) != false else { throw CourseError.invalidContent }
            try register(word.id, .word)
        }
        for test in tests.content {
            try register(test.id, .test)
            guard Self.visible(test.name), !test.questions.isEmpty else { throw CourseError.invalidContent }
            for question in test.questions {
                try register(question.id, .question)
                let options = question.options
                guard Self.visible(question.text), options.count >= 2,
                      options.allSatisfy({ Self.validID($0.id) && Self.visible($0.text) }),
                      Set(options.map { Self.displayKey($0.text) }).count == options.count,
                      Set(options.map(\.id)).count == options.count,
                      options.filter(\.isCorrect).count == 1 else { throw CourseError.invalidContent }
            }
        }
        var seen = Set<CourseLink>()
        for link in book.links {
            guard ids[link.from] != nil, link.from != link.to, ids[link.to] == link.kind,
                  seen.insert(link).inserted else { throw CourseError.invalidContent }
            if let surface = link.surface {
                guard link.kind == .word, Self.visible(surface),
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
        let archive = try PropertyListDecoder().decode(CourseArchive.self, from: Data(contentsOf: file))
        excludeFromBackup()
        return archive
    }

    func install(_ archive: CourseArchive) throws -> Course {
        let course = try archive.validated()
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(archive).write(to: file, options: .atomic)
        } catch {
            throw CourseError.storage
        }
        excludeFromBackup()
        return course
    }

    // Downloaded course bytes can be recovered from their publication source.
    // Keep them available offline, outside purgable Caches, without backing
    // them up alongside user-created reading positions and bookmarks.
    private func excludeFromBackup() {
        var url = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}
