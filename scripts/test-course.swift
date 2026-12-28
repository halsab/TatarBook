import CoreGraphics
import Foundation

@main
struct CourseRegression {
    static func checkBookmarkLabels() {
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
    }

    static func checkSnapshotReader(_ book: BookModel) {
        let suite = "book.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let reader = BookViewModel(book, source: "Dev", defaults: defaults)
        let index = reader.index
        let search = try! BookSearchIndex(index)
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
        precondition((try! search.results("ХӘРЕФНЕ ТАНУ", scope: "l008")).first?.id == "l008")
        precondition((try! search.results("ХӘРЕФНЕ ТАНУ", scope: "l013")).isEmpty)
        precondition((try! search.results("камыш", scope: "l102")).contains { $0.id == "l082" })
        precondition(!(try! search.results("камыш", scope: "l008")).contains { $0.id == "l082" })
        // A sibling answer belongs to its corresponding practice page, not another section.
        let answer = index.nodes["b0048"]!
        let answerQuery = answer.passages.first { index.matchAnchor(answer.id, query: $0) != nil }!
        precondition((try! search.results(answerQuery, scope: "l011")).contains { $0.id == "b0048" })
        precondition(!(try! search.results(answerQuery, scope: "l008")).contains { $0.id == "b0048" })
        reader.toggle("b0048")
        reader.open("b0048")
        precondition(reader.path.last == .page(index.place("b0048")!))
        reader.path.removeAll()
        reader.open("b0048", query: answerQuery)
        precondition(reader.path.last == .page(index.place("b0048")!, query: answerQuery))
        reader.path.removeAll()
        reader.toggle("b0048")
        precondition((try! search.results("ХӘРЕФНЕ ТАНУ")).first?.id == "l008")
        reader.open("l008")
        reader.selectOutline("b0030")
        reader.selectOutline("b0032")
        precondition(reader.path == [.page(index.place("b0032")!)])
        reader.path.removeAll()
        for (chapter, child, title) in [("l007", "b0028", "Җавапны чагыштыр"),
                                        ("l009", "b0036", "Җавапны чагыштыр"),
                                        ("l014", "b0050", "Җавапны чагыштыр"),
                                        ("l039", "b0119", "Нәтиҗәне чагыштыр")] {
            let hits = try! search.results(title)
            precondition(hits.contains { $0.id == chapter })
            precondition(!hits.contains { $0.id == child })
        }
        precondition(index.matchAnchor("b0007", query: "Сүз башында язылышы:")?.field == .textParagraph(5))
        precondition(index.matchAnchor("b0087", query: "Таблицада башка вак тамгалар")?.field == .table(.vertical, row: 2, column: 2))
        for (query, block) in [("Муса", "b0076"), ("قامش", "b0206"), ("Бә: аста бер", "b0031"),
                                ("ت", "b0031"), ("тоташу һәм ара", "b0032")] {
            let hits = try! search.results(query)
            precondition(hits.contains { $0.id == block }, query)
            precondition(hits.allSatisfy { BookSearch.match(query, in: $0.text) != nil })
        }
        let marked = "⁧عِلْم⁩"
        let range = BookSearch.match("علم", in: marked)!
        precondition(String(marked[range]) == "عِلْم")
        precondition((try! search.results("  ")).isEmpty)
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
        // Regressions specifically observed in this immutable published snapshot.
        precondition((try! search.results("муттәсыйлә» 26-ты")).contains { $0.id == "b0025" })
        precondition(!(try! search.results("**")).contains { $0.id == "b0025" })
        precondition((try! search.results("اويرهتهسى")).contains { $0.id == "b0228" })
        reader.path.removeAll()
        reader.open("l021")
        reader.open("l017")
        reader.open("l016")
        reader.step(from: "l016", step: -1)
        precondition(reader.path == [.page(index.place("l021")!), .page(index.place("l017")!)])
        let childFrames = ["l082": CGRect(x: 0, y: 100, width: 320, height: 80)]
        let childRow = index.visiblePlace(chapter: "l101", top: 132, frames: childFrames)!
        precondition(childRow.chapter == "l101" && childRow.child == "l082" && childRow.fraction == 0.5)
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

    static func checkOrderedQuestionAnswerPresentation() {
        let json = """
        {"version":"0.0.1","links":[],"content":[
          {"id":"lesson","kind":"chapter","role":"lesson","title":"Дәрес","contents":[
            {"id":"questions","kind":"block","list":{"title":"Сораулар","texts":["Беренче сорау","Икенче сорау"],"style":"ordered"}},
            {"id":"single","kind":"chapter","role":"answer","revealFor":"questions","title":"Җавапны чагыштыр","contents":[
              {"id":"answers","kind":"block","list":{"title":"Сан һәм исем","texts":["Беренче чишелеш","Икенче чишелеш"],"style":"ordered"}}
            ]},
            {"id":"practice","kind":"block","text":{"texts":["Күнегү"]}},
            {"id":"multiple","kind":"chapter","role":"answer","revealFor":"practice","title":"Җаваплар","contents":[
              {"id":"first","kind":"block","text":{"title":"Беренче бүлек","texts":["Аңлатма"]}},
              {"id":"second","kind":"block","text":{"title":"Икенче бүлек","texts":["Нәтиҗә"]}}
            ]},
            {"id":"bullet","kind":"block","list":{"texts":["Гадәти исемлек"]}}
          ]}
        ]}
        """
        let index = BookIndex(try! JSONDecoder().decode(BookModel.self, from: Data(json.utf8)))
        let search = try! BookSearchIndex(index)
        precondition(index.nodes["questions"]?.list?.usesOrderedList == true)
        precondition(index.nodes["answers"]?.list?.usesOrderedList == true)
        precondition(index.nodes["bullet"]?.list?.usesOrderedList == false)

        // The sheet has one native title and no invisible internal heading
        // in search. Ordered answer rows retain their own field addresses.
        precondition(index.reveal(at: "questions")?.heading == "Җавапны чагыштыр")
        precondition(index.nodes["single"]?.revealBodyHeadingToSuppress == "Сан һәм исем")
        precondition(index.matchAnchor("answers", query: "Сан һәм исем") == nil)
        precondition((try! search.results("Сан һәм исем")).isEmpty)
        precondition(index.matchAnchor("single", query: "Җавапны чагыштыр")?.field == .chapterTitle)
        precondition(index.matchAnchor("answers", query: "Икенче чишелеш")?.field == .listItem(1))
        precondition(index.matchAnchor("questions", query: "Беренче сорау")?.field == .listItem(0))
        precondition(index.matchAnchor("bullet", query: "Гадәти исемлек")?.field == .listItem(0))

        // Distinct multi-block subheadings still organize the explanation.
        precondition(index.nodes["multiple"]?.revealBodyHeadingToSuppress == "Җаваплар")
        precondition(index.matchAnchor("first", query: "Беренче бүлек")?.field == .textTitle)
        precondition(index.matchAnchor("second", query: "Икенче бүлек")?.field == .textTitle)

        // A body heading identical to the native title is suppressed as before.
        let duplicated = json.replacingOccurrences(of: "Беренче бүлек", with: "Җаваплар")
        let duplicatedIndex = BookIndex(try! JSONDecoder().decode(BookModel.self, from: Data(duplicated.utf8)))
        precondition(duplicatedIndex.matchAnchor("first", query: "Җаваплар") == nil)
        precondition(duplicatedIndex.matchAnchor("multiple", query: "Җаваплар")?.field == .chapterTitle)
        precondition(duplicatedIndex.matchAnchor("second", query: "Икенче бүлек")?.field == .textTitle)
        print("PASS: ordered lists and answer-sheet heading visibility")
    }

    static func checkSyntheticReader() {
        checkBookmarkLabels()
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
        let search = try! BookSearchIndex(index)
        precondition(index.children(of: "l1").map(\.id) == ["b1", "b3", "b5", "b7"])
        precondition(index.revealAnchors == ["b2":"b1", "b4":"b3", "b6":"b5", "l3":"l2"])
        precondition(index.reveal(at: "b1")?.kind == .translation)
        precondition(index.reveal(at: "b3")?.kind == .answer)
        precondition(index.reveal(at: "b5")?.kind == .hint)
        precondition(index.reveal(at: "b6") == nil)
        precondition(index.place("b2")?.reveal == "b2")
        precondition((try! search.results("Белем", scope: "l1")).contains { $0.id == "b2" })
        precondition((try! search.results("Белем", scope: "l2")).isEmpty)
        precondition((try! search.results("Чишелеш", scope: "l2")).contains { $0.id == "b9" })
        precondition(index.path("b9").contains("Күнегү"))
        precondition((try! search.results("  ")).isEmpty)
        let marked = "⁧عِلْم⁩"
        let range = BookSearch.match("علم", in: marked)!
        precondition(String(marked[range]) == "عِلْم")
        precondition((try! search.results("علم")).contains { $0.id == "b1" })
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
        // A new book revision opens a fresh reader using the persisted position and marks.
        let changedJSON = json.replacingOccurrences(of: "\"0.0.1\"", with: "\"0.0.2\"")
            .replacingOccurrences(of: "Икенче күнегү", with: "Яңартылган күнегү")
        let changedBook = try! JSONDecoder().decode(BookModel.self, from: Data(changedJSON.utf8))
        let updated = BookViewModel(changedBook, source: "Dev", defaults: defaults)
        let updatedSearch = try! BookSearchIndex(updated.index)
        precondition(updated.path.isEmpty)
        precondition(updated.last == place && updated.saved == ["b1"])
        precondition((try! updatedSearch.results("Яңартылган")).contains { $0.id == "b3" })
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
            return Course(manifest: course.manifest, book: book, tests: course.tests, dictionary: course.dictionary, library: course.library)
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

    static func checkReaderUpdates() throws {
        let json = """
        {"version":"1.0.0","links":[],"content":[
          {"id":"section","kind":"chapter","role":"section","title":"Section","contents":[
            {"id":"parent","kind":"chapter","role":"lesson","title":"Parent","contents":[
              {"id":"block1","kind":"block","text":{"texts":["**Bold** phrase", "⁧اويرهته‌سى⁩", "مُدّ"]}},
              {"id":"child","kind":"chapter","role":"lesson","title":"Child","contents":[
                {"id":"block2","kind":"block","text":{"texts":["Old search value"]}}]}]}]}]}
        """
        let decoder = JSONDecoder()
        let book = try decoder.decode(BookModel.self, from: Data(json.utf8))
        checkReaderInvariants(book)
        let suite = "book.updates." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = BookViewModel(book, source: "Dev", defaults: defaults)
        let firstSearch = try! BookSearchIndex(first.index)
        let second = BookViewModel(book, source: "Dev", defaults: defaults)
        let prod = BookViewModel(book, source: "Prod", defaults: defaults)

        first.open("section")
        first.open("parent")
        first.open("child")
        first.step(from: "child", step: -1)
        precondition(first.path == [.page(first.index.place("section")!), .page(first.index.place("parent")!)])
        precondition(second.path.isEmpty)
        first.toggle("block1")
        precondition(second.saved == ["block1"] && prod.saved.isEmpty)
        second.toggle("block2")
        precondition(first.saved == ["block2", "block1"])
        first.toggle("block1")
        precondition(second.saved == ["block2"] && prod.saved.isEmpty)

        let frames: [String: CGRect] = [
            "block1": CGRect(x: 0, y: 100, width: 320, height: 100),
            "child": CGRect(x: 0, y: 200, width: 320, height: 80)
        ]
        let row = first.index.visiblePlace(chapter: "parent", top: 232, frames: frames)!
        precondition(row.chapter == "parent" && row.child == "child" && row.block == nil &&
                     row.viewportAnchor == "child" && row.fraction == 0.5)
        first.remember(row)
        let relaunched = BookViewModel(book, source: "Dev", defaults: defaults)
        precondition(relaunched.last == row && second.last == nil)

        precondition((try! firstSearch.results("bold phrase")).first?.id == "block1")
        precondition((try! firstSearch.results("**")).isEmpty)
        precondition((try! firstSearch.results("اويرهتهسى")).first?.id == "block1")
        precondition((try! firstSearch.results("\u{0651}")).first?.id == "block1")
        precondition((try! firstSearch.results("\u{200F}")).isEmpty)
        precondition(BookSearch.visible("**Bold** phrase") == "Bold phrase")
        precondition(BookSearch.visible("**Bold** phrase", verbatim: true) == "**Bold** phrase")
        precondition(SearchNormalization.key("  ا وير \u{200C} ") == "ا وير")
        let shadda = "مُدّ"
        precondition(BookSearch.matches("а", in: "Абаа").count == 3)
        precondition(BookSearch.matches("ا", in: "اَ ا").count == 2)
        let signRange = BookSearch.match("\u{0651}", in: shadda)!
        precondition(String(shadda[signRange]) == "دّ")
        let mixed = "prefix \u{2067}" + String(repeating: "ب", count: 120) + "علم" +
            String(repeating: "ت", count: 120) + "\u{2069} suffix"
        let match = BookSearch.match("علم", in: mixed)!
        let snippet = String(mixed[BookSearch.excerptBounds(in: mixed, match: match)])
        precondition(snippet.hasPrefix("\u{2067}") && snippet.hasSuffix("\u{2069}"))

        // Same input + revised scope/model must use the changed index; generic
        // tests exercise the model revision, not the SwiftUI task lifecycle.
        let visiblePath = first.path
        first.open("block1", query: "bold phrase")
        precondition(first.path == visiblePath + [.page(first.index.place("block1")!, query: "bold phrase")])
        first.path.removeLast()
        first.open("block2")
        precondition(first.path == visiblePath + [.page(first.index.place("block2")!)])
        precondition((try! firstSearch.results("Old search value", scope: "parent")).first?.id == "block2")
        let grownJSON = json.replacingOccurrences(of: "1.0.0", with: "1.0.1")
            .replacingOccurrences(of: "Old search value", with: "New search value")
            .replacingOccurrences(of: #"["New search value"]"#, with: #"["New search value","Extra authored paragraph"]"#)
        let grown = try decoder.decode(BookModel.self, from: Data(grownJSON.utf8))
        let updated = BookViewModel(grown, source: "Dev", defaults: defaults)
        let updatedSearch = try! BookSearchIndex(updated.index)
        precondition(second.last == nil && updated.last == row)
        precondition(updated.bookVersion == "1.0.1" && updated.path.isEmpty)
        precondition((try! updatedSearch.results("Old search value", scope: "parent")).isEmpty)
        precondition((try! updatedSearch.results("New search value", scope: "parent")).first?.id == "block2")
        precondition((try! updatedSearch.results("Extra authored paragraph", scope: "parent")).first?.id == "block2")
        precondition(updated.index.matchAnchor("block2", query: "Extra authored paragraph")?.field == .textParagraph(1))
        precondition(updated.last == row && updated.saved == ["block2"])
        // Reopening another window at the same revision cannot erase shared progress.
        let again = BookViewModel(grown, source: "Dev", defaults: defaults)
        precondition(again.last == row)
        checkReaderInvariants(grown)
        print("PASS: revised index, visible text, grapheme highlights, child-row restoration and shared marks")
    }

    // Keep these negatives independent of the published IDs and package sizes.
    // CI must also run the generic entry point against new authoring revisions.
    static func checkStrictContent(_ course: Course) throws {
        let version = course.book.version
        let blockID = "contract-fixture-block"
        let validBlock = #"{"id":"contract-fixture-block","kind":"block","text":{"texts":["Body"]}}"#
        func decodeBook(_ body: String, title: String = "Chapter", id: String = "contract-fixture-chapter") throws -> BookModel {
            let json = """
            {"version":"\(version)","content":[{"id":"\(id)","kind":"chapter","role":"lesson","title":"\(title)","contents":[\(body)]}],"links":[]}
            """
            return try JSONDecoder().decode(BookModel.self, from: Data(json.utf8))
        }
        func validate(_ book: BookModel, tests: TestModel? = nil, dictionary: DictionaryModel? = nil) throws {
            let manifest = Manifest(schemaVersion: course.manifest.schemaVersion, version: course.manifest.version, files: course.manifest.files.filter { $0.name != .library })
            try Course(manifest: manifest, book: book, tests: tests ?? course.tests,
                       dictionary: dictionary ?? course.dictionary).validate()
        }
        func reject(_ message: String, _ operation: () throws -> Void) {
            do {
                try operation()
                preconditionFailure("Accepted invalid content: " + message)
            } catch CourseError.invalidContent {
                // Correctly rejected after decoding.
            } catch is DecodingError {
                // A wrong wire type can be rejected by the decoder.
            } catch {
                preconditionFailure("Unexpected rejection for " + message + ": " + String(describing: error))
            }
        }

        let book = try decodeBook(validBlock)
        try validate(book)
        let footnoteOnly = #"{"id":"contract-fixture-block","kind":"block","text":{"footer":"Footnote only"}}"#
        let footnoteBook = try decodeBook(footnoteOnly)
        try validate(footnoteBook)
        precondition((try! BookSearchIndex(BookIndex(footnoteBook)).results("Footnote only")).first?.id == blockID)

        let blankBodies = [
            #"{"text":{}}"#, #"{"rule":[]}"#, #"{"vTable":[]}"#, #"{"hTable":[]}"#,
            #"{"text":{"texts":[]}}"#, #"{"text":{"texts":[""]}}"#,
            #"{"text":{"title":"\u200f \u200c"}}"#, #"{"list":{"texts":[" "]}}"#,
            #"{"hTable":[{"head":"\u200f"}]}"#, #"{"vTable":[{"head":"Visible","rows":[]}]}"#,
            #"{"text":{"texts":["Visible"],"style":"unknown"}}"#,
            #"{"text":{"texts":["Visible"],"style":42}}"#
        ]
        for body in blankBodies {
            let invalid = #"{"id":"contract-fixture-block","kind":"block","# + String(body.dropFirst())
            reject(body) { try validate(decodeBook(String(invalid))) }
        }
        reject("invisible title") { try validate(decodeBook(validBlock, title: "\u{200F} ")) }
        reject("invalid stable ID") { try validate(decodeBook(validBlock, id: "INVALID")) }

        let nestedAnswer = validBlock + #",{"id":"contract-fixture-answer","kind":"chapter","role":"answer","revealFor":"contract-fixture-block","title":"Answer","contents":[{"id":"contract-fixture-inner","kind":"chapter","title":"Inner","contents":[{"id":"contract-fixture-inner-block","kind":"block","text":{"texts":["Hidden"]}}]}]}"#
        reject("nested chapter inside answer") { try validate(decodeBook(nestedAnswer)) }
        let flatAnswer = validBlock + #",{"id":"contract-fixture-answer","kind":"chapter","role":"answer","revealFor":"contract-fixture-block","title":"Answer","contents":[{"id":"contract-fixture-inner-block","kind":"block","text":{"texts":["Visible in answer"]}}]}"#
        try validate(decodeBook(flatAnswer))

        let correct = Question.Option(id: "contract-a1", text: "Answer", isCorrect: true)
        let wrong = Question.Option(id: "contract-a2", text: "Different answer", isCorrect: false)
        func quiz(_ options: [Question.Option]) -> TestModel {
            TestModel(version: course.tests.version,
                content: [Test(id: "contract-test", name: "Test", category: .rules, topic: .alphabet, level: nil, questions: [
                    Question(id: "contract-question", context: nil, prompt: [
                        ContentModel(role: nil, id: "contract-prompt", kind: .block, title: nil,
                            text: .init(title: nil, texts: ["Question"], footer: nil),
                            list: nil, vTable: nil, hTable: nil, rule: nil, contents: nil)
                    ], explanation: nil, options: options)])])
        }
        try validate(book, tests: quiz([correct, wrong]))
        for display in ["Answer", " Answer ", "An\u{200C}swer", " \u{200F} "] {
            let choice = Question.Option(id: "contract-a2", text: display, isCorrect: false)
            reject("ambiguous or invisible option " + display) {
                try validate(book, tests: quiz([correct, choice]))
            }
        }

        let wordVersion = course.dictionary.version
        func words(_ extra: String) throws -> DictionaryModel {
            let json = """
            {"version":"\(wordVersion)","content":[{"id":"contract-word","tatar":"белем","oldTatar":"علم"\(extra)}]}
            """
            return try JSONDecoder().decode(DictionaryModel.self, from: Data(json.utf8))
        }
        try validate(book, dictionary: words(#","readingTt":"гыйлем","ru":["знание"],"explanationTt":"Белем""#))
        for extra in [#","ru":42"#, #","ru":[] "#, #","ru":[""]"#,
                      #","readingTt":42"#, #","readingTt":" "#, #","explanationTt":[] "#,
                      " ,\"explanationTt\":\"\""] {
            reject("malformed optional dictionary field " + extra) {
                try validate(book, dictionary: words(extra))
            }
        }
        print("PASS: strict content parity, valid footer, explicit flat answer, unambiguous options")
    }

    static func incrementPatch(_ version: String) -> String {
        let components = version.split(separator: ".").map { Int($0)! }
        return "\(components[0]).\(components[1]).\(components[2] + 1)"
    }

    private static func replacement(_ file: Manifest.File, version: String, data: Data) -> Manifest.File {
        let hash = CourseArchive.checksum(data)
        let path = file.path == "\(file.name.rawValue).json" ? file.path : "content/\(file.name.rawValue)/\(hash).json"
        return Manifest.File(name: file.name, path: path, version: version, sha256: hash)
    }

    private actor FetchTrace {
        var requests: [String] = []
        func append(_ path: String) -> Int { requests.append(path); return requests.count }
    }

    private actor FetchGate {
        private var entered = false
        private var release: CheckedContinuation<Void, Never>?
        private var ready: CheckedContinuation<Void, Never>?

        func pause() async {
            await withCheckedContinuation { continuation in
                release = continuation
                entered = true
                ready?.resume()
                ready = nil
            }
        }

        func waitUntilEntered() async {
            guard !entered else { return }
            await withCheckedContinuation { ready = $0 }
        }

        func resume() {
            release?.resume()
            release = nil
        }
    }

    static func checkLoaderUpdates(_ archive: CourseArchive, directory: URL) async throws {
        let base = archive.manifest
        let course = try archive.validated()
        func newLoader(_ name: String) -> CourseLoader {
            CourseLoader(source: .prod, directory: directory.appendingPathComponent(name))
        }
        func nextTests(_ count: Int) throws -> (manifest: Manifest, bytes: Data) {
            var packageVersion = base.version
            var testVersion = course.tests.version
            for _ in 0..<count {
                packageVersion = incrementPatch(packageVersion)
                testVersion = incrementPatch(testVersion)
            }
            let bytes = try JSONEncoder().encode(TestModel(version: testVersion, content: course.tests.content))
            let files = base.files.map { file in
                file.name == .test ? replacement(file, version: testVersion, data: bytes) : file
            }
            return (Manifest(schemaVersion: 1, version: packageVersion, files: files), bytes)
        }
        let older = try nextTests(1)
        let newer = try nextTests(2)

        // A transient missing/unreadable cache may become readable without
        // restarting the loader or needing network access.
        let cache = newLoader("cache-recovery")
        let initiallyMissing = await cache.cachedCourse()
        precondition(initiallyMissing == nil)
        _ = try cache.store.install(archive)
        let recovered = await cache.cachedCourse()
        precondition(recovered?.manifest == base)

        // The archive must remain uninstalled if persistence itself fails.
        let brokenPath = directory.appendingPathComponent("not-a-directory")
        try Data([0]).write(to: brokenPath)
        let broken = CourseLoader(source: .prod, directory: brokenPath)
        do {
            _ = try await broken.update { path in
                if path == "manifest.json" { return try JSONEncoder().encode(base) }
                return archive.files[path]!
            }
            preconditionFailure("Accepted an unpersistable package")
        } catch CourseError.storage {}
        let failedStore = await broken.cachedCourse()
        precondition(failedStore == nil)

        // Moving branch: first manifest is older, the fetched test bytes are
        // already from the newer manifest. Exactly one bounded retry succeeds.
        // Start with a cached base so unchanged book/dictionary are not fetched.
        let moving = newLoader("moving-branch")
        _ = try moving.store.install(archive)
        let olderPath = older.manifest.file(.test)!.path
        let newerPath = newer.manifest.file(.test)!.path
        let requests = FetchTrace()
        let refreshed = try await moving.update { path in
            let count = await requests.append(path)
            if path == "manifest.json" {
                return try JSONEncoder().encode(count == 1 ? older.manifest : newer.manifest)
            }
            precondition(path == olderPath || path == newerPath)
            return newer.bytes
        }
        precondition(refreshed.manifest == newer.manifest)
        let recorded = await requests.requests
        precondition(recorded == ["manifest.json", olderPath, "manifest.json", newerPath])
        let refreshedStore = try moving.store.read().validated()
        precondition(refreshedStore.manifest == newer.manifest)

        // Same manifest and bad bytes: allow exactly one cache-bypass retry,
        // then reject persistent corruption without replacing the archive.
        let corrupt = newLoader("stable-corruption")
        _ = try corrupt.store.install(archive)
        let corruptRequests = FetchTrace()
        do {
            _ = try await corrupt.update { path in
                _ = await corruptRequests.append(path)
                if path == "manifest.json" { return try JSONEncoder().encode(older.manifest) }
                return Data("invalid".utf8)
            }
            preconditionFailure("Accepted corrupt data")
        } catch CourseError.invalidDownload {}
        let corruptRecorded = await corruptRequests.requests
        precondition(corruptRecorded == ["manifest.json", olderPath, "manifest.json", olderPath])
        let retained = await corrupt.cachedCourse()
        precondition(retained?.manifest == base)
        let retried = try await corrupt.update { path in
            if path == "manifest.json" { return try JSONEncoder().encode(older.manifest) }
            precondition(path == olderPath)
            return older.bytes
        }
        precondition(retried.manifest == older.manifest)

        // Explicit cancellation during a suspended fetch: even if fetch
        // returns bytes, the cancelled transaction must not publish the data.
        let cancelLoader = newLoader("cancel")
        _ = try cancelLoader.store.install(archive)
        let cancelGate = FetchGate()
        let cancelled = Task {
            try await cancelLoader.update { path in
                if path == "manifest.json" { return try JSONEncoder().encode(older.manifest) }
                precondition(path == olderPath)
                await cancelGate.pause()
                return older.bytes
            }
        }
        await cancelGate.waitUntilEntered()
        await cancelGate.resume()
        do {
            _ = try await cancelled.value
            preconditionFailure("Cancelled update published")
        } catch is CancellationError {}
        let preserved = await cancelLoader.cachedCourse()
        let preservedStore = try cancelLoader.store.read().validated()
        precondition(preserved?.manifest == base && preservedStore.manifest == base)

        // Actor reentrancy: older download begins first; newer transaction
        // commits while older is suspended. The older one cannot overwrite it.
        let overlap = newLoader("overlap")
        _ = try overlap.store.install(archive)
        let overlapGate = FetchGate()
        let slow = Task {
            try await overlap.update { path in
                if path == "manifest.json" { return try JSONEncoder().encode(older.manifest) }
                precondition(path == olderPath)
                await overlapGate.pause()
                return older.bytes
            }
        }
        await overlapGate.waitUntilEntered()
        let winner = try await overlap.update { path in
            if path == "manifest.json" { return try JSONEncoder().encode(newer.manifest) }
            precondition(path == newerPath)
            return newer.bytes
        }
        await overlapGate.resume()
        precondition(winner.manifest == newer.manifest)
        do {
            _ = try await slow.value
            preconditionFailure("Overlapping stale update published")
        } catch CourseError.staleVersion {}
        let final = await overlap.cachedCourse()
        let finalStore = try overlap.store.read().validated()
        precondition(final?.manifest == newer.manifest && finalStore.manifest == newer.manifest)
        // In the opposite completion order the newer coherent transaction
        // must still win; blanket snapshot equality would incorrectly reject it.
        let reversed = newLoader("overlap-newer-last")
        _ = try reversed.store.install(archive)
        let newerGate = FetchGate()
        let delayedNewer = Task {
            try await reversed.update { path in
                if path == "manifest.json" { return try JSONEncoder().encode(newer.manifest) }
                precondition(path == newerPath)
                await newerGate.pause()
                return newer.bytes
            }
        }
        await newerGate.waitUntilEntered()
        let olderFirst = try await reversed.update { path in
            if path == "manifest.json" { return try JSONEncoder().encode(older.manifest) }
            precondition(path == olderPath)
            return older.bytes
        }
        precondition(olderFirst.manifest == older.manifest)
        await newerGate.resume()
        let newerLast = try await delayedNewer.value
        precondition(newerLast.manifest == newer.manifest)
        // Newer package number does not legitimize rolling back a component.
        let rollback = Manifest(schemaVersion: 1, version: incrementPatch(newer.manifest.version), files: base.files)
        do {
            _ = try await reversed.update { path in
                precondition(path == "manifest.json")
                return try JSONEncoder().encode(rollback)
            }
            preconditionFailure("accepted disjoint component rollback")
        } catch CourseError.staleVersion {}
        print("PASS: transient cache, atomic storage failure, bounded branch retry, corruption, cancellation and reentrant update")
    }

    static func checkDeferredSearch(_ course: Course) async throws {
        let store = BookSearchStore()
        let key = BookSearchKey(source: "Dev", sha256: course.manifest.file(.book)!.sha256)
        let window = BookReaderStorage()
        let reader = window.reader(for: key, book: course.book)
        let navigation = reader.index
        precondition(window.reader(for: key, book: course.book) === reader)
        let revisedKey = BookSearchKey(source: "Dev", sha256: key.sha256 + "changed")
        precondition(window.reader(for: revisedKey, book: course.book) !== reader)
        precondition(!navigation.roots.isEmpty && !navigation.nodes.isEmpty)
        let preparedBefore = await store.isPrepared(for: key)
        precondition(!preparedBefore)
        let countBefore = await store.buildCount
        precondition(countBefore == 0)
        let empty = try await store.search("  ", scope: nil, key: key, navigation: navigation)
        let preparedAfterEmpty = await store.isPrepared(for: key)
        precondition(empty.isEmpty && !preparedAfterEmpty)

        let query = BookSearch.visible(navigation.roots[0].title!)
        let expected = try BookSearchIndex(navigation).results(query)
        let hits = try await store.search(query, scope: nil, key: key, navigation: navigation)
        precondition(hits.map(\.id) == expected.map(\.id))
        precondition(hits.first?.excerpt.match == BookSearchExcerpt(expected[0].text, query: query).match)
        let countAfterFirst = await store.buildCount
        precondition(countAfterFirst == 1)
        let scoped = try await store.search(query, scope: navigation.roots[0].id, key: key, navigation: navigation)
        let expectedScoped = try BookSearchIndex(navigation).results(query, scope: navigation.roots[0].id)
        precondition(scoped.map(\.id) == expectedScoped.map(\.id))
        let countAfterScoped = await store.buildCount
        precondition(countAfterScoped == 1) // same book SHA regardless of other package versions

        let otherSource = BookSearchKey(source: "Prod", sha256: key.sha256)
        let cancelled = Task {
            // Enter the actual actor method already cancelled, independent of scheduler speed.
            withUnsafeCurrentTask { $0?.cancel() }
            return try await store.search(query, scope: nil, key: otherSource, navigation: navigation)
        }
        do { _ = try await cancelled.value; preconditionFailure("Cancelled search completed") }
        catch is CancellationError {}
        let countAfterCancel = await store.buildCount
        precondition(countAfterCancel == 1)
        let otherPrepared = await store.isPrepared(for: otherSource)
        precondition(!otherPrepared)
        _ = try await store.search(query, scope: nil, key: otherSource, navigation: navigation)
        let countAfterSource = await store.buildCount
        precondition(countAfterSource == 2)
        let newRevision = BookSearchKey(source: "Prod", sha256: key.sha256 + "changed")
        _ = try await store.search(query, scope: nil, key: newRevision, navigation: navigation)
        let countAfterRevision = await store.buildCount
        precondition(countAfterRevision == 3)
        print("PASS: lightweight navigation ready before search, lazy cancellable index, SHA/source reuse and scoped results")
    }

    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let loader = CourseLoader(source: .prod, directory: tmp)
        let read: @Sendable (String) async throws -> Data = { path in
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
        try await checkDeferredSearch(course)
        checkSyntheticReader()
        checkOrderedQuestionAnswerPresentation()
        try checkReaderUpdates()
        try checkRevealValidation(course)
        try checkStrictContent(course)
        // Snapshot expectations are deliberately opt-in; new content is not a regression.
        if let snapshot = CommandLine.arguments.firstIndex(of: "--book-snapshot"),
           CommandLine.arguments.indices.contains(snapshot + 1) {
            let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[snapshot + 1]))
            checkSnapshotReader(try JSONDecoder().decode(BookModel.self, from: data))
        }
        let saved = try loader.store.read()
        try await checkLoaderUpdates(saved, directory: tmp)
        let cached = try saved.validated()
        precondition(cached.manifest == course.manifest)
        _ = try await loader.update { path in
            precondition(path == "manifest.json")
            return try await read(path)
        }

        precondition(CourseVersion("0.0.10")! > CourseVersion("0.0.9")!)
        precondition(CourseVersion("0.1.0")! > CourseVersion("0.0.999")!)
        for noncanonical in ["01.0.0", "1.0", "1.0.0-beta", "-1.0.0", "1.0.9007199254740992"] {
            precondition(CourseVersion(noncanonical) == nil)
        }

        let old = saved.manifest
        let changed = old.files.map { file in
            file.name == .test ? replacement(file, version: incrementPatch(file.version), data: Data("valid".utf8)) : file
        }
        let next = Manifest(schemaVersion: 1, version: incrementPatch(old.version), files: changed)
        do {
            _ = try await loader.update { path in
                if path == "manifest.json" { return try JSONEncoder().encode(next) }
                precondition(path == next.file(.test)!.path)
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
            file.name == .test ? replacement(file, version: file.version, data: Data("different".utf8)) : file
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
            try Course(manifest: old, book: book, tests: course.tests, dictionary: course.dictionary, library: course.library).validate()
            fatalError("accepted broken link")
        } catch CourseError.invalidContent {}
        // Exercise an actual partial upgrade without relying on fixed course contents.
        let priorTest = old.file(.test)!
        let newTests = TestModel(version: incrementPatch(priorTest.version), content: course.tests.content)
        let testBytes = try JSONEncoder().encode(newTests)
        let newEntries = old.files.map { file in
            file.name == .test ? replacement(file, version: newTests.version, data: testBytes) : file
        }
        let upgraded = Manifest(schemaVersion: 1, version: incrementPatch(old.version), files: newEntries)
        let upgradedCourse = try await loader.update { path in
            if path == "manifest.json" { return try JSONEncoder().encode(upgraded) }
            precondition(path == upgraded.file(.test)!.path)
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
