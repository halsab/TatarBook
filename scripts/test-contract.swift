import Foundation

// Exercise the exact Foundation-only app decoder and validator against the
// publisher's canonical fixture file. No UI, CryptoKit or Apple SDK is needed.
@main
struct CourseContractRegression {
    enum FixtureError: Error { case malformed, mismatch(String) }

    static func decode(manifest: Manifest, book: Data, tests: Data, dictionary: Data, library: Data? = nil) throws -> Course {
        let decoder = JSONDecoder()
        let course = Course(manifest: manifest,
            book: try decoder.decode(BookModel.self, from: book),
            tests: try decoder.decode(TestModel.self, from: tests),
            dictionary: try decoder.decode(DictionaryModel.self, from: dictionary),
            library: try library.map { try decoder.decode(LibraryModel.self, from: $0) })
        try course.validate()
        return course
    }

    static func verifyInlineWords(_ course: Course, fixture id: String) throws {
        if id == "inline-word-multi-and-repeat" {
            let index = InlineWordIndex(course.book.links)
            let refs = index.references(blockID: "b1", paragraph: 0)
            guard refs.map(\.anchor.token) == [0, 3, 4],
                  refs[0].wordIDs == ["w2", "w1"], refs[2].wordIDs == ["w1"],
                  course.words(for: refs[0])?.map(\.id) == ["w2", "w1"],
                  index.reference(for: refs[2].url)?.anchor.token == 4,
                  index.references(blockID: "b1", paragraph: 1).isEmpty,
                  index.reference(for: URL(string: "tatarbook-word://missing/0/0")!) == nil
            else { throw FixtureError.mismatch("Inline reference grouping/order/routing") }
            guard let raw = course.book.content.first?.contents?.first?.text?.texts?.first,
                  let attributed = index.attributedParagraph(raw, blockID: "b1", paragraph: 0),
                  String(attributed.characters).utf8.elementsEqual(raw.utf8)
            else { throw FixtureError.mismatch("Inline text is not byte-identical") }
            let runs = attributed.runs.compactMap { run -> (String, URL)? in
                guard let url = run.link else { return nil }
                return (String(attributed[run.range].characters), url)
            }
            guard runs.map({ $0.0 }) == ["نَوبتنده", "تكبرله‌نب", "نَوبتنده"],
                  runs.map({ $0.1 }) == refs.map(\.url),
                  index.attributedParagraph(raw, blockID: "unlinked", paragraph: 0) == nil
            else { throw FixtureError.mismatch("Inline link runs changed text or word identity") }
        }
        if id == "inline-word-quiz-context-valid" {
            let index = InlineWordIndex(course.book.links)
            guard let question = course.tests.content.first?.questions.first,
                  let context = question.context?.first,
                  let raw = context.text?.texts?.first else {
                throw FixtureError.mismatch("Missing quiz context fixture")
            }
            let refs = index.references(blockID: context.id, paragraph: 0)
            guard refs.map(\.anchor.token) == [0, 3, 4],
                  refs[0].wordIDs == ["w2", "w1"],
                  course.words(for: refs[0])?.map(\.id) == ["w2", "w1"],
                  let attributed = index.attributedParagraph(raw, blockID: context.id, paragraph: 0),
                  String(attributed.characters).utf8.elementsEqual(raw.utf8),
                  attributed.runs.compactMap({ $0.link }) == refs.map(\.url),
                  question.prompt.allSatisfy({ index.references(blockID: $0.id, paragraph: 0).isEmpty })
            else { throw FixtureError.mismatch("Quiz context native link-run or scope") }
        }
        if id == "inline-word-exact-graphemes" {
            guard let paragraph = course.book.content.first?.contents?.first?.text?.texts?[1]
            else { throw FixtureError.mismatch("Missing Unicode paragraph") }
            let tokens = InlineWordTokens.ranges(in: paragraph)
            guard let range = InlineWordTokens.exactRange(surface: "أثار", token: 0, in: paragraph, ranges: tokens),
                  paragraph[range].utf8.elementsEqual("أثار".utf8),
                  InlineWordTokens.exactRange(surface: "أثار", token: 0, in: paragraph, ranges: tokens) == nil,
                  InlineWordTokens.exactRange(surface: "آثـار", token: 2, in: paragraph, ranges: tokens) != nil
            else { throw FixtureError.mismatch("Exact Unicode token boundary") }
        }
    }

    // Fixtures describe complete authoring works. Exercise the wire catalogue
    // and independently decoded bodies rather than an eager course payload.
    static func splitLibraryFixture(_ value: Any?) throws -> (catalogue: Data?, bodies: [Data]) {
        guard let value else { return (nil, []) }
        guard let authored = value as? [String: Any], let works = authored["works"] as? [[String: Any]] else {
            return (try JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed), [])
        }
        var descriptors: [[String: Any]] = [], bodies: [Data] = []
        let hash = String(repeating: "0", count: 64)
        for work in works {
            var descriptor = work.filter { ["id", "title", "author", "kind", "level"].contains($0.key) }
            descriptor["version"] = "1.0.0"
            descriptor["path"] = "library/works/\(work["id"] as? String ?? "")/\(hash).json"
            descriptor["sha256"] = hash
            descriptors.append(descriptor)
            let body: [String: Any] = ["id": work["id"] ?? NSNull(), "version": "1.0.0",
                "sections": work["sections"] ?? NSNull(), "links": authored["links"] ?? NSNull()]
            bodies.append(try JSONSerialization.data(withJSONObject: body))
        }
        var catalogue: [String: Any] = ["version": authored["version"] ?? NSNull(), "works": descriptors]
        if let collections = authored["collections"] { catalogue["collections"] = collections }
        return (try JSONSerialization.data(withJSONObject: catalogue), bodies)
    }

    static func verifyLibrary(_ course: Course, bodies: [Data]) throws {
        guard let library = course.library else {
            guard bodies.isEmpty else { throw FixtureError.mismatch("Unexpected library body") }
            return
        }
        let decoder = JSONDecoder()
        let payloads = try bodies.map { try decoder.decode(LibraryWorkPayload.self, from: $0) }
        guard payloads.count == library.works.count, Set(payloads.map(\.id)).count == payloads.count else { throw CourseError.invalidContent }
        func paragraphs(_ sections: [LibrarySection]) -> [LibraryParagraph] {
            sections.flatMap { $0.paragraphs + paragraphs($0.sections ?? []) }
        }
        var total = 0, links = 0
        for descriptor in library.works {
            guard let payload = payloads.first(where: { $0.id == descriptor.id }) else { throw CourseError.invalidContent }
            let work = try course.resolveLibraryWork(payload, descriptor: descriptor)
            let index = InlineWordIndex(work.links)
            let passages = paragraphs(work.sections)
            total += passages.count; links += work.links.count
            let byID = Dictionary(uniqueKeysWithValues: passages.map { ($0.id, $0) })
            for link in work.links {
                guard let paragraph = byID[link.from], let anchor = link.anchor,
                      let reference = index.references(blockID: paragraph.id, paragraph: anchor.paragraph).first(where: { $0.anchor == anchor }),
                      let attributed = index.attributedParagraph(paragraph.arabic, blockID: paragraph.id, paragraph: anchor.paragraph),
                      String(attributed.characters).utf8.elementsEqual(paragraph.arabic.utf8),
                      attributed.runs.contains(where: { $0.link == reference.url }),
                      course.words(for: reference)?.map(\.id).contains(link.to) == true,
                      index.reference(for: reference.url)?.wordIDs == reference.wordIDs
                else { throw FixtureError.mismatch("Library exact word route failed: " + link.from) }
            }
        }
        print("PASS: library \(library.works.count) works, \(total) aligned paragraphs, \(links) exact links")
    }

    static func main() throws {
        guard (2...3).contains(CommandLine.arguments.count) else { throw FixtureError.malformed }
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        guard let fixtures = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !fixtures.isEmpty else { throw FixtureError.malformed }
        let decoder = JSONDecoder()
        func fixtureManifest(hasLibrary: Bool) -> Manifest {
            Manifest(schemaVersion: 1, version: "1.0.0", files: FileType.allCases.filter { $0 != .library || hasLibrary }.map {
                Manifest.File(name: $0, path: $0.rawValue + ".json", version: "1.0.0",
                              sha256: String(repeating: "0", count: 64))
            })
        }
        let withoutLibrary = fixtureManifest(hasLibrary: false)
        let withLibrary = fixtureManifest(hasLibrary: true)
        try withoutLibrary.validate()
        try withLibrary.validate()
        for files in [withLibrary.files + [withLibrary.file(.library)!],
                      withLibrary.files.filter { $0.name != .book },
                      withoutLibrary.files + [Manifest.File(name: .library, path: "test.json", version: "1.0.0", sha256: String(repeating: "0", count: 64))]] {
            do {
                try Manifest(schemaVersion: 1, version: "1.0.0", files: files).validate()
                throw FixtureError.mismatch("Invalid library manifest accepted")
            } catch CourseError.invalidManifest {}
        }
        var names = Set<String>()
        var positive = 0
        var negative = 0
        for fixture in fixtures {
            guard let id = fixture["id"] as? String, names.insert(id).inserted,
                  let valid = fixture["valid"] as? Bool,
                  let book = fixture["book"], let tests = fixture["test"],
                  let dictionary = fixture["dictionary"] else { throw FixtureError.malformed }
            // Serialize outside the rejection handler: malformed test harness
            // inputs are failures, not successful negative cases.
            let bookData = try JSONSerialization.data(withJSONObject: book)
            let testData = try JSONSerialization.data(withJSONObject: tests)
            let dictionaryData = try JSONSerialization.data(withJSONObject: dictionary)
            let libraryParts = try splitLibraryFixture(fixture["library"])
            let libraryData = libraryParts.catalogue
            let course: Course
            do {
                course = try decode(manifest: libraryData == nil ? withoutLibrary : withLibrary, book: bookData, tests: testData, dictionary: dictionaryData, library: libraryData)
                try verifyLibrary(course, bodies: libraryParts.bodies)
            } catch CourseError.invalidContent {
                guard !valid else { throw FixtureError.mismatch("Unexpected rejection of \(id): invalid content") }
                negative += 1
                print("PASS: rejected \(id)")
                continue
            } catch let error as DecodingError {
                guard !valid else { throw FixtureError.mismatch("Unexpected rejection of \(id): \(error)") }
                negative += 1
                print("PASS: rejected \(id)")
                continue
            }
            guard valid else { throw FixtureError.mismatch("Unexpected acceptance of \(id)") }
            if id == "list-style-ordered" || id == "list-style-bullet" {
                guard let list = course.book.content.first?.contents?.first?.list,
                      list.usesOrderedList == (id == "list-style-ordered"),
                      !list.usesArabicLayout else { throw FixtureError.mismatch("List style changed \(id)") }
            }
            if id == "quiz-context-and-explanation-valid" {
                let question = course.tests.content[0].questions[0]
                guard question.context?.first?.text?.usesArabicLayout == true,
                      question.explanation?.first?.list?.usesOrderedList == true else {
                    throw FixtureError.mismatch("Quiz shared block styles changed")
                }
            }
            try verifyInlineWords(course, fixture: id)
            // Omitted optionals must round trip as valid wire data, not null.
            let encoder = JSONEncoder()
            let roundTrip = try decoder.decode(BookModel.self, from: encoder.encode(course.book))
            let roundTripTests = try decoder.decode(TestModel.self, from: encoder.encode(course.tests))
            let roundTripDictionary = try decoder.decode(DictionaryModel.self, from: encoder.encode(course.dictionary))
            let roundTripLibrary = try course.library.map { try decoder.decode(LibraryModel.self, from: encoder.encode($0)) }
            guard roundTrip == course.book, roundTripTests == course.tests,
                  roundTripDictionary == course.dictionary, roundTripLibrary == course.library else { throw FixtureError.mismatch("Round trip changed \(id)") }
            positive += 1
            print("PASS: accepted \(id)")
        }
        guard positive > 0, negative > 0 else { throw FixtureError.malformed }
        print("PASS: \(positive) valid and \(negative) invalid cross-repository contract fixtures")

        if CommandLine.arguments.count == 3 {
            // Validate the actual generated candidate package as well as examples.
            // The producer checks the byte hashes separately; this job exercises
            // the authoritative app decoder, manifest and content rules.
            let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
            func read(_ path: String) throws -> Data {
                try Data(contentsOf: root.appendingPathComponent(path))
            }
            let actualManifest = try decoder.decode(Manifest.self, from: read("manifest.json"))
            try actualManifest.validate()
            let actual = try decode(manifest: actualManifest, book: read(actualManifest.file(.book)!.path),
                tests: read(actualManifest.file(.test)!.path), dictionary: read(actualManifest.file(.dictionary)!.path),
                library: actualManifest.file(.library).map { try read($0.path) })
            try verifyLibrary(actual, bodies: (actual.library?.works ?? []).map { try read($0.path) })
            for link in actual.book.links where link.kind == .test {
                guard let test = actual.tests.content.first(where: { $0.id == link.to }),
                      actual.tests(linkedTo: link.from).contains(test),
                      actual.relatedSourceIDs(for: test).contains(link.from) else {
                    throw FixtureError.mismatch("Stable test link lost: \(link.from) -> \(link.to)")
                }
            }
            let references = InlineWordIndex(actual.book.links)
            let anchored = actual.book.links.filter { $0.anchor != nil }
            for link in anchored {
                guard let anchor = link.anchor,
                      let reference = references.references(blockID: link.from, paragraph: anchor.paragraph)
                        .first(where: { $0.anchor == anchor }),
                      reference.wordIDs.contains(link.to),
                      let words = actual.words(for: reference),
                      references.reference(for: reference.url)?.wordIDs == words.map(\.id)
                else { throw FixtureError.mismatch("Published word route failed: " + link.from) }
            }
            // An unanchored association remains in CourseLink, but cannot
            // independently cause an interactive link in the reader.
            for link in actual.book.links where link.kind == .word && link.anchor == nil {
                if !anchored.contains(where: { $0.from == link.from && $0.to == link.to && $0.surface == link.surface }),
                   let existing = references.references(blockID: link.from, paragraph: 0).first(where: {
                       $0.wordIDs.contains(link.to) && $0.surface == link.surface
                   }) {
                    throw FixtureError.mismatch("Unanchored word link became interactive: " + existing.surface)
                }
            }
            print("PASS: \(anchored.count) authored word occurrence associations resolve to dictionary entries")
            print("PASS: candidate \(actual.manifest.version), \(actual.book.content.count) roots, \(actual.tests.content.count) tests, \(actual.dictionary.content.count) words")
        }
    }
}
