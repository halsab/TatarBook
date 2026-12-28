import Foundation

@main
struct LibraryReadingRegression {
    private static func paragraph(_ id: String, _ arabic: String, _ reading: String) -> LibraryParagraph {
        LibraryParagraph(original: ContentModel(role: nil, id: id, kind: .block, title: nil,
            text: .init(title: nil, texts: [arabic], footer: nil, style: "arabic"),
            list: nil, vTable: nil, hTable: nil, rule: nil, contents: nil), readingTt: reading)
    }

    static func main() throws {
        let p1 = paragraph("p1", "بسم الله", "Бисмилла")
        let p2 = paragraph("p2", "قارا تاقتاغه يازو", "Кара тактага язу")
        let p3 = paragraph("p3", "آول", "Авыл")
        let titled = LibraryWork(id: "work-a", title: "Исем", author: "Автор", kind: .prose, level: .beginner,
            sections: [LibrarySection(id: "s1", title: "Беренче", paragraphs: [p1], sections: [
                LibrarySection(id: "s2", title: "Икенче", paragraphs: [p2], sections: nil)
            ]), LibrarySection(id: "s3", title: "Өченче", paragraphs: [p3], sections: nil)])
        let flat = LibraryWork(id: "work-b", title: "Исем 2", author: "Автор", kind: .poem, level: .advanced,
            sections: [LibrarySection(id: "s4", title: nil, paragraphs: [paragraph("p4", "بىر", "Бер")], sections: nil)])
        let layout = LibraryWorkLayout(titled)
        precondition(layout.paragraphs.map(\.id) == ["p1", "p2", "p3"])
        precondition(layout.outline.map(\.id) == ["s1", "s3"] && layout.outline.first?.children.map(\.id) == ["s2"])
        precondition(layout.firstParagraph(in: "s1") == "p1" && layout.firstParagraph(in: "s2") == "p2" && layout.firstParagraph(in: "s3") == "p3")
        precondition(layout.sectionID(for: "p2") == "s2" && LibraryWorkLayout(flat).outline.isEmpty)
        precondition(layout.rows.map(\.id) == ["s1", "p1", "s2", "p2", "s3", "p3"])
        precondition(layout.restored(nil)?.rowID == "s1" && layout.restored(nil)?.paragraphID == "p1")
        precondition(layout.progress(layout.restored(nil)) == 0)
        precondition(LibraryWorkLayout(flat).rows.map(\.id) == ["p4"])
        let heading = layout.position(in: "s2")!
        precondition(heading.paragraphID == "p2" && heading.headingID == "s2" && heading.rowID == "s2")
        let headingViewport = LibraryViewport(top: 100, maxTop: 500, visibleHeight: 300)
        let headingAddress = headingViewport.address(in: ["s2": .init(top: 100, height: 20, revision: 1, leadingParagraphID: "p2"),
                                                         "p2": .init(top: 130, height: 120, revision: 1)], revision: 1)!
        precondition(headingAddress.paragraphID == "p2" && headingAddress.headingID == "s2")
        precondition(layout.progress(headingAddress) == layout.progress(heading))

        let before = LibraryParagraphExtent(top: 120, height: 80, revision: 1)
        let originalViewport = LibraryViewport(top: 140, maxTop: 500, visibleHeight: 300)
        let anchor = originalViewport.address(in: ["p1": .init(top: 0, height: 100, revision: 1), "p2": before,
                                                   "stale": .init(top: 1, height: 900, revision: 0)], revision: 1)!
        precondition(anchor.paragraphID == "p2" && abs(anchor.fraction - 0.35) < 0.0001 && !anchor.atEnd)
        let reflowed = LibraryParagraphExtent(top: 240, height: 160, revision: 2)
        let changedTop = originalViewport.target(anchor, extent: reflowed)
        precondition(abs(changedTop - 288) < 0.0001)
        let reflowedViewport = LibraryViewport(top: changedTop, maxTop: 800, visibleHeight: 280)
        let recovered = reflowedViewport.address(in: ["p2": reflowed], revision: 2)!
        precondition(recovered.paragraphID == anchor.paragraphID && abs(recovered.fraction - anchor.fraction) < 0.0001)
        precondition(abs(layout.progress(recovered) - layout.progress(anchor)) < 0.0001)
        // A prefetched offscreen lazy row is not a visible reading address.
        precondition(originalViewport.address(in: ["p3": .init(top: 1000, height: 50, revision: 1)], revision: 1) == nil)
        // Missing/stale layout revisions never replace the persisted source ID.
        precondition(originalViewport.address(in: ["p2": before], revision: 2) == nil)
        precondition(layout.progress(LibraryReadingPosition(paragraphID: "p2", fraction: 0.5, atEnd: true)) == 1)
        precondition(layout.restored(LibraryReadingPosition(paragraphID: "removed"))?.paragraphID == "p1")
        precondition(layout.restored(LibraryReadingPosition(paragraphID: "p1", fraction: 999))?.fraction == 1)
        precondition(layout.restored(LibraryReadingPosition(paragraphID: "p1", fraction: -.infinity))?.fraction == 0)

        let suite = "library.reading.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var preferences = LibraryReadingPreferences()
        preferences.setTextSize(500)
        precondition(preferences.textSize == LibraryReadingPreferences.maximumSize)
        preferences.setTextSize(1)
        precondition(preferences.textSize == LibraryReadingPreferences.minimumSize)
        preferences.script = .cyrillic
        LibraryReadingState.persist(source: "Dev", workID: titled.id, position: anchor, progress: layout.progress(anchor), preferences: preferences, defaults: defaults)
        LibraryReadingState.persist(source: "Dev", workID: flat.id, position: LibraryReadingPosition(paragraphID: "p4", atEnd: true), progress: 1, preferences: preferences, defaults: defaults)
        let restored = LibraryReadingState.load(source: "Dev", defaults: defaults)
        precondition(restored.lastWorkID == flat.id && restored.position(for: titled) == anchor && restored.progress(for: titled.id) == layout.progress(anchor) && restored.progress(for: flat.id) == 1)
        precondition(restored.preferences == preferences)
        precondition(LibraryReadingState.load(source: "Prod", defaults: defaults).lastWorkID == nil)
        print("PASS: stable source anchor through reflow; script-independent progress, nested real TOC, clamped reader preferences, per-work/source persistence")

        if CommandLine.arguments.count > 1 {
            let root = URL(fileURLWithPath: CommandLine.arguments[1])
            let file = root.appendingPathComponent("library.json")
            if FileManager.default.fileExists(atPath: file.path) {
                let library = try JSONDecoder().decode(LibraryModel.self, from: Data(contentsOf: file))
                var ids = Set<String>()
                for descriptor in library.works {
                    let payload = try JSONDecoder().decode(LibraryWorkPayload.self, from: Data(contentsOf: root.appendingPathComponent(descriptor.path)))
                    precondition(payload.id == descriptor.id && payload.version == descriptor.version)
                    let work = LibraryWork(id: descriptor.id, title: descriptor.title, author: descriptor.author,
                                           kind: descriptor.kind, level: descriptor.level, sections: payload.sections, links: payload.links)
                    let sequence = LibraryWorkLayout(work)
                    precondition(!sequence.paragraphs.isEmpty)
                    for block in sequence.paragraphs {
                        precondition(ids.insert(block.id).inserted && !block.arabic.isEmpty && !block.readingTt.isEmpty)
                    }
                    let first = sequence.restored(nil)!
                    precondition(first.paragraphID == sequence.paragraphs[0].id && sequence.progress(first) == 0)
                    let last = sequence.paragraphs.last!
                    precondition(sequence.progress(LibraryReadingPosition(paragraphID: last.id, fraction: 1)) == 1)
                    func verify(_ entries: [LibraryWorkLayout.OutlineEntry]) {
                        for entry in entries {
                            precondition(sequence.firstParagraph(in: entry.id) == entry.firstParagraphID && sequence.paragraphs.contains { $0.id == entry.firstParagraphID })
                            verify(entry.children)
                        }
                    }
                    verify(sequence.outline)
                }
                print("PASS: actual library \(library.version), \(library.works.count) works, \(ids.count) aligned paragraphs; source-order reader layout")
            }
        }
    }
}
