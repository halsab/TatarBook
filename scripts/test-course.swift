import Foundation

@main
struct CourseRegression {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let loader = CourseLoader(source: .prod, directory: tmp)
        func read(_ path: String) throws -> Data {
            try Data(contentsOf: root.appendingPathComponent(path))
        }
        let course = try await loader.update(fetch: read)
        precondition(course.book.content.count == 7 && course.dictionary.content.count == 6019)
        precondition(course.tests.content.flatMap(\.questions).count == 308)
        let saved = try loader.store.read()
        let cached = try saved.validated()
        precondition(cached.manifest == course.manifest)
        _ = try await loader.update { path in
            precondition(path == "manifest.json")
            return try read(path)
        }

        let old = saved.manifest
        let changed = old.files.map { file in
            file.name == .test ? Manifest.File(name: .test, path: file.path, revision: file.revision + 1,
                                               sha256: CourseArchive.checksum(Data("valid".utf8))) : file
        }
        let next = Manifest(schemaVersion: 1, revision: old.revision + 1, files: changed)
        do {
            _ = try await loader.update { path in
                if path == "manifest.json" { return try JSONEncoder().encode(next) }
                precondition(path == "test.json")
                return Data("corrupt".utf8)
            }
            fatalError("accepted corrupt update")
        } catch CourseError.invalidDownload {}
        let after = try loader.store.read().validated()
        precondition(after.manifest == old)
        let bad = CourseLink(from: "missing", to: "other", kind: .word, surface: nil)
        let book = BookModel(revision: course.book.revision, links: [bad], content: course.book.content)
        do {
            try Course(manifest: old, book: book, tests: course.tests, dictionary: course.dictionary).validate()
            fatalError("accepted broken link")
        } catch CourseError.invalidContent {}
        print("PASS: real package, offline read, reuse, integrity, failed update and reference checks")
    }
}
