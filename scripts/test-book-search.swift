import Foundation

@main
struct BookSearchRegression {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: root.appendingPathComponent("manifest.json")))
        try manifest.validate()
        let book = try JSONDecoder().decode(BookModel.self, from: Data(contentsOf: root.appendingPathComponent(manifest.file(.book)!.path)))
        let fresh = ContinuousClock.now
        let navigation = BookIndex(book)
        print("BOOK navigation nodes=\(navigation.nodes.count) roots=\(navigation.roots.count) duration=\(ContinuousClock.now - fresh)")
        precondition(!navigation.roots.isEmpty && !navigation.nodes.isEmpty)
        let key = BookSearchKey(source: "Dev", sha256: manifest.file(.book)!.sha256)
        let query = BookSearch.visible(navigation.roots[0].title!)
        let store = BookSearchStore()
        let initialCount = await store.buildCount
        precondition(initialCount == 0)
        let blank = try await store.search("  ", scope: nil, key: key, navigation: navigation)
        precondition(blank.isEmpty)
        let afterBlank = await store.isPrepared(for: key)
        precondition(!afterBlank)
        let started = ContinuousClock.now
        let hits = try await store.search(query, scope: nil, key: key, navigation: navigation)
        print("BOOK first search hits=\(hits.count) duration=\(ContinuousClock.now - started)")
        let expected = try BookSearchIndex(navigation).results(query)
        precondition(!expected.isEmpty && hits.map(\.id) == expected.map(\.id))
        let first = await store.buildCount
        precondition(first == 1)
        let warm = ContinuousClock.now
        let scoped = try await store.search(query, scope: navigation.roots[0].id, key: key, navigation: navigation)
        print("BOOK cached scoped search hits=\(scoped.count) duration=\(ContinuousClock.now - warm)")
        let expectedScoped = try BookSearchIndex(navigation).results(query, scope: navigation.roots[0].id)
        precondition(scoped.map(\.id) == expectedScoped.map(\.id))
        let same = await store.buildCount
        precondition(same == 1)
        let otherSource = BookSearchKey(source: "Prod", sha256: key.sha256)
        let abandoned = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await store.search(query, scope: nil, key: otherSource, navigation: navigation)
        }
        do { _ = try await abandoned.value; preconditionFailure("Cancelled actor search succeeded") }
        catch is CancellationError {}
        let cancelledCount = await store.buildCount
        precondition(cancelledCount == 1)
        _ = try await store.search(query, scope: nil, key: otherSource, navigation: navigation)
        let newSourceCount = await store.buildCount
        precondition(newSourceCount == 2)
        let revision = BookSearchKey(source: "Prod", sha256: key.sha256 + "changed")
        _ = try await store.search(query, scope: nil, key: revision, navigation: navigation)
        let revisionCount = await store.buildCount
        precondition(revisionCount == 3)

        // Verbatim fixture: independent of the platform Markdown parser.
        let json = """
        {"version":"0.0.1","links":[],"content":[
          {"id":"l1","kind":"chapter","role":"reading","title":"Уку","contents":[
            {"id":"q1","kind":"block","text":{"texts":["⁧عِلْم⁩"] ,"style":"arabic"}},
            {"id":"a1","kind":"block","reveal":"translation","revealFor":"q1","text":{"title":"Укылышы","texts":["Гыйлем"]}},
            {"id":"q2","kind":"block","text":{"texts":["Җавап"]}}
          ]},
          {"id":"l2","kind":"chapter","role":"practice","title":"Гыйлем","contents":[{"id":"q3","kind":"block","text":{"texts":["Гыйлем"]}}]}
        ]}
        """
        let fixture = BookIndex(try JSONDecoder().decode(BookModel.self, from: Data(json.utf8)))
        let search = try BookSearchIndex(fixture)
        precondition((try! search.results("Гыйлем")).map(\.id) == ["l2", "a1", "q3"])
        precondition((try! search.results("Гыйлем", scope: "l1")).map(\.id) == ["a1"])
        precondition((try! search.results("علم")).first?.anchor == BookFieldAnchor(node: "q1", field: .textParagraph(0)))
        precondition((try! search.results("\u{0650}")).first?.id == "q1")
        precondition((try! search.results("\u{200F}")).isEmpty)
        precondition(fixture.place("a1")?.reveal == "a1")
        precondition(fixture.matchAnchor("a1", query: "Укылышы")?.field == .chapterTitle)
        precondition(fixture.path("a1").contains("Уку"))
        let syntheticKey = BookSearchKey(source: "Dev", sha256: "synthetic")
        let arabic = try await store.search("علم", scope: "l1", key: syntheticKey, navigation: fixture)
        precondition(arabic.first?.anchor == BookFieldAnchor(node: "q1", field: .textParagraph(0)))
        precondition(arabic.first?.excerpt.match == "عِلْم")
        precondition(arabic.first?.excerpt.before == "\u{2067}" && arabic.first?.excerpt.after == "\u{2069}")
        let reveals = try await store.search("Гыйлем", scope: "l1", key: syntheticKey, navigation: fixture)
        precondition(reveals.first?.reveal == .translation && reveals.first?.title == nil)
        precondition(reveals.first?.anchor == BookFieldAnchor(node: "a1", field: .textParagraph(0)))
        let bookmarks = try await store.bookmarks(["a1", "missing"], navigation: fixture)
        precondition(bookmarks["a1"]?.excerpt == "Гыйлем" && bookmarks["missing"] == nil)
        print("PASS: actual book navigation and deferred actor search, cancellation, SHA/source reuse, exact verbatim ranking, scope, reveal, anchors and Unicode excerpts (Linux; native Markdown not exercised)")
    }
}
