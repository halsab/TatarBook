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
                  ($0.path == $0.name.rawValue + ".json" ||
                   $0.path == "content/\($0.name.rawValue)/\($0.sha256).json") &&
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

/// Immutable, validated components retain their derived indexes until the exact
/// component bytes change. A new catalogue alone cannot rewalk the textbook,
/// dictionary or quiz, and an unvalidated fixture cannot authorize reuse.
struct Course: Sendable {
    let manifest: Manifest
    let book: BookModel
    let tests: TestModel
    let dictionary: DictionaryModel
    let library: LibraryModel?
    let wordsByID: [String: Word]
    private let libraryDescriptors: [String: LibraryWorkDescriptor]
    private let reservedIDs: Set<String> // core only: catalogue IDs are checked separately
    private let libraryReservedIDs: Set<String>
    private let coreFacts: CoreFacts?

    var inlineWords: InlineWordIndex { coreFacts?.inlineWords ?? InlineWordIndex(book.links) }

    // In-memory authoring/contract fixtures may construct invalid values. Keep
    // this initializer total; only the checked factory can admit a reuse proof.
    init(manifest: Manifest, book: BookModel, tests: TestModel, dictionary: DictionaryModel, library: LibraryModel? = nil) {
        let words = Dictionary(dictionary.content.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let descriptors = Dictionary((library?.works ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var ids = Set(words.keys)
        func addNodes(_ nodes: [ContentModel]) {
            for node in nodes { ids.insert(node.id); addNodes(node.contents ?? []) }
        }
        addNodes(book.content)
        for test in tests.content {
            ids.insert(test.id)
            for question in test.questions {
                ids.insert(question.id)
                addNodes(question.context ?? [])
                addNodes(question.prompt)
                addNodes(question.explanation ?? [])
            }
        }
        self.init(manifest: manifest, book: book, tests: tests, dictionary: dictionary, library: library,
                  words: words, descriptors: descriptors, reservedIDs: ids, coreFacts: nil)
    }

    private init(manifest: Manifest, book: BookModel, tests: TestModel, dictionary: DictionaryModel,
                 library: LibraryModel?, words: [String: Word], descriptors: [String: LibraryWorkDescriptor],
                 reservedIDs: Set<String>, coreFacts: CoreFacts?) {
        self.manifest = manifest
        self.book = book
        self.tests = tests
        self.dictionary = dictionary
        self.library = library
        wordsByID = words
        libraryDescriptors = descriptors
        libraryReservedIDs = library?.reservedIDs ?? []
        self.reservedIDs = reservedIDs
        self.coreFacts = coreFacts
    }

    /// Equality by exact component identity, not the package version or wire
    /// path. The path can migrate from the former fixed name to an immutable URL.
    static func sameComponent(_ lhs: Manifest.File?, _ rhs: Manifest.File?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case let (a?, b?): return a.name == b.name && a.version == b.version && a.sha256 == b.sha256
        default: return false
        }
    }

    /// Called only from the verified archive. Decode closures are not invoked
    /// for unchanged components of a previously checked immutable snapshot.
    static func checked(manifest: Manifest, reusing previous: Course?,
                        decodeBook: () throws -> BookModel, decodeTests: () throws -> TestModel,
                        decodeDictionary: () throws -> DictionaryModel,
                        decodeLibrary: () throws -> LibraryModel?) throws -> Course {
        let old = previous.flatMap { $0.coreFacts == nil ? nil : $0 }
        func reuse(_ type: FileType) -> Bool {
            guard let old else { return false }
            return sameComponent(old.manifest.file(type), manifest.file(type))
        }
        let reuseBook = reuse(.book), reuseTests = reuse(.test), reuseDictionary = reuse(.dictionary)
        let reuseLibrary = reuse(.library)
        let book = try (reuseBook ? old?.book : nil) ?? decodeBook()
        let tests = try (reuseTests ? old?.tests : nil) ?? decodeTests()
        let dictionary = try (reuseDictionary ? old?.dictionary : nil) ?? decodeDictionary()
        let library: LibraryModel?
        if reuseLibrary { library = old?.library } else { library = try decodeLibrary() }
        try validateVersions(manifest, book: book, tests: tests, dictionary: dictionary, library: library)

        let facts: CoreFacts
        if reuseBook && reuseTests && reuseDictionary, let prior = old?.coreFacts {
            facts = prior
        } else {
            let prior = old?.coreFacts
            facts = try prepareCore(book: book, tests: tests, dictionary: dictionary,
                                    bookFacts: reuseBook ? prior?.bookFacts : nil,
                                    testFacts: reuseTests ? prior?.testFacts : nil,
                                    words: reuseDictionary ? prior?.words : nil,
                                    inlineWords: reuseBook ? prior?.inlineWords : nil)
        }
        let descriptors = try (reuseLibrary ? old?.libraryDescriptors : nil) ?? prepareLibrary(library)
        try ensureDisjoint(library: library?.reservedIDs ?? [], core: facts.ids)
        return Course(manifest: manifest, book: book, tests: tests, dictionary: dictionary, library: library,
                      words: facts.words, descriptors: descriptors, reservedIDs: facts.ids, coreFacts: facts)
    }

    func words(for reference: InlineWordReference) -> [Word]? {
        let words = reference.wordIDs.compactMap { wordsByID[$0] }
        guard !words.isEmpty, words.count == reference.wordIDs.count else { return nil }
        return words
    }

    func containsLibraryDescriptor(_ descriptor: LibraryWorkDescriptor) -> Bool {
        libraryDescriptors[descriptor.id] == descriptor
    }

    func resolveLibraryWork(_ payload: LibraryWorkPayload, descriptor: LibraryWorkDescriptor) throws -> LibraryWork {
        guard containsLibraryDescriptor(descriptor) else { throw CourseError.invalidContent }
        return try payload.resolve(descriptor: descriptor,
                                   isReserved: { reservedIDs.contains($0) || libraryReservedIDs.contains($0) },
                                   words: wordsByID)
    }

    private static func displayKey(_ value: String) -> String {
        let visible = String(String.UnicodeScalarView(value.precomposedStringWithCanonicalMapping.unicodeScalars.filter {
            !$0.properties.isDefaultIgnorableCodePoint &&
                ($0.properties.generalCategory != .control || $0.properties.isWhitespace)
        }))
        return visible.precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func visible(_ value: String) -> Bool {
        // A visible letter or number is enough to prove the normalized value
        // nonempty. Use the exact historical normalization for unusual strings
        // (marks, punctuation, formatting-only values) and choice equality.
        if value.unicodeScalars.contains(where: { scalar in
            guard !scalar.properties.isDefaultIgnorableCodePoint else { return false }
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .decimalNumber, .letterNumber, .otherNumber: return true
            default: return false
            }
        }) { return true }
        return !displayKey(value).isEmpty
    }

    static func validID(_ value: String) -> Bool {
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

    private static let numberedPrefix = try? NSRegularExpression(pattern: #"^\s*[0-9]+\.\s"#)

    private static func validText(_ text: TextContent, isList: Bool = false) -> Bool {
        guard text.style == nil || text.style == (isList ? "ordered" : "arabic"),
              text.title != nil || text.texts != nil || text.footer != nil else { return false }
        if text.usesOrderedList {
            guard let items = text.texts, !items.isEmpty, let pattern = numberedPrefix,
                  items.allSatisfy({ pattern.firstMatch(in: $0, range: NSRange($0.startIndex..<$0.endIndex, in: $0)) == nil })
            else { return false }
        }
        return text.title.map(visible) != false && text.footer.map(visible) != false &&
            text.texts.map(validStrings) != false
    }

    private static func validTable(_ cells: [TableSimpleCellContent]) -> Bool {
        !cells.isEmpty && cells.allSatisfy { visible($0.head) && $0.rows.map(validStrings) != false }
    }

    private static func validateVersions(_ manifest: Manifest, book: BookModel, tests: TestModel,
                                         dictionary: DictionaryModel, library: LibraryModel?) throws {
        guard book.version == manifest.file(.book)?.version,
              tests.version == manifest.file(.test)?.version,
              dictionary.version == manifest.file(.dictionary)?.version,
              library?.version == manifest.file(.library)?.version,
              !tests.content.isEmpty, !dictionary.content.isEmpty else { throw CourseError.invalidContent }
    }

    private struct ContentFacts: Sendable {
        var ids: [String: CourseLink.Kind] = [:]
        var paragraphs: [String: [String]] = [:]
        var arabicTextBlocks: Set<String> = []
        var revealOwners: Set<String> = []

        mutating func register(_ id: String, _ kind: CourseLink.Kind) throws {
            guard Course.validID(id), ids.updateValue(kind, forKey: id) == nil else { throw CourseError.invalidContent }
        }

        mutating func visit(_ nodes: [ContentModel], insideReveal: Bool = false, allowWordAnchors: Bool = false) throws {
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
                    guard !insideReveal, !hasBody, node.reveal == nil, node.title.map(Course.visible) == true,
                          let children = node.contents else { throw CourseError.invalidContent }
                    try register(node.id, .chapter)
                    try visit(children, insideReveal: insideReveal || isReveal, allowWordAnchors: allowWordAnchors)
                case .block:
                    guard hasBody, node.title == nil, node.contents == nil, node.role == nil,
                          node.text.map({ Course.validText($0) }) != false,
                          node.list.map({ Course.validText($0, isList: true) }) != false,
                          node.rule.map(Course.validStrings) != false,
                          node.hTable.map(Course.validTable) != false, node.vTable.map(Course.validTable) != false
                    else { throw CourseError.invalidContent }
                    try register(node.id, .block)
                    paragraphs[node.id] = node.text?.texts
                    if allowWordAnchors, node.text?.usesArabicLayout == true, !insideReveal, !isReveal {
                        arabicTextBlocks.insert(node.id)
                    }
                }
            }
        }
    }

    private struct CoreFacts: Sendable {
        let bookFacts: ContentFacts
        let testFacts: ContentFacts
        let words: [String: Word]
        let ids: Set<String>
        let inlineWords: InlineWordIndex
        let testsBySource: [String: [Test]]
        let sourcesByTest: [String: Set<String>]
        let testByID: [String: Test]
    }

    private static func prepareBook(_ book: BookModel) throws -> ContentFacts {
        guard book.content.allSatisfy({ $0.kind == .chapter }) else { throw CourseError.invalidContent }
        var facts = ContentFacts()
        try facts.visit(book.content, allowWordAnchors: true)
        return facts
    }

    private static func prepareTests(_ tests: TestModel) throws -> ContentFacts {
        var facts = ContentFacts()
        for test in tests.content {
            try facts.register(test.id, .test)
            guard visible(test.name), test.hasValidCatalog, !test.questions.isEmpty else { throw CourseError.invalidContent }
            for question in test.questions {
                try facts.register(question.id, .question)
                for (blocks, allowWordAnchors) in [(question.context, true), (Optional(question.prompt), false), (question.explanation, false)] {
                    guard let blocks else { continue }
                    guard !blocks.isEmpty, blocks.allSatisfy({ $0.kind == .block && $0.revealKind == nil && $0.revealFor == nil })
                    else { throw CourseError.invalidContent }
                    try facts.visit(blocks, allowWordAnchors: allowWordAnchors)
                }
                var optionIDs = Set<String>(), choices = Set<String>(), correct = 0
                guard question.options.count >= 2 else { throw CourseError.invalidContent }
                for option in question.options {
                    let choice = displayKey(option.text)
                    guard validID(option.id), !choice.isEmpty,
                          optionIDs.insert(option.id).inserted, choices.insert(choice).inserted
                    else { throw CourseError.invalidContent }
                    if option.isCorrect { correct += 1 }
                }
                guard correct == 1 else { throw CourseError.invalidContent }
            }
        }
        return facts
    }

    private static func prepareDictionary(_ dictionary: DictionaryModel) throws -> [String: Word] {
        var words = [String: Word](minimumCapacity: dictionary.content.count)
        for word in dictionary.content {
            guard visible(word.tatar), visible(word.oldTatar), word.ru.map(validStrings) != false,
                  word.readingTt.map(visible) != false, word.explanationTt.map(visible) != false,
                  validID(word.id), words.updateValue(word, forKey: word.id) == nil else { throw CourseError.invalidContent }
        }
        return words
    }

    private static func prepareLibrary(_ library: LibraryModel?) throws -> [String: LibraryWorkDescriptor] {
        guard let library else { return [:] }
        guard !library.works.isEmpty else { throw CourseError.invalidContent }
        var descriptors = [String: LibraryWorkDescriptor](minimumCapacity: library.works.count)
        for descriptor in library.works {
            try descriptor.validate()
            guard descriptors.updateValue(descriptor, forKey: descriptor.id) == nil else { throw CourseError.invalidContent }
        }
        try library.validateCollections(descriptors: descriptors)
        return descriptors
    }

    private static func ensureDisjoint(library: Set<String>, core: Set<String>) throws {
        guard library.isDisjoint(with: core) else { throw CourseError.invalidContent }
    }

    private struct AnchorKey: Hashable {
        let blockID: String
        let paragraph: Int
    }

    private static func prepareCore(book: BookModel, tests: TestModel, dictionary: DictionaryModel,
                                    bookFacts priorBook: ContentFacts?, testFacts priorTests: ContentFacts?,
                                    words priorWords: [String: Word]?, inlineWords priorLinks: InlineWordIndex?) throws -> CoreFacts {
        let bookFacts = try priorBook ?? prepareBook(book)
        let testFacts = try priorTests ?? prepareTests(tests)
        let words = try priorWords ?? prepareDictionary(dictionary)
        var ids = Set(words.keys)
        for id in bookFacts.ids.keys { guard ids.insert(id).inserted else { throw CourseError.invalidContent } }
        for id in testFacts.ids.keys { guard ids.insert(id).inserted else { throw CourseError.invalidContent } }
        func kind(_ id: String) -> CourseLink.Kind? {
            bookFacts.ids[id] ?? testFacts.ids[id] ?? (words[id] == nil ? nil : .word)
        }
        func paragraphs(_ id: String) -> [String]? { bookFacts.paragraphs[id] ?? testFacts.paragraphs[id] }
        var seen = Set<CourseLink>()
        var rangesByParagraph: [AnchorKey: [Range<String.Index>]] = [:]
        for link in book.links {
            guard kind(link.from) != nil, link.from != link.to, kind(link.to) == link.kind,
                  seen.insert(link).inserted else { throw CourseError.invalidContent }
            if let anchor = link.anchor {
                guard link.kind == .word, let surface = link.surface,
                      bookFacts.arabicTextBlocks.contains(link.from) || testFacts.arabicTextBlocks.contains(link.from),
                      let texts = paragraphs(link.from), texts.indices.contains(anchor.paragraph)
                else { throw CourseError.invalidContent }
                let paragraph = texts[anchor.paragraph]
                let key = AnchorKey(blockID: link.from, paragraph: anchor.paragraph)
                let ranges: [Range<String.Index>]
                if let cached = rangesByParagraph[key] { ranges = cached }
                else { ranges = InlineWordTokens.ranges(in: paragraph); rangesByParagraph[key] = ranges }
                guard InlineWordTokens.exactRange(surface: surface, token: anchor.token,
                                                 in: paragraph, ranges: ranges) != nil else { throw CourseError.invalidContent }
            } else if let surface = link.surface {
                guard link.kind == .word, visible(surface),
                      paragraphs(link.from)?.contains(where: { $0.contains(surface) }) == true
                else { throw CourseError.invalidContent }
            }
        }

        // Build stable relationships once; preserve tests' authored order.
        var questionTest: [String: String] = [:]
        var testByID: [String: Test] = [:]
        for test in tests.content {
            testByID[test.id] = test
            for question in test.questions { questionTest[question.id] = test.id }
        }
        var sourcesByTest: [String: Set<String>] = [:]
        for link in book.links {
            if let id = link.kind == .test ? link.to : (link.kind == .question ? questionTest[link.to] : nil) {
                sourcesByTest[id, default: []].insert(link.from)
            }
        }
        var testsBySource: [String: [Test]] = [:]
        for test in tests.content {
            for source in sourcesByTest[test.id] ?? [] { testsBySource[source, default: []].append(test) }
        }
        return CoreFacts(bookFacts: bookFacts, testFacts: testFacts, words: words, ids: ids,
                         inlineWords: priorLinks ?? InlineWordIndex(book.links), testsBySource: testsBySource,
                         sourcesByTest: sourcesByTest, testByID: testByID)
    }

    func validate() throws {
        // Checked snapshots are immutable. Raw fixture models are always fully
        // validated, so external callers cannot fabricate a cached proof.
        if coreFacts != nil { return }
        try Self.validateVersions(manifest, book: book, tests: tests, dictionary: dictionary, library: library)
        let facts = try Self.prepareCore(book: book, tests: tests, dictionary: dictionary,
                                         bookFacts: nil, testFacts: nil, words: nil, inlineWords: nil)
        _ = try Self.prepareLibrary(library)
        try Self.ensureDisjoint(library: library?.reservedIDs ?? [], core: facts.ids)
    }

    /// Stable optional relationships, independent of the order or title of a chapter.
    func tests(linkedTo sourceID: String) -> [Test] {
        if let coreFacts { return coreFacts.testsBySource[sourceID] ?? [] }
        let links = book.links.filter { $0.from == sourceID }
        let testIDs = Set(links.filter { $0.kind == .test }.map(\.to))
        let questionIDs = Set(links.filter { $0.kind == .question }.map(\.to))
        return tests.content.filter { testIDs.contains($0.id) || $0.questions.contains { questionIDs.contains($0.id) } }
    }

    func relatedSourceIDs(for test: Test) -> Set<String> {
        if let coreFacts, coreFacts.testByID[test.id] == test { return coreFacts.sourcesByTest[test.id] ?? [] }
        let questionIDs = Set(test.questions.map(\.id))
        return Set(book.links.compactMap { link in
            if (link.kind == .test && link.to == test.id) ||
                (link.kind == .question && questionIDs.contains(link.to)) { return link.from }
            return nil
        })
    }
}
