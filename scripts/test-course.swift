import CoreGraphics
import Foundation

@main
struct CourseRegression {
    static func checkReader(_ book: BookModel) {
        let suite = "book.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let reader = BookViewModel(book, source: "Dev", defaults: defaults)
        let index = reader.index
        precondition(index.chapters.count == 102 && index.nodes.count == 346)
        let route = index.chapters.filter { index.nodes[$0]!.inSequence }
        precondition(route.count == 57 && route.first == "l006" && route.last == "l100")
        precondition(index.neighbor("l008", step: 1)?.id == "l010")
        precondition(index.neighbor("l010", step: -1)?.id == "l008")
        precondition(index.neighbor("l100", step: 1) == nil)
        precondition(index.nodes["l007"]?.role == .answer)
        precondition(index.results("ХӘРЕФНЕ ТАНУ").first?.id == "l008")
        for (query, block) in [("Муса", "b0076"), ("قامش", "b0206"), ("Бә: аста бер", "b0031"),
                                ("ت", "b0031"), ("тоташу һәм ара", "b0032")] {
            let hits = index.results(query)
            precondition(hits.contains { $0.id == block }, query)
            precondition(hits.allSatisfy { BookSearch.match(query, in: $0.text) != nil })
        }
        let marked = "⁧عِلْم⁩"
        let range = BookSearch.match("علم", in: marked)!
        precondition(String(marked[range]) == "عِلْم")
        precondition(index.results("  ").isEmpty)
        // A saved excerpt must not acquire an invented heading or repeat its real heading.
        func bookmarkBlock(text: TextContent? = nil, list: TextContent? = nil,
                           table: [TableSimpleCellContent]? = nil, rule: [String]? = nil) -> ContentModel {
            ContentModel(role: nil, id: "bookmark-fixture", kind: .block, title: nil,
                         text: text, list: list, vTable: table, hTable: nil, rule: rule, contents: nil)
        }
        let titled = bookmarkBlock(text: TextContent(title: "Башлам", texts: ["Башлам", "Өзекнең эчтәлеге"], footer: nil))
        precondition(titled.bookmarkHeading == "Башлам" && titled.bookmarkExcerpt == "Өзекнең эчтәлеге")
        let untitled = bookmarkBlock(text: TextContent(title: nil, texts: ["   ", "Өзек"], footer: nil))
        precondition(untitled.bookmarkHeading == nil && untitled.bookmarkExcerpt == "Өзек")
        let list = bookmarkBlock(list: TextContent(title: "Исемлек", texts: ["Беренче юл"], footer: nil))
        precondition(list.bookmarkHeading == "Исемлек" && list.bookmarkExcerpt == "Беренче юл")
        let rule = bookmarkBlock(rule: ["Кагыйдәнең чын тексты"])
        precondition(rule.heading == "Кагыйдә" && rule.bookmarkHeading == nil && rule.bookmarkExcerpt == "Кагыйдәнең чын тексты")
        let table = bookmarkBlock(table: [TableSimpleCellContent(head: "Хәреф", rows: ["А"])])
        precondition(table.bookmarkHeading == nil && table.bookmarkExcerpt == "Хәреф")
        precondition(index.neighbor(route.first!, step: -1) == nil)
        precondition(reader.last == nil && reader.saved.isEmpty)
        reader.toggle("b0076")
        reader.toggle("b0031")
        let frames = ["b0029": CGRect(x: 0, y: 80, width: 320, height: 100),
                      "b0030": CGRect(x: 0, y: 200, width: 320, height: 600)]
        let half = index.visiblePlace(chapter: "l008", top: 492, frames: frames)!
        precondition(half.block == "b0030" && half.fraction == 0.5)
        precondition(half.offset(in: CGRect(x: 0, y: 110, width: 390, height: 400)) == 302)
        precondition(index.visiblePlace(chapter: "l008", top: 0, frames: frames)?.block == nil)
        precondition(index.visiblePlace(chapter: "l008", top: 181, frames: frames)?.fraction == 0)
        var place = index.place("b0032")!
        place.fraction = 0.41
        reader.remember(place)
        let restored = BookViewModel(book, source: "Dev", defaults: defaults)
        precondition(restored.last == place && restored.saved == ["b0031", "b0076"])
        precondition(BookViewModel(book, source: "Prod", defaults: defaults).saved.isEmpty)
        restored.toggle("b0031")
        precondition(restored.saved == ["b0076"])
        restored.open("b0076")
        precondition(restored.path == [.page(index.place("b0076")!)])
        place = ReadingPlace(chapter: "moved", block: place.block)
        precondition(index.restored(place)?.chapter == "l008")
        place.block = "removed"
        place.parents = ["l021", "l013"]
        precondition(index.restored(place)?.chapter == "l013")
        place = ReadingPlace(chapter: "l008", block: "removed")
        precondition(index.restored(place)?.block == nil)
        print("PASS: outline, reading order, search, Unicode, marks, position and fallback")
    }

    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let loader = CourseLoader(source: .prod, directory: tmp)
        func read(_ path: String) throws -> Data {
            try Data(contentsOf: root.appendingPathComponent(path))
        }
        let course = try await loader.update(fetch: read)
        checkReader(course.book)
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
