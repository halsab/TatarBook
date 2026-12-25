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
        precondition(index.chapters.count == 77 && index.nodes.count == 346)
        let route = index.chapters.filter { index.nodes[$0]!.inSequence }
        precondition(route.count == 57 && route.first == "l006" && route.last == "l100")
        precondition(index.neighbor("l008", step: 1)?.id == "l010")
        precondition(index.neighbor("l010", step: -1)?.id == "l008")
        precondition(index.neighbor("l100", step: 1) == nil)
        precondition(index.nodes["l007"]?.role == .answer)
        // The published role identifies answers; validate every association against the
        // actual content, including sibling practice pages and multiple answers in one lesson.
        let expectedAnswerAnchors = [
            "l007": "b0035", "l009": "b0040", "l012": "l011", "l014": "b0059",
            "l015": "b0056", "l018": "b0068", "l019": "b0071", "l024": "l023",
            "l027": "b0092", "l032": "l031", "l034": "b0106", "l036": "b0111",
            "l039": "b0122", "l041": "b0128", "l046": "l045", "l048": "b0142",
            "l050": "b0147", "l054": "b0160", "l056": "b0164", "l060": "l059",
            "l063": "l062", "l067": "l066", "l070": "l069", "l073": "l072", "l077": "l076"
        ]
        let actualAnswers = Set(index.nodes.values.filter { $0.role == .answer }.map(\.id))
        precondition(actualAnswers == Set(expectedAnswerAnchors.keys))
        precondition(index.answerAnchors == expectedAnswerAnchors)
        var visibleIDs = Set<String>()
        func collectVisible(_ items: [ContentModel]) {
            for item in items {
                precondition(visibleIDs.insert(item.id).inserted)
                collectVisible(index.children(of: item.id))
            }
        }
        collectVisible(index.roots)
        for (answer, anchor) in expectedAnswerAnchors {
            precondition(!visibleIDs.contains(answer) && visibleIDs.contains(anchor))
            precondition(!index.chapters.contains(answer))
            precondition(index.answers(at: anchor).contains { $0.id == answer })
            precondition(index.reveals(at: anchor).contains { $0.id == answer })
            precondition(index.reveals(at: answer).isEmpty)
            let target = index.place(answer)!
            precondition(target.reveal == answer && target.withoutReveal == index.place(anchor))
            precondition(index.reveals(on: target.chapter).contains { $0.id == answer && $0.kind == .answer })
            let contents = index.nodes[answer]!.contents!
            precondition(!contents.isEmpty)
            for block in contents {
                precondition(!visibleIDs.contains(block.id))
                let bookmark = index.place(block.id)!
                precondition(bookmark.reveal == answer && bookmark.revealBlock == block.id)
                precondition(bookmark.withoutReveal == target.withoutReveal)
                // Persisted reading state from before the answer-sheet update.
                let legacy = ReadingPlace(chapter: answer, block: block.id)
                precondition(index.restored(legacy) == bookmark)
            }
            precondition(index.restored(ReadingPlace(chapter: answer)) == target)
        }
        // A genuine lesson whose title happens to mention answers stays visible.
        precondition(visibleIDs.contains("l016") && visibleIDs.contains("l083"))
        let twoAnswers = index.reveals(on: "l020")
        precondition(twoAnswers.map(\.id) == ["l018", "l019"])
        precondition(twoAnswers.map(\.typeLabel) == ["Җавап 1", "Җавап 2"])
        precondition(twoAnswers.map(\.title) == ["Йә турындагы җавап", "Соңгы тамга турындагы җавап"])
        // Different questions on the same page must not share a reveal button.
        precondition(index.reveals(at: "b0068").map(\.id) == ["l018"])
        precondition(index.reveals(at: "b0071").map(\.id) == ["l019"])
        precondition(index.reveals(at: "l020").isEmpty)
        precondition(index.reveals(at: "l011").map(\.id) == ["l012"])
        // Check the marked translations when testing the exact current dev package.
        if book.revision >= 3 {
            let expected = Dictionary(uniqueKeysWithValues: stride(from: 201, through: 243, by: 2).map {
                (String(format: "b%04d", $0), String(format: "b%04d", $0 - 1))
            })
            let actual = index.revealAnchors.filter { index.nodes[$0.key]?.revealKind == .translation }
            precondition(actual == expected && actual.count == 22)
            // Every published reveal belongs to its own block or chapter heading.
            precondition(Set(index.revealAnchors.values).count == index.revealAnchors.count)
            for (id, anchor) in expected {
                precondition(index.reveals(at: anchor).map(\.id) == [id])
                precondition(visibleIDs.contains(anchor) && !visibleIDs.contains(id))
                precondition(index.place(id)?.withoutReveal == index.place(anchor))
            }
        }
        // Typed blocks use an optional wire field, and no title heuristics.
        let typedJSON = """
        {"revision":1,"links":[],"content":[{"id":"l1","kind":"chapter","role":"reading","title":"Уку","contents":[
          {"id":"b1","kind":"block","text":{"title":"Иске имля","texts":["علم"],"style":"arabic"}},
          {"id":"b2","kind":"block","reveal":"translation","text":{"title":"Хәзерге татарча","texts":["Белем"]}},
          {"id":"b3","kind":"block","reveal":"answer","text":{"title":"Бер үк исем","texts":["Җавап"]}},
          {"id":"b4","kind":"block","reveal":"answer","text":{"title":"Бер үк исем","texts":["Икенче җавап"]}},
          {"id":"b5","kind":"block","reveal":"hint","text":{"texts":["Киңәш"]}},
          {"id":"b6","kind":"block","text":{"title":"Хәзерге татарча","texts":["Гадәти текст"]}},
          {"id":"b7","kind":"block","reveal":"future","text":{"texts":["Киләчәк"]}}
        ]}]}
        """
        let typedBook = try! JSONDecoder().decode(BookModel.self, from: Data(typedJSON.utf8))
        let typed = BookIndex(typedBook)
        precondition(typed.children(of: "l1").map(\.id) == ["b1", "b6", "b7"])
        let helpers = typed.reveals(on: "l1")
        precondition(helpers.map(\.id) == ["b2", "b3", "b4", "b5"])
        precondition(helpers.map(\.kind) == [.translation, .answer, .answer, .hint])
        precondition(helpers.map(\.typeLabel) == ["Тәрҗемә", "Җавап 1", "Җавап 2", "Ярдәм"])
        precondition(helpers[1].title == helpers[2].title && helpers[3].title == nil)
        precondition(typed.place("b2")?.reveal == "b2")
        precondition(typed.restored(ReadingPlace(chapter: "l1", block: "b2")) == typed.place("b2"))
        precondition(typed.results("Белем", scope: "l1").contains { $0.id == "b2" })
        precondition(typed.reveals(on: "missing").isEmpty)
        precondition(typed.reveals(at: "b1").map(\.id) == helpers.map(\.id))
        precondition(typed.reveals(at: "l1").isEmpty && typed.reveals(at: "b6").isEmpty)
        precondition(typed.reveals(at: "b1").map(\.typeLabel) == ["Тәрҗемә", "Җавап 1", "Җавап 2", "Ярдәм"])

        precondition(index.results("ХӘРЕФНЕ ТАНУ", scope: "l008").first?.id == "l008")
        precondition(index.results("ХӘРЕФНЕ ТАНУ", scope: "l013").isEmpty)
        precondition(index.results("камыш", scope: "l102").contains { $0.id == "l082" })
        precondition(!index.results("камыш", scope: "l008").contains { $0.id == "l082" })
        // A sibling answer belongs to its corresponding practice page, not another section.
        let answerQuery = index.nodes["b0048"]!.passages.first!
        precondition(index.results(answerQuery, scope: "l011").contains { $0.id == "b0048" })
        precondition(!index.results(answerQuery, scope: "l008").contains { $0.id == "b0048" })
        reader.toggle("b0048")
        reader.open("b0048")
        precondition(reader.path.last == .page(index.place("b0048")!))
        reader.path.removeAll()
        reader.open("b0048", query: answerQuery)
        precondition(reader.path.last == .page(index.place("b0048")!, query: answerQuery))
        reader.path.removeAll()
        reader.toggle("b0048")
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
        reader.remember(index.place("b0048")!)
        precondition(reader.last == index.place("l011"))
        print("PASS: outline, reading order, all 25 answer associations, saved references, scoped search, Unicode, marks, position and fallback")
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
