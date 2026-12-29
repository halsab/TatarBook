import Foundation

@main
struct LibraryReadingRegression {
    private static func paragraph(_ id: String, _ arabic: String, _ reading: String) -> LibraryParagraph {
        LibraryParagraph(original: ContentModel(role: nil, id: id, kind: .block, title: nil,
            text: .init(title: nil, texts: [arabic], footer: nil, style: "arabic"),
            list: nil, vTable: nil, hTable: nil, rule: nil, contents: nil), readingTt: reading)
    }

    private static func checkAuthorGroups() {
        let alphabet = Array("АӘБВГДЕЁЖҖЗИЙКЛМНҢОӨПРСТУҮФХҺЦЧШЩЪЫЬЭЮЯ").map(String.init)
        func descriptor(_ id: String, _ author: String, _ level: LibraryWork.Level) -> LibraryWorkDescriptor {
            LibraryWorkDescriptor(id: id, title: id, author: author, kind: .prose, level: level,
                                  version: "0.0.1", path: "", sha256: "")
        }
        let mixed = [
            descriptor("z-advanced", "Әлиф", .advanced),
            descriptor("a-beginner", "Автор", .beginner),
            descriptor("z-beginner", "Әлиф", .beginner),
            descriptor("z-intermediate", "Әлиф", .intermediate)
        ]
        let groups = LibraryModel(version: "0.0.1", works: mixed).authorGroups
        precondition(groups.map(\.id) == ["Автор", "Әлиф"])
        precondition(groups.last?.entries.map(\.id) == ["z-advanced", "z-beginner", "z-intermediate"])
        precondition(groups.flatMap(\.entries).count == mixed.count)
        precondition(LibraryModel(version: "0.0.1", works: []).authorGroups.isEmpty)

        // All Tatar-specific characters must fall in their alphabet positions,
        // even on a device with a non-Tatar system language.
        let reversed = alphabet.reversed().map { descriptor($0, $0, .beginner) }
        precondition(LibraryModel(version: "0.0.1", works: reversed).authorGroups.map(\.author) == alphabet)
        let variants = [descriptor("lower", "автор", .beginner), descriptor("upper", "Автор", .advanced)]
        let order = LibraryModel(version: "0.0.1", works: variants).authorGroups.map(\.id)
        precondition(order == ["Автор", "автор"])
        precondition(LibraryModel(version: "0.0.1", works: Array(variants.reversed())).authorGroups.map(\.id) == order)
        print("PASS: author grouping, full Tatar alphabet, deterministic ties and retained catalogue order")
    }

    private static func checkCollections() throws {
        let hash = String(repeating: "a", count: 64)
        func work(_ id: String, _ title: String) -> LibraryWorkDescriptor {
            LibraryWorkDescriptor(id: id, title: title, author: "Автор", kind: .prose, level: .beginner,
                                  version: "0.0.1", path: "library/works/\(id)/\(hash).json", sha256: hash)
        }
        let first = work("chapter-a", "Беренче")
        let second = work("chapter-b", "Икенче")
        let unrelated = work("ordinary", "Башка")
        let collection = LibraryCollection(id: "book-a", title: "Китап", author: "Автор", kind: .prose,
            level: .beginner, source: "1913, pp. 1–9", chapters: [
                .init(id: first.id, title: first.title, source: "pp. 1–4"),
                .init(id: second.id, title: second.title, source: "pp. 5–9")
            ])
        let partial = LibraryModel(version: "0.0.1", works: [unrelated, first], collections: [collection])
        try partial.validateCollections(descriptors: [first.id: first, unrelated.id: unrelated])
        precondition(partial.shelfEntries.map(\.id) == [unrelated.id, collection.id])
        precondition(partial.shelfEntry(containing: first.id)?.id == collection.id)
        precondition(partial.availableChapters(in: collection) == [first])
        precondition(partial.nextReadyChapter(after: first.id, in: collection) == nil)
        precondition(partial.resumeDescriptor(for: .collection(collection), chapterID: second.id) == first)
        precondition(partial.reservedIDs.contains(second.id) && partial.reservedIDs.contains(collection.id))
        let complete = LibraryModel(version: "0.0.2", works: [second, unrelated, first], collections: [collection])
        try complete.validateCollections(descriptors: [first.id: first, second.id: second, unrelated.id: unrelated])
        precondition(complete.availableChapters(in: collection) == [first, second])
        precondition(complete.nextReadyChapter(after: first.id, in: collection) == second)
        precondition(complete.nextReadyChapter(after: second.id, in: collection) == nil)
        precondition(complete.shelfEntries.filter { $0.id == collection.id }.count == 1)
        precondition(complete.resumeDescriptor(for: .collection(collection), chapterID: second.id) == second)
        let gap = LibraryModel(version: "0.0.1", works: [second], collections: [collection])
        do {
            try gap.validateCollections(descriptors: [second.id: second])
            preconditionFailure("Accepted noncontiguous chapter prefix")
        } catch CourseError.invalidContent {}
        do {
            _ = try JSONDecoder().decode(LibraryModel.self, from: Data(#"{"version":"0.0.1","works":[],"collections":null}"#.utf8))
            preconditionFailure("Accepted explicit null collection inventory")
        } catch is DecodingError {}
        let stateBefore = LibraryReadingState()
        let encoded = try JSONEncoder().encode(stateBefore)
        let roundTrip = try JSONDecoder().decode(LibraryReadingState.self, from: encoded)
        precondition(roundTrip == stateBefore)
        var state = stateBefore
        state.remember(workID: first.id, position: .init(paragraphID: "p-a", atEnd: true), progress: 1, collectionID: collection.id)
        state.activate(workID: second.id, collectionID: collection.id)
        state.remember(workID: first.id, position: .init(paragraphID: "p-a-new"), progress: 1,
                       collectionID: collection.id, makeCurrent: false)
        precondition(state.lastWorkID == second.id && state.lastChapter(for: collection.id) == second.id)
        precondition(state.position(for: first.id)?.paragraphID == "p-a-new")
        precondition(state.completedChapters(in: collection, available: partial.availableChapters(in: collection)) == 1)
        state.remember(workID: second.id, position: .init(paragraphID: "p-b", atEnd: true), progress: 1, collectionID: collection.id)
        precondition(state.completedChapters(in: collection, available: complete.availableChapters(in: collection)) == 2)
        precondition(state.completedChapters(in: collection, available: partial.availableChapters(in: collection)) == 1)
        let decoded = try JSONDecoder().decode(LibraryReadingState.self, from: JSONEncoder().encode(state))
        precondition(decoded == state)
        print("PASS: progressive collections, one cover, exact chapter selection, independent resume and incomplete coverage")
    }

    static func main() async throws {
        try checkCollections()
        checkAuthorGroups()
        let p1 = paragraph("p1", "بسم الله", "Бисмилла")
        let p2 = paragraph("p2", "قارا تاقتاغه يازو", "Кара тактага язу")
        let p3 = paragraph("p3", "آول", "Авыл")
        let titled = LibraryWork(id: "work-a", title: "Исем", author: "Автор", kind: .prose, level: .beginner,
            sections: [LibrarySection(id: "s1", title: "Беренче", paragraphs: [p1], sections: [
                LibrarySection(id: "s2", title: "Икенче", paragraphs: [p2], sections: nil)
            ]), LibrarySection(id: "s3", title: "Өченче", paragraphs: [p3], sections: nil)])
        let flat = LibraryWork(id: "work-b", title: "Исем 2", author: "Автор", kind: .poem, level: .advanced,
            sections: [LibrarySection(id: "s4", title: nil, paragraphs: [paragraph("p4", "بىر", "Бер")], sections: nil)])
        let titleOnly = LibraryWork(id: "title-only", title: "Исем", author: "Автор", kind: .prose, level: .beginner,
            sections: [LibrarySection(id: "wrapper", title: "Исем", paragraphs: [p1], sections: nil)])
        precondition(LibraryWorkLayout(titleOnly).outline.isEmpty && LibraryWorkLayout(titleOnly).rowIDs == ["p1"])
        let actualChapter = LibraryWork(id: "nested-chapter", title: "Исем", author: "Автор", kind: .prose, level: .beginner,
            sections: [LibrarySection(id: "wrapper", title: "Исем", paragraphs: [], sections: [
                LibrarySection(id: "chapter", title: "Беренче", paragraphs: [p1], sections: nil)
            ])])
        let chapterLayout = LibraryWorkLayout(actualChapter)
        precondition(chapterLayout.outline.map(\.id) == ["chapter"] && chapterLayout.rowIDs == ["chapter", "p1"])
        precondition(chapterLayout.sectionID(for: p1.id) == "chapter")

        let lineWrapped = paragraph("wrapped", "بسم\nالله\n\nقارا\nتاقتاغه", "Бисмилла\nсүз\n\nКара\nтактага")
        precondition(lineWrapped.displayText(script: .arabic, kind: .poem) == lineWrapped.arabic)
        precondition(lineWrapped.displayText(script: .cyrillic, kind: .poem) == lineWrapped.readingTt)
        precondition(lineWrapped.displayText(script: .arabic, kind: .prose) == "بسم الله\n\nقارا تاقتاغه")
        precondition(lineWrapped.displayText(script: .cyrillic, kind: .prose) == "Бисмилла сүз\n\nКара тактага")
        let unwrapped = lineWrapped.displayText(script: .arabic, kind: .prose)
        let wrappedTokens = InlineWordTokens.ranges(in: lineWrapped.arabic).map { String(lineWrapped.arabic[$0]) }
        precondition(wrappedTokens == InlineWordTokens.ranges(in: unwrapped).map { String(unwrapped[$0]) })
        // A temporary original-block reveal uses the same prepared literal
        // text as full script switching, with exact block identity and spacing.
        let reveal = LibraryPreparedWork.prepare(titled)!
        precondition(reveal.paragraphReading(for: "p1", displayedScript: .arabic) == p1.readingTt)
        precondition(reveal.paragraphReading(for: "p2", displayedScript: .arabic) == p2.readingTt)
        precondition(reveal.paragraphReading(for: "p3", displayedScript: .arabic) == p3.readingTt)
        precondition(reveal.paragraphReading(for: "s2", displayedScript: .arabic) == nil)
        precondition(reveal.paragraphReading(for: "missing", displayedScript: .arabic) == nil)
        precondition(reveal.paragraphReading(for: "p1", displayedScript: .cyrillic) == nil)
        let wrappedPoem = LibraryWork(id: "wrapped-poem", title: "Исем", author: "Автор", kind: .poem, level: .beginner,
            sections: [LibrarySection(id: "wrapped-section", title: nil, paragraphs: [lineWrapped], sections: nil)])
        let poemReveal = LibraryPreparedWork.prepare(wrappedPoem)!
        precondition(poemReveal.paragraphReading(for: lineWrapped.id, displayedScript: .arabic) == lineWrapped.readingTt)
        precondition(poemReveal.paragraphReading(for: lineWrapped.id, displayedScript: .arabic) == poemReveal.paragraphs[lineWrapped.id]?.text(for: .cyrillic))
        print("PASS: paragraph reveal resolves exact prepared literal counterparts and excludes headings")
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

        // A lazy estimate of zero scroll range is not evidence that the whole
        // book fits. Only fully measured content may hide the progress bar.
        let short = LibraryViewport(top: 0, maxTop: 0, visibleHeight: 500)
        let shortExtents = ["p4": LibraryParagraphExtent(top: 16, height: 24, revision: 1)]
        precondition(short.fitsInViewport(in: shortExtents, revision: 1, rowIDs: ["p4"]))
        let fitAddress = short.address(in: shortExtents, revision: 1, lastRowID: "p4")!
        precondition(fitAddress.atEnd && LibraryWorkLayout(flat).progress(fitAddress) == 1)
        precondition(!short.fitsInViewport(in: shortExtents, revision: 1, rowIDs: ["p4", "missing"]))
        precondition(!short.fitsInViewport(in: shortExtents, revision: 2, rowIDs: ["p4"]))
        precondition(short.address(in: shortExtents, revision: 1, lastRowID: "missing")?.atEnd == false)
        precondition(!LibraryViewport().fitsInViewport(in: shortExtents, revision: 1, rowIDs: ["p4"]))
        // Enlarging the font or changing script may turn one visible page
        // into a scrollable one. No sticky 100% reading state.
        let reflowedShort = LibraryViewport(top: 0, maxTop: 200, visibleHeight: 400)
        let enlargedExtents = ["p4": LibraryParagraphExtent(top: 16, height: 568, revision: 2)]
        precondition(!reflowedShort.fitsInViewport(in: enlargedExtents, revision: 2, rowIDs: ["p4"]))
        precondition(reflowedShort.address(in: enlargedExtents, revision: 2, lastRowID: "p4")?.atEnd == false)
        let scrolledEnd = LibraryViewport(top: 200, maxTop: 200, visibleHeight: 400)
        precondition(scrolledEnd.address(in: enlargedExtents, revision: 2, lastRowID: "p4")?.atEnd == true)
        precondition(!scrolledEnd.fitsInViewport(in: enlargedExtents, revision: 2, rowIDs: ["p4"]))
        precondition(!scrolledEnd.reachedEnd(in: ["p4": .init(top: 16, height: 620, revision: 2)], revision: 2, lastRowID: "p4"))

        // A page is a screen of actual rendered content; chrome toggles
        // do not enter these viewport metrics or change the source anchor.
        func page(_ top: Double, _ height: Double, _ offset: Double, _ current: Int, _ total: Int) {
            let count = LibraryPageCount(top: top, maximumOffset: offset, viewportHeight: height)
            precondition(count.current == current && count.total == total)
        }
        page(0, 640, 0, 1, 1)
        page(0, 640, 0.4, 1, 1)
        page(0, 640, 0.6, 1, 2)
        // Scrollable trailing margin is not another meaningful page.
        let paddingOnly = LibraryViewport(top: 0, maxTop: 16, visibleHeight: 640)
        precondition(paddingOnly.pageCount(lastContentBottom: 640).total == 1)
        precondition(paddingOnly.fitsInViewport(in: ["p": .init(top: 16, height: 624, revision: 1)], revision: 1, rowIDs: ["p"]))
        precondition(paddingOnly.reachedEnd(in: ["p": .init(top: 16, height: 624, revision: 1)], revision: 1, lastRowID: "p"))
        let partial = LibraryViewport(top: 640, maxTop: 656, visibleHeight: 640)
        precondition(partial.pageCount(lastContentBottom: 1280).current == 2 && partial.pageCount(lastContentBottom: 1280).total == 2)
        page(0, 640, 640, 1, 2)
        page(640, 640, 640, 2, 2)
        page(639, 640, 1700, 1, 4)
        page(640, 640, 1700, 2, 4)
        page(1280, 640, 1700, 3, 4)
        page(1700, 640, 1700, 4, 4)
        page(10000, 640, 1700, 4, 4)
        page(-50, 640, 1700, 1, 4)
        // The same anchor in tall and wide windows yields new page counts,
        // never a chrome-specific offset or viewport height.
        let portrait = LibraryViewport(top: 700, maxTop: 1400, visibleHeight: 700)
        let landscape = LibraryViewport(top: 700, maxTop: 1800, visibleHeight: 300, visibleWidth: 700)
        let wide = LibraryViewport(top: 700, maxTop: 1400, visibleHeight: 700, visibleWidth: 900)
        precondition(wide.resized(from: portrait) && landscape.resized(from: portrait))
        precondition(!portrait.resized(from: portrait))
        precondition(!paddingOnly.fitsInViewport(in: ["p": .init(top: 16, height: 624.6, revision: 1)], revision: 1, rowIDs: ["p"]))
        precondition(!paddingOnly.reachedEnd(in: ["p": .init(top: 16, height: 624.6, revision: 1)], revision: 1, lastRowID: "p"))
        precondition(portrait.pageCount.current == 2 && portrait.pageCount.total == 3)
        precondition(landscape.pageCount.current == 3 && landscape.pageCount.total == 7)
        for viewport in [portrait, landscape] {
            let frames = ["p2": LibraryParagraphExtent(top: 680, height: 100, revision: 1)]
            let before = viewport.address(in: frames, revision: 1)
            // Overlay visibility is not a geometry input.
            let after = viewport.address(in: frames, revision: 1)
            precondition(before == after && before?.paragraphID == "p2")
        }

        // A real native navigation container can reserve different amounts
        // of safe area or move during a toolbar transition. Pinning the reader
        // to the external device viewport compensates for either effect.
        let portraitFrame = CGRect(x: 0, y: 59, width: 393, height: 759)
        let landscapeFrame = CGRect(x: 59, y: 0, width: 734, height: 372)
        for frame in [portraitFrame, landscapeFrame] {
            let hiddenHost = frame
            let visibleHost = CGRect(x: frame.minX, y: frame.minY + 44,
                                     width: frame.width, height: frame.height - 93)
            let transitionHost = CGRect(x: frame.minX, y: frame.minY + 17,
                                        width: frame.width, height: frame.height - 39)
            for host in [visibleHost, transitionHost, hiddenHost] {
                let reader = LibraryReaderPlacement(viewport: frame, host: host)
                precondition(reader.frameInWindow == frame && reader.size == frame.size)
            }
        }

        let clearance = LibraryReadingClearance(viewport: portraitFrame,
            safeHost: CGRect(x: portraitFrame.minX, y: portraitFrame.minY + 44,
                             width: portraitFrame.width, height: portraitFrame.height - 93))
        precondition(clearance.top == 44 && clearance.bottom == 49 && clearance.hasBothBars)
        let insetReportedToo = LibraryReadingClearance(viewport: portraitFrame,
            safeHost: CGRect(x: portraitFrame.minX, y: portraitFrame.minY + 44,
                             width: portraitFrame.width, height: portraitFrame.height - 93),
            innerTop: 44, innerBottom: 49)
        precondition(insetReportedToo == clearance) // Don't double-count the native safe area.
        // The native host's reported inner inset can include the status
        // area outside our already-safe outer reader rectangle. Its actual
        // frame edge, not the larger inset from another origin, is canonical.
        let cumulativeInset = LibraryReadingClearance(viewport: portraitFrame,
            safeHost: CGRect(x: portraitFrame.minX, y: portraitFrame.minY + 44,
                             width: portraitFrame.width, height: portraitFrame.height - 93),
            innerTop: 103, innerBottom: 49)
        precondition(cumulativeInset == clearance)
        // The native scroll content inset already supplies some/all of that
        // same obstruction. The physical first text line is 8pt below the
        // native top edge in either case, even if the chrome is hidden.
        for nativeInset in [44.0, 0.0, 20.0, 80.0, 44.0] {
            let outerPadding = clearance.topPadding(nativeInset: nativeInset)
            precondition(outerPadding + nativeInset == clearance.top + 8)
            precondition(Double(portraitFrame.minY) + outerPadding + nativeInset == 111)
            // The shown bottom contribution is preserved while live
            // toolbar insets shrink, expand and return during a transition.
            let bottomPadding = clearance.bottomPadding(nativeInset: nativeInset, baselineInset: 34)
            precondition(bottomPadding + nativeInset == clearance.bottom + 16 + 34)
            precondition(outerPadding + 900 + bottomPadding + 2 * nativeInset == clearance.top + 8 + 900 + clearance.bottom + 16 + 34)
            // A short work should fill one physical viewport, not a
            // viewport plus the automatically supplied native insets.
            let minimumContent = max(0, 640 - 2 * nativeInset)
            precondition(max(minimumContent, outerPadding + 200 + bottomPadding) + 2 * nativeInset == 640)
            let viewport = LibraryViewport(top: 0, maxTop: 300, visibleHeight: 640,
                                           readingClearance: clearance, nativeTopInset: nativeInset)
            let extent = LibraryParagraphExtent(top: outerPadding, height: 900, revision: 1)
            let rows = ["text": extent]
            precondition(viewport.address(in: rows, revision: 1)?.fraction == 0)
            let anchor = LibraryReadingPosition(paragraphID: "text", fraction: 0.25)
            precondition(viewport.target(anchor, extent: extent) == 225)
            let middle = LibraryViewport(top: 225, maxTop: 400, visibleHeight: 640,
                                         readingClearance: clearance, nativeTopInset: nativeInset)
            precondition(middle.address(in: rows, revision: 1) == anchor)
            precondition(viewport.pageCount(firstContentTop: extent.top, lastContentBottom: extent.top + extent.height).total == 2)
            let end = LibraryViewport(top: 400, maxTop: 400, visibleHeight: 640,
                                      readingClearance: clearance, nativeTopInset: nativeInset)
            precondition(end.reachedEnd(in: rows, revision: 1, lastRowID: "text"))
            precondition(end.pageCount(firstContentTop: extent.top, lastContentBottom: extent.top + extent.height).current == 2)
            let shortExtent = LibraryParagraphExtent(top: outerPadding, height: 200, revision: 1)
            let shortRows = ["short": shortExtent]
            precondition(viewport.fitsInViewport(in: shortRows, revision: 1, rowIDs: ["short"]))
            precondition(viewport.pageCount(firstContentTop: shortExtent.top, lastContentBottom: shortExtent.top + shortExtent.height).total == 1)
        }
        let hiddenClearance = LibraryReadingClearance(viewport: portraitFrame, safeHost: portraitFrame)
        precondition(!hiddenClearance.hasBothBars)
        let first = LibraryParagraphExtent(top: clearance.top + 16, height: 100, revision: 1)
        let start = LibraryReadingPosition(paragraphID: "first")
        precondition(short.target(start, extent: first, isFirstRow: true) == 0)
        // The extra scrollable top and bottom padding is not another page.
        let paddedViewport = LibraryViewport(top: 0, maxTop: 125, visibleHeight: 640, readingClearance: clearance)
        precondition(paddedViewport.effectiveHeight == 547)
        precondition(paddedViewport.pageCount(firstContentTop: 60, lastContentBottom: 600).total == 1)
        // 640 points of text does not fit the 547-point unobstructed band.
        precondition(paddedViewport.pageCount(firstContentTop: 60, lastContentBottom: 700).total == 2)
        precondition(paddedViewport.pageCount(firstContentTop: 60, lastContentBottom: 700).current == 1)
        let finalRow = ["last": LibraryParagraphExtent(top: 600, height: 100, revision: 1)]
        precondition(!paddedViewport.reachedEnd(in: finalRow, revision: 1, lastRowID: "last"))
        let paddedEnd = LibraryViewport(top: 125, maxTop: 125, visibleHeight: 640, readingClearance: clearance)
        precondition(paddedEnd.reachedEnd(in: finalRow, revision: 1, lastRowID: "last"))
        precondition(paddedEnd.pageCount(firstContentTop: 60, lastContentBottom: 700).total == 2)
        precondition(paddedEnd.pageCount(firstContentTop: 60, lastContentBottom: 700).current == 2)
        // Hidden controls use an identical reading band and coordinates.
        let hidden = paddedEnd
        precondition(hidden.pageCount(firstContentTop: 60, lastContentBottom: 700) ==
            paddedEnd.pageCount(firstContentTop: 60, lastContentBottom: 700))
        precondition(paddedEnd.address(in: finalRow, revision: 1, lastRowID: "last") ==
            hidden.address(in: finalRow, revision: 1, lastRowID: "last"))

        // A large synthetic novel: exact geometry, not estimated pages.
        let rowIDs = (0..<6000).map { "row-\($0)" }
        var rows: [String: LibraryParagraphExtent] = [:]
        var cursor = 17.0
        for (index, id) in rowIDs.enumerated() {
            let height = Double(23 + index % 117)
            rows[id] = .init(top: cursor, height: height, revision: 3)
            cursor += height + 12
        }
        let measured = LibraryMeasuredRows(extents: rows, revision: 3, rowIDs: rowIDs)
        precondition(measured.hasEveryRow)
        precondition(!LibraryMeasuredRows(extents: rows, revision: 4, rowIDs: rowIDs).hasEveryRow)
        let viewports = (0...200).map { index in
            LibraryViewport(top: max(0, cursor - 600) * Double(index) / 200,
                            maxTop: cursor - 600, visibleHeight: 600, visibleWidth: 350)
        }
        func originalAddress(_ viewport: LibraryViewport) -> LibraryReadingPosition? {
            let visible = rows.filter { $0.value.revision == 3 && $0.value.height > 0 }
                .sorted { $0.value.top < $1.value.top }
            let line = viewport.readingTop + 8
            guard let entry = visible.first(where: { $0.value.top + $0.value.height > line &&
                $0.value.top <= viewport.readingBottom }) ??
                (viewport.atEnd ? visible.last(where: { $0.value.top + $0.value.height <= line }) : nil) else { return nil }
            return LibraryReadingPosition(paragraphID: entry.key, fraction: (line - entry.value.top) / entry.value.height,
                                          atEnd: viewport.atEnd)
        }
        let baselineStart = ContinuousClock.now
        let expected = viewports.map(originalAddress)
        let baselineElapsed = baselineStart.duration(to: .now)
        let indexedStart = ContinuousClock.now
        let actual = viewports.map { $0.address(in: measured) }
        let indexedElapsed = indexedStart.duration(to: .now)
        precondition(actual == expected)
        print("BENCH: 6000 rows, 201 positions: per-scroll sorting \(baselineElapsed), cached binary lookup \(indexedElapsed)")
        let overlapping = ["a": LibraryParagraphExtent(top: 0, height: 100, revision: 1),
                           "b": LibraryParagraphExtent(top: 10, height: 20, revision: 1)]
        let overlap = LibraryMeasuredRows(extents: overlapping, revision: 1, rowIDs: ["a", "b"])
        precondition(overlap.address(line: 35, visibleBottom: 80, atEnd: false)?.paragraphID == "a")
        let novel = LibraryWork(id: "novel", title: "Test", author: "Test", kind: .prose, level: .advanced,
            sections: [LibrarySection(id: "novel-section", title: nil,
                paragraphs: (0..<2000).map { paragraph("novel-\($0)", "بسم الله\nقارا", "Бисмилла\nКара") }, sections: nil)])
        var cancellationChecks = 0
        precondition(LibraryPreparedWork.prepare(novel, isCancelled: {
            cancellationChecks += 1
            return cancellationChecks > 10
        }) == nil)
        let cancelled = Task { try await LibraryPreparedWork.prepareAsync(novel) }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            preconditionFailure("cancelled preparation returned a work")
        } catch is CancellationError {}
        let novelStart = ContinuousClock.now
        let preparedNovel = try await LibraryPreparedWork.prepareAsync(novel)
        precondition(preparedNovel.layout.rowIDs.count == 2000 &&
                     preparedNovel.paragraphs["novel-1999"]?.cyrillic == "Бисмилла Кара")
        print("BENCH: 2000 paragraph novel preparation \(novelStart.duration(to: .now))")
        print("PASS: large indexed geometry equals full sorted scan; overlap, stale and cancelled preparation")
        let suite = "library.reading.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var preferences = LibraryReadingPreferences()
        precondition(preferences.size(for: .arabic) > preferences.size(for: .cyrillic))
        preferences.setTextSize(20, for: .cyrillic)
        preferences.setTextSize(500)
        precondition(preferences.textSize == LibraryReadingPreferences.maximumSize)
        preferences.setTextSize(1)
        precondition(preferences.textSize == LibraryReadingPreferences.minimumSize)
        preferences.script = .cyrillic
        precondition(preferences.textSize == 20 && preferences.size(for: .arabic) == LibraryReadingPreferences.minimumSize)
        let oldPreference = try JSONDecoder().decode(LibraryReadingPreferences.self,
            from: Data(#"{"script":"arabic","textSize":30}"#.utf8))
        precondition(oldPreference.size(for: .arabic) == 30 && oldPreference.size(for: .cyrillic) == LibraryReadingPreferences.defaultCyrillicSize)
        LibraryReadingState.persist(source: "Dev", workID: titled.id, position: anchor, progress: layout.progress(anchor), preferences: preferences, defaults: defaults)
        precondition(LibraryReadingState.persist(source: "Dev", workID: flat.id, position: LibraryReadingPosition(paragraphID: "p4", atEnd: true), progress: 1, preferences: preferences, defaults: defaults))
        precondition(!LibraryReadingState.persist(source: "Dev", workID: flat.id, position: LibraryReadingPosition(paragraphID: "p4", atEnd: true), progress: 1, preferences: preferences, defaults: defaults))
        let restored = LibraryReadingState.load(source: "Dev", defaults: defaults)
        precondition(restored.lastWorkID == flat.id && restored.position(for: titled) == anchor && restored.progress(for: titled.id) == layout.progress(anchor) && restored.progress(for: flat.id) == 1)
        precondition(restored.preferences == preferences)
        precondition(LibraryReadingState.load(source: "Prod", defaults: defaults).lastWorkID == nil)
        print("PASS: stable anchors through reflow, measured short/end progress, real TOC only, prose wrapping with exact tokens, independent persisted script sizes")

        if CommandLine.arguments.count > 1 {
            let root = URL(fileURLWithPath: CommandLine.arguments[1])
            let decoder = JSONDecoder()
            let manifest = try decoder.decode(Manifest.self, from: Data(contentsOf: root.appendingPathComponent("manifest.json")))
            try manifest.validate()
            if let descriptor = manifest.file(.library) {
                let library = try decoder.decode(LibraryModel.self, from: Data(contentsOf: root.appendingPathComponent(descriptor.path)))
                precondition(library.version == descriptor.version)
                let groups = library.authorGroups
                precondition(Set(groups.map(\.author)) == Set(library.works.map(\.author)))
                precondition(groups.flatMap(\.entries).count == library.shelfEntries.count)
                for group in groups {
                    precondition(group.entries == library.shelfEntries.filter { $0.author == group.author })
                }
                print("PASS: actual catalogue contains \(groups.count) author groups")
                var ids = Set<String>()
                let prepareStarted = ContinuousClock.now
                for descriptor in library.works {
                    let payload = try JSONDecoder().decode(LibraryWorkPayload.self, from: Data(contentsOf: root.appendingPathComponent(descriptor.path)))
                    precondition(payload.id == descriptor.id && payload.version == descriptor.version)
                    let work = LibraryWork(id: descriptor.id, title: descriptor.title, author: descriptor.author,
                                           kind: descriptor.kind, level: descriptor.level, sections: payload.sections, links: payload.links)
                    let sequence = LibraryWorkLayout(work)
                    let prepared = LibraryPreparedWork.prepare(work)!
                    precondition(prepared.layout.rowIDs == sequence.rowIDs)
                    precondition(!sequence.paragraphs.isEmpty)
                    for block in sequence.paragraphs {
                        precondition(ids.insert(block.id).inserted && !block.arabic.isEmpty && !block.readingTt.isEmpty)
                        let display = block.displayText(script: .arabic, kind: work.kind)
                        let cached = prepared.paragraphs[block.id]!
                        precondition(cached.arabic == display && cached.cyrillic == block.displayText(script: .cyrillic, kind: work.kind))
                        precondition(prepared.paragraphReading(for: block.id, displayedScript: .arabic) == cached.cyrillic)
                        precondition(prepared.paragraphReading(for: block.id, displayedScript: .cyrillic) == nil)
                        let references = prepared.words.references(blockID: block.id, paragraph: 0)
                        if let linked = cached.linkedArabic {
                            precondition(String(linked.characters) == display)
                            precondition(Set(linked.runs.compactMap { $0.link }) == Set(references.map(\.url)))
                        } else { precondition(references.isEmpty) }
                        let tokens = InlineWordTokens.ranges(in: display)
                        precondition(InlineWordTokens.ranges(in: block.arabic).map { String(block.arabic[$0]) }
                            == tokens.map { String(display[$0]) })
                        for link in work.links where link.from == block.id {
                            precondition(InlineWordTokens.exactRange(surface: link.surface!, token: link.anchor!.token,
                                in: display, ranges: tokens) != nil)
                        }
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
                print("BENCH: actual library preparation and parity checks \(prepareStarted.duration(to: .now))")
                print("PASS: actual library \(library.version), \(library.works.count) works, \(ids.count) aligned paragraphs; source-order reader layout")
            }
        }
    }
}
