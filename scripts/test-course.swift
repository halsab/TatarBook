import CoreGraphics
import Foundation

@main
struct CourseRegression {
    static func checkSnapshotReader(_ book: BookModel) {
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
        precondition(index.revealAnchors.filter { index.nodes[$0.key]?.role == .answer } == expectedAnswerAnchors)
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
            precondition(index.reveal(at: anchor)?.id == answer)
            precondition(index.reveal(at: answer) == nil)
            let target = index.place(answer)!
            precondition(target.reveal == answer && target.withoutReveal == index.place(anchor))
            precondition(index.reveal(at: anchor)?.kind == .answer)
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
        precondition(index.reveal(at: "b0068")?.title == "Йә турындагы җавап")
        precondition(index.reveal(at: "b0071")?.title == "Соңгы тамга турындагы җавап")
        // Different questions on the same page must not share a reveal button.
        precondition(index.reveal(at: "b0068")?.id == "l018")
        precondition(index.reveal(at: "b0071")?.id == "l019")
        precondition(index.reveal(at: "l020") == nil)
        precondition(index.reveal(at: "l011")?.id == "l012")
        // Check the marked translations when testing the exact current dev package.
        do {
            let expected = Dictionary(uniqueKeysWithValues: stride(from: 201, through: 243, by: 2).map {
                (String(format: "b%04d", $0), String(format: "b%04d", $0 - 1))
            })
            let actual = index.revealAnchors.filter { index.nodes[$0.key]?.revealKind == .translation }
            precondition(actual == expected && actual.count == 22)
            // Every published reveal belongs to its own block or chapter heading.
            precondition(Set(index.revealAnchors.values).count == index.revealAnchors.count)
            for (id, anchor) in expected {
                precondition(index.reveal(at: anchor)?.id == id)
                precondition(visibleIDs.contains(anchor) && !visibleIDs.contains(id))
                precondition(index.place(id)?.withoutReveal == index.place(anchor))
            }
        }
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
        print("PASS: explicit course snapshot")
    }

    // Exercise every published package without freezing its authoring counts or identifiers.
    static func checkReaderInvariants(_ book: BookModel) {
        let index = BookIndex(book)
        var raw: [String: ContentModel] = [:]
        func visitRaw(_ nodes: [ContentModel]) {
            for node in nodes {
                precondition(raw.updateValue(node, forKey: node.id) == nil)
                visitRaw(node.contents ?? [])
            }
        }
        visitRaw(book.content)
        precondition(Set(index.nodes.keys) == Set(raw.keys))
        var visible = Set<String>()
        func visitVisible(_ nodes: [ContentModel]) {
            for node in nodes {
                precondition(visible.insert(node.id).inserted)
                visitVisible(index.children(of: node.id))
            }
        }
        visitVisible(index.roots)
        precondition(Set(index.revealAnchors.values).count == index.revealAnchors.count)
        for (id, node) in raw {
            if let anchor = node.revealFor, node.revealKind != nil {
                precondition(index.revealAnchors[id] == anchor, "Incorrect explicit reveal: " + id)
            }
            if let owner = index.revealContaining(id) {
                guard let anchor = index.revealAnchors[owner],
                      let place = index.place(id) else { preconditionFailure("Lost reveal " + id) }
                precondition(visible.contains(anchor) && !visible.contains(id))
                precondition(index.reveal(at: anchor)?.id == owner)
                precondition(place.reveal == owner && place.withoutReveal == index.place(anchor))
            } else {
                precondition(visible.contains(id), "Lost content " + id)
                precondition(index.place(id) != nil)
            }
        }
        let route = index.chapters.filter { index.nodes[$0]?.inSequence == true }
        for (position, id) in route.enumerated() {
            let previous = position > 0 ? route[position - 1] : nil
            let next = position + 1 < route.count ? route[position + 1] : nil
            precondition(index.neighbor(id, step: -1)?.id == previous)
            precondition(index.neighbor(id, step: 1)?.id == next)
        }
        // Every stored ID resolves; deletion/reordering are exercised separately in fixtures.
        for id in raw.keys {
            if let place = index.place(id) {
                precondition(index.restored(place) == place)
            }
        }
        print("PASS: general course invariants")
    }

    static func checkSyntheticReader() {
        let json = """
        {"version":"0.0.1","links":[],"content":[
          {"id":"l1","kind":"chapter","role":"reading","title":"Уку","contents":[
            {"id":"b1","kind":"block","text":{"title":"Иске имля","texts":["⁧عِلْم⁩"],"style":"arabic"}},
            {"id":"b3","kind":"block","text":{"texts":["Икенче күнегү"]}},
            {"id":"b2","kind":"block","reveal":"translation","revealFor":"b1","text":{"title":"Хәзерге татарча","texts":["Белем"]}},
            {"id":"b4","kind":"block","reveal":"answer","revealFor":"b3","text":{"texts":["Җавап"]}},
            {"id":"b5","kind":"block","text":{"title":"Хәзерге татарча","texts":["Гадәти текст"]}},
            {"id":"b6","kind":"block","reveal":"hint","revealFor":"b5","text":{"texts":["Киңәш"]}},
            {"id":"b7","kind":"block","reveal":"future","text":{"texts":["Киләчәк"]}}
          ]},
          {"id":"l2","kind":"chapter","role":"practice","title":"Күнегү","contents":[{"id":"b8","kind":"block","text":{"texts":["Бирем"]}}]},
          {"id":"l3","kind":"chapter","role":"answer","revealFor":"l2","title":"Җаваплар","contents":[{"id":"b9","kind":"block","text":{"texts":["Чишелеш"]}}]}
        ]}
        """
        let book = try! JSONDecoder().decode(BookModel.self, from: Data(json.utf8))
        checkReaderInvariants(book)
        let suite = "book.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let reader = BookViewModel(book, source: "Dev", defaults: defaults)
        let index = reader.index
        precondition(index.children(of: "l1").map(\.id) == ["b1", "b3", "b5", "b7"])
        precondition(index.revealAnchors == ["b2":"b1", "b4":"b3", "b6":"b5", "l3":"l2"])
        precondition(index.reveal(at: "b1")?.kind == .translation)
        precondition(index.reveal(at: "b3")?.kind == .answer)
        precondition(index.reveal(at: "b5")?.kind == .hint)
        precondition(index.reveal(at: "b6") == nil)
        precondition(index.place("b2")?.reveal == "b2")
        precondition(index.results("Белем", scope: "l1").contains { $0.id == "b2" })
        precondition(index.results("Белем", scope: "l2").isEmpty)
        precondition(index.results("Чишелеш", scope: "l2").contains { $0.id == "b9" })
        precondition(index.path("b9").contains("Күнегү"))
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
        let marked = "⁧عِلْم⁩"
        let range = BookSearch.match("علم", in: marked)!
        precondition(String(marked[range]) == "عِلْم")
        precondition(index.results("علم").contains { $0.id == "b1" })
        precondition(index.restored(ReadingPlace(chapter: "l3", block: "b9")) == index.place("b9"))
        var place = index.place("b3")!
        place.fraction = 0.41
        reader.remember(place)
        reader.toggle("b1")
        let restored = BookViewModel(book, source: "Dev", defaults: defaults)
        precondition(restored.last == place && restored.saved == ["b1"])
        precondition(BookViewModel(book, source: "Prod", defaults: defaults).saved.isEmpty)
        precondition(index.restored(ReadingPlace(chapter: "l1", block: "removed"))?.block == nil)
        let frames = ["b1": CGRect(x: 0, y: 80, width: 320, height: 100),
                      "b3": CGRect(x: 0, y: 200, width: 320, height: 600)]
        let half = index.visiblePlace(chapter: "l1", top: 492, frames: frames)!
        precondition(half.block == "b3" && half.fraction == 0.5)
        precondition(half.offset(in: CGRect(x: 0, y: 110, width: 390, height: 400)) == 302)
        reader.open("l1")
        reader.step(from: "l1", step: 1)
        precondition(reader.path == [.page(index.place("l2")!)])
        reader.step(from: "l2", step: -1)
        precondition(reader.path == [.page(index.place("l1")!)])

        // Invalid or duplicate associations are never silently lost
        // by the renderer (strict publisher/client validation is tested separately).
        let duplicate = json.replacingOccurrences(of: "\"revealFor\":\"b3\"", with: "\"revealFor\":\"b1\"")
        let duplicateBook = try! JSONDecoder().decode(BookModel.self, from: Data(duplicate.utf8))
        let duplicateIndex = BookIndex(duplicateBook)
        precondition(duplicateIndex.reveal(at: "b1")?.id == "b2")
        precondition(duplicateIndex.children(of: "l1").contains { $0.id == "b4" })
        let missing = json.replacingOccurrences(of: "\"revealFor\":\"b3\"", with: "\"revealFor\":\"missing\"")
        let missingBook = try! JSONDecoder().decode(BookModel.self, from: Data(missing.utf8))
        let missingIndex = BookIndex(missingBook)
        precondition(missingIndex.children(of: "l1").contains { $0.id == "b4" })
        // A foreground package change must retain route and reading-place IDs.
        let changedJSON = json.replacingOccurrences(of: "\"0.0.1\"", with: "\"0.0.2\"")
            .replacingOccurrences(of: "Икенче күнегү", with: "Яңартылган күнегү")
        let changedBook = try! JSONDecoder().decode(BookModel.self, from: Data(changedJSON.utf8))
        reader.replaceBook(changedBook)
        precondition(reader.path == [.page(place)])
        precondition(reader.last == place && reader.saved == ["b1"])
        precondition(reader.index.results("Яңартылган").contains { $0.id == "b3" })
        let unspecified = json.replacingOccurrences(of: ",\"revealFor\":\"b5\"", with: "")
        let unspecifiedBook = try! JSONDecoder().decode(BookModel.self, from: Data(unspecified.utf8))
        let unspecifiedIndex = BookIndex(unspecifiedBook)
        precondition(unspecifiedIndex.reveal(at: "b5") == nil)
        precondition(unspecifiedIndex.children(of: "l1").contains { $0.id == "b6" })
        print("PASS: independent reader fixture, reveal anchors, navigation, search and restoration")
    }

    static func checkRevealValidation(_ course: Course) throws {
        let json = """
        {"version":"\(course.book.version)","links":[],"content":[
          {"id":"fixture-l1","kind":"chapter","role":"reading","title":"Уку","contents":[
            {"id":"fixture-b1","kind":"block","text":{"texts":["Бер"]}},
            {"id":"fixture-b2","kind":"block","text":{"texts":["Ике"]}},
            {"id":"fixture-b3","kind":"block","reveal":"translation","revealFor":"fixture-b1","text":{"texts":["Тәрҗемә"]}},
            {"id":"fixture-b4","kind":"block","reveal":"hint","revealFor":"fixture-b2","text":{"texts":["Киңәш"]}}
          ]},
          {"id":"fixture-l2","kind":"chapter","role":"reading","title":"Икенче","contents":[
            {"id":"fixture-b5","kind":"block","text":{"texts":["Өч"]}}
          ]}
        ]}
        """
        func candidate(_ text: String) throws -> Course {
            let book = try JSONDecoder().decode(BookModel.self, from: Data(text.utf8))
            return Course(manifest: course.manifest, book: book, tests: course.tests, dictionary: course.dictionary)
        }
        try candidate(json).validate()
        for invalid in [
            json.replacingOccurrences(of: "\"revealFor\":\"fixture-b2\"", with: "\"revealFor\":\"fixture-b1\""),
            json.replacingOccurrences(of: "\"revealFor\":\"fixture-b2\"", with: "\"revealFor\":\"missing\""),
            json.replacingOccurrences(of: "\"revealFor\":\"fixture-b2\"", with: "\"revealFor\":\"fixture-b4\""),
            json.replacingOccurrences(of: "\"revealFor\":\"fixture-b2\"", with: "\"revealFor\":\"fixture-b5\""),
            json.replacingOccurrences(of: "\"revealFor\":\"fixture-b2\"", with: "\"revealFor\":\"fixture-b3\""),
            json.replacingOccurrences(of: ",\"revealFor\":\"fixture-b2\"", with: "")
        ] {
            do {
                try candidate(invalid).validate()
                fatalError("accepted invalid helper anchor")
            } catch CourseError.invalidContent {}
        }
        print("PASS: explicit anchor validation and rejection of invalid relationships")
    }

    static func incrementPatch(_ version: String) -> String {
        let components = version.split(separator: ".").map { Int($0)! }
        return "\(components[0]).\(components[1]).\(components[2] + 1)"
    }

    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let loader = CourseLoader(source: .prod, directory: tmp)
        func read(_ path: String) throws -> Data {
            try Data(contentsOf: root.appendingPathComponent(path))
        }
        let initial = await loader.cachedCourse()
        precondition(initial == nil)
        let course = try await loader.update(fetch: read)
        let installed = await loader.cachedCourse()
        precondition(installed?.manifest == course.manifest)
        let restarted = CourseLoader(source: .prod, directory: tmp)
        let offline = await restarted.cachedCourse()
        precondition(offline?.manifest == course.manifest)
        checkReaderInvariants(course.book)
        checkSyntheticReader()
        try checkRevealValidation(course)
        // Snapshot expectations are deliberately opt-in; new content is not a regression.
        if CommandLine.arguments.dropFirst(2).contains("--snapshot") {
            checkSnapshotReader(course.book)
            precondition(course.book.content.count == 7 && course.dictionary.content.count == 6019)
            precondition(course.tests.content.flatMap(\.questions).count == 308)
        }
        let saved = try loader.store.read()
        let cached = try saved.validated()
        precondition(cached.manifest == course.manifest)
        _ = try await loader.update { path in
            precondition(path == "manifest.json")
            return try read(path)
        }

        precondition(CourseVersion("0.0.10")! > CourseVersion("0.0.9")!)
        precondition(CourseVersion("0.1.0")! > CourseVersion("0.0.999")!)
        for noncanonical in ["01.0.0", "1.0", "1.0.0-beta", "-1.0.0", "1.0.9007199254740992"] {
            precondition(CourseVersion(noncanonical) == nil)
        }

        let old = saved.manifest
        let changed = old.files.map { file in
            file.name == .test ? Manifest.File(name: .test, path: file.path, version: incrementPatch(file.version),
                                               sha256: CourseArchive.checksum(Data("valid".utf8))) : file
        }
        let next = Manifest(schemaVersion: 1, version: incrementPatch(old.version), files: changed)
        do {
            _ = try await loader.update { path in
                if path == "manifest.json" { return try JSONEncoder().encode(next) }
                precondition(path == "test.json")
                return Data("corrupt".utf8)
            }
            fatalError("accepted corrupt update")
        } catch CourseError.invalidDownload {}
        let retained = await loader.cachedCourse()
        precondition(retained?.manifest == old)
        let after = try loader.store.read().validated()
        precondition(after.manifest == old)
        // A changed file with unchanged version must be rejected before downloading.
        let staleFiles = old.files.map { file in
            file.name == .test ? Manifest.File(name: .test, path: file.path, version: file.version,
                                               sha256: CourseArchive.checksum(Data("different".utf8))) : file
        }
        let stale = Manifest(schemaVersion: 1, version: incrementPatch(old.version), files: staleFiles)
        do {
            _ = try await loader.update { path in
                precondition(path == "manifest.json")
                return try JSONEncoder().encode(stale)
            }
            fatalError("accepted stale file version")
        } catch CourseError.staleVersion {}
        let kept = await loader.cachedCourse()
        precondition(kept?.manifest == old)

        let bad = CourseLink(from: "missing", to: "other", kind: .word, surface: nil)
        let book = BookModel(version: course.book.version, links: [bad], content: course.book.content)
        do {
            try Course(manifest: old, book: book, tests: course.tests, dictionary: course.dictionary).validate()
            fatalError("accepted broken link")
        } catch CourseError.invalidContent {}
        // Exercise an actual partial upgrade without relying on fixed course contents.
        let priorTest = old.file(.test)!
        let newTests = TestModel(version: incrementPatch(priorTest.version), content: course.tests.content)
        let testBytes = try JSONEncoder().encode(newTests)
        let newEntries = old.files.map { file in
            file.name == .test ? Manifest.File(name: .test, path: file.path, version: newTests.version,
                                               sha256: CourseArchive.checksum(testBytes)) : file
        }
        let upgraded = Manifest(schemaVersion: 1, version: incrementPatch(old.version), files: newEntries)
        let upgradedCourse = try await loader.update { path in
            if path == "manifest.json" { return try JSONEncoder().encode(upgraded) }
            precondition(path == "test.json")
            return testBytes
        }
        precondition(upgradedCourse.manifest == upgraded)
        precondition(upgradedCourse.tests.version == newTests.version)
        let newCache = await loader.cachedCourse()
        precondition(newCache?.manifest == upgraded)
        let newLoader = CourseLoader(source: .prod, directory: tmp)
        let storedUpgrade = await newLoader.cachedCourse()
        precondition(storedUpgrade?.manifest == upgraded)
        do {
            _ = try await loader.update { path in
                precondition(path == "manifest.json")
                return try JSONEncoder().encode(old)
            }
            fatalError("accepted stale manifest version")
        } catch CourseError.staleVersion {}
        print("PASS: real package, offline read, hash reuse, semver, atomic upgrade and rejection")
    }
}
