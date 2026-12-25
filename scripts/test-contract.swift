import Foundation

// Exercise the exact Foundation-only app decoder and validator against the
// publisher's canonical fixture file. No UI, CryptoKit or Apple SDK is needed.
@main
struct CourseContractRegression {
    enum FixtureError: Error { case malformed, mismatch(String) }

    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw FixtureError.malformed }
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
                course = Course(manifest: manifest,
                    book: try decoder.decode(BookModel.self, from: bookData),
                    tests: try decoder.decode(TestModel.self, from: testData),
                    dictionary: try decoder.decode(DictionaryModel.self, from: dictionaryData))
                try course.validate()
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
    }
}
