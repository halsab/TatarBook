import Foundation

enum CourseError: Error {
    case invalidManifest, invalidContent, invalidDownload, staleVersion, storage
}

struct Manifest: Serializable {
    struct File: Serializable {
        let name: FileType
        let path: String
        let version: String
        let sha256: String
    }

    let schemaVersion: Int
    let version: String
    let files: [File]

    func validate() throws {
        guard schemaVersion == 1, CourseVersion(version) != nil,
              files.count == Set(files.map(\.name)).count,
              FileType.required.isSubset(of: Set(files.map(\.name))),
              files.allSatisfy({
                  $0.path == $0.name.rawValue + ".json" &&
                  CourseVersion($0.version) != nil &&
                  $0.sha256.utf8.count == 64 && $0.sha256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
              }) else { throw CourseError.invalidManifest }
    }

    func file(_ type: FileType) -> File? { files.first { $0.name == type } }
}

// Independent three-component versions for course releases and individual files.
// Limit each component to the exact integer range shared with the publisher.
struct CourseVersion: Comparable {
    private let parts: [UInt64]

    init?(_ value: String) {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3 else { return nil }
        var parsed: [UInt64] = []
        for field in fields {
            guard !field.isEmpty,
                  field.utf8.allSatisfy({ (48...57).contains($0) }),
                  field.count == 1 || field.first != "0",
                  let number = UInt64(field),
                  number <= 9_007_199_254_740_991 else { return nil }
            parsed.append(number)
        }
        parts = parsed
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.parts.lexicographicallyPrecedes(rhs.parts)
    }
}

struct Course {
    let manifest: Manifest
    let book: BookModel
    let tests: TestModel
    let dictionary: DictionaryModel
    let library: LibraryModel?
    let wordsByID: [String: Word]

    init(manifest: Manifest, book: BookModel, tests: TestModel, dictionary: DictionaryModel, library: LibraryModel? = nil) {
        self.manifest = manifest
        self.book = book
        self.tests = tests
        self.dictionary = dictionary
        self.library = library
        // Validation still rejects duplicate IDs, but never trap while
        // decoding an invalid package. The installed snapshot owns the index.
        wordsByID = Dictionary(dictionary.content.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func words(for reference: InlineWordReference) -> [Word]? {
        let words = reference.wordIDs.compactMap { wordsByID[$0] }
        guard !words.isEmpty, words.count == reference.wordIDs.count else { return nil }
        return words
    }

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

    private static func validText(_ text: TextContent, isList: Bool = false) -> Bool {
        guard text.style == nil || text.style == (isList ? "ordered" : "arabic"),
              text.title != nil || text.texts != nil || text.footer != nil else { return false }
        if text.usesOrderedList {
            guard let items = text.texts, !items.isEmpty,
                  items.allSatisfy({ $0.range(of: #"^\s*[0-9]+\.\s"#, options: .regularExpression) == nil })
            else { return false }
        }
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
              library?.version == manifest.file(.library)?.version,
              !tests.content.isEmpty, !dictionary.content.isEmpty else { throw CourseError.invalidContent }

        var ids: [String: CourseLink.Kind] = [:]
        var paragraphs: [String: [String]] = [:]
        var arabicTextBlocks = Set<String>()
        var revealOwners = Set<String>()
        var libraryIDs = Set<String>()
        var libraryParagraphIDs = Set<String>()
        func register(_ id: String, _ kind: CourseLink.Kind) throws {
            guard Self.validID(id), ids[id] == nil else { throw CourseError.invalidContent }
            ids[id] = kind
        }
        func visit(_ nodes: [ContentModel], insideReveal: Bool = false, allowWordAnchors: Bool = false) throws {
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
                    try visit(children, insideReveal: insideReveal || isReveal, allowWordAnchors: allowWordAnchors)
                case .block:
                    guard hasBody, node.title == nil, node.contents == nil, node.role == nil,
                          node.text.map({ Self.validText($0) }) != false,
                          node.list.map({ Self.validText($0, isList: true) }) != false,
                          node.rule.map(Self.validStrings) != false,
                          node.hTable.map(Self.validTable) != false, node.vTable.map(Self.validTable) != false else { throw CourseError.invalidContent }
                    try register(node.id, .block)
                    paragraphs[node.id] = node.text?.texts
                    if allowWordAnchors, node.text?.usesArabicLayout == true, !insideReveal, !isReveal {
                        arabicTextBlocks.insert(node.id)
                    }
                }
            }
        }
        guard book.content.allSatisfy({ $0.kind == .chapter }) else { throw CourseError.invalidContent }
        try visit(book.content, allowWordAnchors: true)
        for word in dictionary.content {
            guard Self.visible(word.tatar), Self.visible(word.oldTatar),
                  word.ru.map(Self.validStrings) != false,
                  word.readingTt.map(Self.visible) != false,
                  word.explanationTt.map(Self.visible) != false else { throw CourseError.invalidContent }
            try register(word.id, .word)
        }
        for test in tests.content {
            try register(test.id, .test)
            guard Self.visible(test.name), test.hasValidCatalog, !test.questions.isEmpty else { throw CourseError.invalidContent }
            for question in test.questions {
                try register(question.id, .question)
                // Quiz sections use exactly the same ordinary block model, validation
                // and global identity space as the textbook; never render reveals.
                for (blocks, allowWordAnchors) in [(question.context, true), (Optional(question.prompt), false), (question.explanation, false)] {
                    guard let blocks else { continue }
                    guard !blocks.isEmpty, blocks.allSatisfy({ $0.kind == .block && $0.revealKind == nil && $0.revealFor == nil })
                    else { throw CourseError.invalidContent }
                    try visit(blocks, allowWordAnchors: allowWordAnchors)
                }
                let options = question.options
                guard options.count >= 2,
                      options.allSatisfy({ Self.validID($0.id) && Self.visible($0.text) }),
                      Set(options.map { Self.displayKey($0.text) }).count == options.count,
                      Set(options.map(\.id)).count == options.count,
                      options.filter(\.isCorrect).count == 1 else { throw CourseError.invalidContent }
            }
        }
        if let library {
            func registerLibraryID(_ id: String, kind: CourseLink.Kind) throws {
                try register(id, kind)
                libraryIDs.insert(id)
            }
            func isScript(_ value: String, _ script: String) -> Bool {
                value.range(of: "(?=\\p{L})\\p{\(script)}", options: .regularExpression) != nil
            }
            func visitLibrary(_ sections: [LibrarySection], root: Bool) throws {
                guard !sections.isEmpty else { throw CourseError.invalidContent }
                for section in sections {
                    guard section.title.map(Self.visible) ?? (root && sections.count == 1),
                          !section.paragraphs.isEmpty || section.sections?.isEmpty == false else {
                        throw CourseError.invalidContent
                    }
                    try registerLibraryID(section.id, kind: .chapter)
                    for paragraph in section.paragraphs {
                        let block = paragraph.original
                        guard block.kind == .block, block.role == nil, block.title == nil,
                              block.contents == nil, block.reveal == nil, block.revealFor == nil,
                              block.list == nil, block.hTable == nil, block.vTable == nil, block.rule == nil,
                              let text = block.text, text.usesArabicLayout,
                              text.title == nil, text.footer == nil,
                              let texts = text.texts, texts.count == 1,
                              Self.visible(texts[0]), isScript(texts[0], "Arabic"),
                              !isScript(texts[0], "Cyrillic"),
                              Self.visible(paragraph.readingTt), isScript(paragraph.readingTt, "Cyrillic"),
                              !isScript(paragraph.readingTt, "Arabic") else { throw CourseError.invalidContent }
                        try registerLibraryID(block.id, kind: .block)
                        libraryParagraphIDs.insert(block.id)
                        paragraphs[block.id] = texts
                        arabicTextBlocks.insert(block.id)
                    }
                    if let children = section.sections { try visitLibrary(children, root: false) }
                }
            }
            guard !library.works.isEmpty else { throw CourseError.invalidContent }
            for work in library.works {
                guard Self.visible(work.title), Self.visible(work.author) else { throw CourseError.invalidContent }
                try registerLibraryID(work.id, kind: .chapter)
                try visitLibrary(work.sections, root: true)
            }
        }
        var seen = Set<CourseLink>()
        for (link, libraryLink) in book.links.map({ ($0, false) }) + (library?.links ?? []).map({ ($0, true) }) {
            guard (libraryLink ? libraryParagraphIDs.contains(link.from) && link.kind == .word && link.anchor != nil :
                   !libraryIDs.contains(link.from) && !libraryIDs.contains(link.to)),
                  ids[link.from] != nil, link.from != link.to, ids[link.to] == link.kind,
                  seen.insert(link).inserted else { throw CourseError.invalidContent }
            if let anchor = link.anchor {
                guard link.kind == .word, let surface = link.surface,
                      arabicTextBlocks.contains(link.from),
                      let texts = paragraphs[link.from], texts.indices.contains(anchor.paragraph)
                else { throw CourseError.invalidContent }
                let paragraph = texts[anchor.paragraph]
                guard InlineWordTokens.exactRange(surface: surface, token: anchor.token, in: paragraph,
                                                  ranges: InlineWordTokens.ranges(in: paragraph)) != nil
                else { throw CourseError.invalidContent }
            } else if let surface = link.surface {
                guard link.kind == .word, Self.visible(surface),
                      paragraphs[link.from]?.contains(where: { $0.contains(surface) }) == true
                else { throw CourseError.invalidContent }
            }
        }
    }
}

extension Course {
    /// Stable optional relationships, independent of the order or title of a chapter.
    func tests(linkedTo sourceID: String) -> [Test] {
        let links = book.links.filter { $0.from == sourceID }
        let testIDs = Set(links.filter { $0.kind == .test }.map(\.to))
        let questionIDs = Set(links.filter { $0.kind == .question }.map(\.to))
        return tests.content.filter { testIDs.contains($0.id) || $0.questions.contains { questionIDs.contains($0.id) } }
    }

    func relatedSourceIDs(for test: Test) -> Set<String> {
        let questionIDs = Set(test.questions.map(\.id))
        return Set(book.links.compactMap { link in
            if (link.kind == .test && link.to == test.id) ||
                (link.kind == .question && questionIDs.contains(link.to)) { return link.from }
            return nil
        })
    }
}
