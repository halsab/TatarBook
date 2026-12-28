import SwiftUI

private struct BlockFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

struct ContentsView: View {
    @Environment(BookViewModel.self) private var reader: BookViewModel
    @Environment(AppManager.self) private var app: AppManager
    @Environment(\.scenePhase) private var phase
    let place: ReadingPlace
    let query: String?
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var frames: [String: CGRect] = [:]
    @State private var top: CGFloat = 0
    @State private var restored = false
    @State private var moved = false
    @State private var visited = false
    @State private var detailDestination: ReaderDetailDestination?
    @State private var practiceReturnOffset: CGFloat?
    @Namespace private var space

    private var searchTarget: BookFieldAnchor? {
        guard place.reveal == nil, let block = place.block else { return nil }
        return reader.index.matchAnchor(block, query: query)
    }

    var body: some View {
        if let page = reader.index.nodes[place.chapter] {
            ScrollView {
                VStack(spacing: 16) {
                    BookTitle(text: page.title ?? "", hasLeadingAction: reader.index.reveal(at: page.id) != nil)
                        .modifier(BookSearchPulse(query: place.block == nil && place.reveal == nil ? query : nil))
                        .overlay(alignment: .leading) {
                            if let item = reader.index.reveal(at: page.id) {
                                RevealButton(item: item, anchor: page.id) {
                                    openReveal(item)
                                }
                            }
                        }
                    ForEach(reader.index.children(of: page.id)) { item in
                        Group {
                            if item.kind == .chapter {
                                NavigationLinkView(node: item)
                            } else {
                                BookBlock(item: item, reveal: openReveal)
                                    .modifier(BookSearchPulse(query: place.block == item.id && place.reveal == nil ? query : nil))
                            }
                        }
                        .background {
                            GeometryReader { geo in
                                Color.clear.preference(key: BlockFrames.self,
                                    value: [item.id: geo.frame(in: .named(space))])
                            }
                        }
                    }
                    if page.inSequence, let course = app.course, course.book.version == reader.bookVersion {
                        let tests = course.tests(linkedTo: page.id)
                        if !tests.isEmpty {
                            LessonPracticeSection(tests: tests, start: startPractice)
                        }
                    }
                }
                .padding()
                .coordinateSpace(name: space)
                .environment(\.bookFieldTarget, searchTarget)
                .environment(\.bookFieldCoordinate, space)
                .environment(\.inlineWordPresentation,
                    InlineWordPresentation(index: reader.index.inlineWords,
                                           color: app.tint == .monochrome ? .blue : app.tintColor))
                .environment(\.openURL, OpenURLAction { openWordURL($0) })
            }
            .modifier(LessonToolbar(chapter: page))
            .scrollPosition($scroll)
            .onPreferenceChange(BlockFrames.self) { values in
                frames = values
                guard searchTarget == nil, !restored, let id = place.viewportAnchor, let rect = values[id], rect.height > 0 else { return }
                restored = true
                scroll.scrollTo(y: place.offset(in: rect))
            }
            .onPreferenceChange(BookFieldFrame.self) { rect in
                guard !restored, let rect, rect.height > 0 else { return }
                restored = true
                moved = true
                scroll.scrollTo(y: max(0, rect.minY - 8))
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, geometry.contentOffset.y + geometry.contentInsets.top)
            } action: { _, offset in
                top = offset
            }
            .onScrollPhaseChange { _, next in
                if next == .interacting { moved = true }
                if next == .idle, moved {
                    save()
                    moved = false
                }
            }
            .onChange(of: phase) { _, value in
                if value != .active, moved { save() }
            }
            .onAppear {
                #if DEBUG
                AppDebugLog.event("reader", "page appeared; return=\(visited) linkedSearch=\(query != nil)")
                #endif
                let returning = visited
                if !visited {
                    visited = true
                    if let id = place.reveal, let anchor = reader.index.revealAnchors[id],
                       let item = reader.index.reveal(at: anchor), item.id == id {
                        detailDestination = .reveal(RevealDestination(item: item, block: place.revealBlock, query: query))
                    }
                }
                // Returning from another page records the current viewport, not
                // the old navigation entry point or the page just left.
                if let offset = practiceReturnOffset {
                    practiceReturnOffset = nil
                    scroll.scrollTo(y: offset)
                } else {
                    save(useViewport: returning)
                }
            }
            .onDisappear {
                if moved { save(); moved = false }
            }
            .sheet(item: $detailDestination) { destination in
                switch destination {
                case let .reveal(reveal):
                    BookRevealSheet(item: reveal.item, block: reveal.block, query: reveal.query)
                case let .word(lookup):
                    WordLookupSheet(words: lookup.words)
                }
            }
        }
    }

    private func startPractice(_ test: Test) {
        guard reader.path.last == .page(place, query: query) else { return }
        save(useViewport: true)
        practiceReturnOffset = top
        moved = false
        // A value snapshot uses the same game as the catalogue and is not
        // replaced by a later data refresh. Popping leaves the lesson mounted.
        #if DEBUG
        AppDebugLog.event("reader", "linked learning test opened; questions=\(test.questions.count)")
        #endif
        reader.path.append(.practice(test))
    }

    private func openReveal(_ item: BookIndex.RevealItem) {
        #if DEBUG
        AppDebugLog.event("reader", "reveal opened")
        #endif
        detailDestination = .reveal(RevealDestination(item: item, block: nil, query: nil))
    }

    private func openWordURL(_ url: URL) -> OpenURLAction.Result {
        // Other links retain the OS behavior; malformed internal routes never
        // open a browser. Resolve locally only from the installed snapshot.
        guard url.scheme == InlineWordReference.scheme else { return .systemAction }
        guard detailDestination == nil,
              let reference = reader.index.inlineWords.reference(for: url),
              reader.index.parents[reference.blockID]?.last == place.chapter,
              let course = app.course, course.book.version == reader.bookVersion,
              let words = course.words(for: reference)
        else { return .discarded }
        #if DEBUG
        AppDebugLog.event("reader", "inline dictionary lookup opened; matches=\(words.count)")
        #endif
        detailDestination = .word(WordLookupDestination(reference: reference, words: words))
        return .handled
    }

    private func save(useViewport: Bool = false) {
        guard reader.path.last == .page(place, query: query) || reader.path.isEmpty else { return }
        guard !reader.index.children(of: place.chapter).isEmpty else { return }
        guard (moved || useViewport), !frames.isEmpty else {
            if place.viewportAnchor != nil || reader.index.children(of: place.chapter).contains(where: { $0.kind == .block }) {
                reader.remember(place)
            }
            return
        }
        if let visible = reader.index.visiblePlace(chapter: place.chapter, top: top, frames: frames) {
            reader.remember(visible)
        }
    }
}

private struct LessonPracticeSection: View {
    let tests: [Test]
    let start: (Test) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Күнегүләр")
                .font(.headline)
            ForEach(tests) { test in
                Button { start(test) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "checklist")
                        TestSelectionRowView(test: test)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.forward")
                            .font(.caption.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .multilineTextAlignment(.leading)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("lesson.practice." + test.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct BookBlock: View {
    @Environment(BookViewModel.self) private var reader: BookViewModel
    let item: ContentModel
    var suppressedHeading: String? = nil
    var reveal: ((BookIndex.RevealItem) -> Void)? = nil

    var body: some View {
        let helper = reveal == nil ? nil : reader.index.reveal(at: item.id)
        let saved = reader.saved.contains(item.id)
        let label = saved ? "Кыстыргычны бетерергә" : "Кыстыргыч өстәргә"
        let symbol = saved ? "bookmark.fill" : "bookmark"
        let visibleHeading = item.heading.map { BookSearch.visible($0) != suppressedHeading } ?? false
        ContentView(content: item, suppressedHeading: suppressedHeading)
            .environment(\.bookFieldNode, item.id)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 4)
            .padding(.top, (saved || helper != nil) && !visibleHeading ? 44 : 4)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
            .contextMenu {
                Button {
                    reader.toggle(item.id)
                } label: { Label(label, systemImage: symbol) }
            }
            .overlay(alignment: .topLeading) {
                if let reveal, let helper {
                    RevealButton(item: helper, anchor: item.id) { reveal(helper) }
                }
            }
            .overlay(alignment: .topTrailing) {
                if saved {
                    Button { reader.toggle(item.id) } label: {
                        Image(systemName: "bookmark.fill")
                            .foregroundStyle(.tint)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .topTrailing)))
                }
            }
            .animation(AppMotion.change, value: saved)
    }
}

private struct RevealButton: View {
    let item: BookIndex.RevealItem
    let anchor: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "lightbulb")
                .foregroundStyle(.tint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.kind.label)
        .accessibilityIdentifier("reveal." + anchor)
    }
}

private struct LessonToolbar: ViewModifier {
    @Environment(BookViewModel.self) private var reader: BookViewModel
    let chapter: ContentModel

    func body(content: Content) -> some View {
        if chapter.inSequence {
            // A navigation toolbar's bottomBar is hosted at the same edge as TabView.
            // A local safe-area bar instead sits above the tab bar and gives the
            // scroll view real bottom clearance, including the last line of a lesson.
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content
                    .safeAreaBar(edge: .bottom, spacing: 0) {
                        controls.buttonStyle(.glass)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .bottom)
            } else {
                legacyBar(content)
            }
            #else
            legacyBar(content)
            #endif
        } else {
            content
        }
    }

    private func legacyBar(_ content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            controls
                .buttonStyle(.bordered)
                .background(.ultraThinMaterial)
        }
    }

    private var controls: some View {
        HStack {
            previousButton
            Spacer(minLength: 8)
            nextButton
        }
        .font(.callout.weight(.semibold))
        .controlSize(.regular)
        .padding(.horizontal)
        .padding(.vertical, 4)
    }

    private var previousButton: some View {
        let previous = reader.index.neighbor(chapter.id, step: -1)
        return Button {
            reader.step(from: chapter.id, step: -1)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.backward")
                Text("Артка")
            }
            .frame(minHeight: 24)
        }
        .buttonBorderShape(.capsule)
        .disabled(previous == nil)
        .accessibilityLabel("Алдагы дәрес")
        .accessibilityIdentifier("lesson.previous")
    }

    private var nextButton: some View {
        let next = reader.index.neighbor(chapter.id, step: 1)
        return Button {
            reader.step(from: chapter.id, step: 1)
        } label: {
            HStack(spacing: 6) {
                Text("Алга")
                Image(systemName: "chevron.forward")
            }
            .frame(minHeight: 24)
        }
        .buttonBorderShape(.capsule)
        .disabled(next == nil)
        .accessibilityLabel("Киләсе дәрес")
        .accessibilityIdentifier("lesson.next")
    }
}

private enum ReaderDetailDestination: Identifiable {
    case reveal(RevealDestination)
    case word(WordLookupDestination)

    var id: String {
        switch self {
        case let .reveal(value): return "reveal:" + value.id
        case let .word(value): return value.id.absoluteString
        }
    }
}

private struct RevealDestination: Identifiable {
    let item: BookIndex.RevealItem
    let block: String?
    let query: String?

    var id: String { item.id }
}

private struct BookRevealSheet: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var selectedDetent: PresentationDetent = .fraction(1.0 / 3.0)
    let item: BookIndex.RevealItem
    let block: String?
    let query: String?

    var body: some View {
        if horizontalSizeClass == .compact || verticalSizeClass == .compact {
            navigation(alwaysScroll: true)
                .presentationDetents([.fraction(1.0 / 3.0), .large], selection: $selectedDetent)
                .presentationDragIndicator(.visible)
                .presentationContentInteraction(.scrolls)
        } else {
            // Keep the system's fitted presentation for a regular-width form.
            navigation(alwaysScroll: false)
                .presentationSizing(.form.fitted(horizontal: false, vertical: true))
        }
    }

    private func navigation(alwaysScroll: Bool) -> some View {
        NavigationStack {
            RevealDetail(item: item, block: block, query: query, alwaysScroll: alwaysScroll)
                .navigationTitle(item.heading)
                .navigationBarTitleDisplayMode(.inline)
                .modifier(BookNavigationBackground())
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { BookSheetCloseButton() }
                }
        }
    }

}

private struct RevealDetail: View {
    @Environment(BookViewModel.self) private var reader: BookViewModel
    let item: BookIndex.RevealItem
    let block: String?
    let query: String?
    var alwaysScroll = false
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var targetRestored = false
    @Namespace private var space

    private var searchTarget: BookFieldAnchor? {
        reader.index.matchAnchor(block ?? item.id, query: query)
    }

    var body: some View {
        if let node = reader.index.nodes[item.id] {
            if alwaysScroll {
                scrollContent(node)
            } else {
                ViewThatFits(in: .vertical) {
                    blocksContent(node).fixedSize(horizontal: false, vertical: true)
                    scrollContent(node)
                }
            }
        }
    }

    private func scrollContent(_ node: ContentModel) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                blocksContent(node)
                    .coordinateSpace(name: space)
                    .environment(\.bookFieldCoordinate, space)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition($scroll)
            .onPreferenceChange(BookFieldFrame.self) { rect in
                guard !targetRestored, let rect, rect.height > 0 else { return }
                targetRestored = true
                scroll.scrollTo(y: max(0, rect.minY - 8))
            }
            .task(id: block) {
                guard searchTarget == nil, let block else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                proxy.scrollTo(block, anchor: .top)
            }
        }
    }

    private func blocksContent(_ node: ContentModel) -> some View {
        VStack(spacing: 16) {
            let blocks = node.kind == .chapter ? node.contents ?? [] : [node]
            ForEach(blocks) { block in
                BookBlock(item: block, suppressedHeading: block.id == blocks.first?.id ? node.revealBodyHeadingToSuppress : nil)
                    .modifier(BookSearchPulse(query: self.block == block.id || (self.block == nil && node.kind == .block) ? query : nil))
                    .environment(\.bookFieldTarget, searchTarget)
            }
        }
        .padding()
        .environment(\.plainAnswerLists, item.kind == .answer)
    }
}
