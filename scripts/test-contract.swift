import Foundation

// Exercise the exact Foundation-only app decoder and validator against the
// publisher's canonical fixture file. No UI, CryptoKit or Apple SDK is needed.
@main
struct CourseContractRegression {
    enum FixtureError: Error { case malformed, mismatch(String) }

    static func decode(manifest: Manifest, book: Data, tests: Data, dictionary: Data) throws -> Course {
        let decoder = JSONDecoder()
        let course = Course(manifest: manifest,
            book: try decoder.decode(BookModel.self, from: book),
            tests: try decoder.decode(TestModel.self, from: tests),
            dictionary: try decoder.decode(DictionaryModel.self, from: dictionary))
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

    static func main() throws {
        guard (2...3).contains(CommandLine.arguments.count) else { throw FixtureError.malformed }
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        guard let fixtures = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !fixtures.isEmpty else { throw FixtureError.malformed }
        let decoder = JSONDecoder()
        let manifest = Manifest(schemaVersion: 1, version: "1.0.0", files: FileType.allCases.map {
            Manifest.File(name: $0, path: $0.rawValue + ".json", version: "1.0.0",
                          sha256: String(repeating: "0", count: 64))
        })
        try manifest.validate()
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
            let course: Course
            do {
                course = try decode(manifest: manifest, book: bookData, tests: testData, dictionary: dictionaryData)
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
            guard roundTrip == course.book, roundTripTests == course.tests,
                  roundTripDictionary == course.dictionary else { throw FixtureError.mismatch("Round trip changed \(id)") }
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
            let actual = try decode(manifest: actualManifest, book: read("book.json"),
                tests: read("test.json"), dictionary: read("dictionary.json"))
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
