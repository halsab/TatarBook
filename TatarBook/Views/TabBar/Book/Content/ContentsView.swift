import SwiftUI

private struct BlockFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

struct ContentsView: View {
    @EnvironmentObject private var reader: BookViewModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let place: ReadingPlace
    let query: String?
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var frames: [String: CGRect] = [:]
    @State private var top: CGFloat = 0
    @State private var restored = false
    @State private var moved = false
    @State private var visited = false
    @State private var revealDestination: RevealDestination?
    @Namespace private var space

    var body: some View {
        if let page = reader.index.nodes[place.chapter] {
            ScrollView {
                VStack(spacing: 16) {
                    BookTitle(text: page.title ?? "", hasLeadingAction: !reader.index.reveals(at: page.id).isEmpty)
                        .modifier(BookSearchPulse(query: place.block == nil && place.reveal == nil ? query : nil))
                        .overlay(alignment: .leading) {
                            if !reader.index.reveals(at: page.id).isEmpty {
                                RevealButton(items: reader.index.reveals(at: page.id), anchor: page.id) {
                                    openReveal(at: page.id)
                                }
                            }
                        }
                    ForEach(reader.index.children(of: page.id)) { item in
                        if item.kind == .chapter {
                            NavigationLinkView(node: item)
                        } else {
                            BookBlock(item: item, reveal: {
                                openReveal(at: item.id)
                            })
                                .modifier(BookSearchPulse(query: place.block == item.id && place.reveal == nil ? query : nil))
                                .background {
                                    GeometryReader { geo in
                                        Color.clear.preference(key: BlockFrames.self,
                                            value: [item.id: geo.frame(in: .named(space))])
                                    }
                                }
                        }
                    }
                }
                .padding()
                .coordinateSpace(name: space)
            }
            .modifier(LessonToolbar(chapter: page))
            .scrollPosition($scroll)
            .onPreferenceChange(BlockFrames.self) { values in
                frames = values
                guard !restored, let id = place.block, let rect = values[id], rect.height > 0 else { return }
                restored = true
                scroll.scrollTo(y: place.offset(in: rect))
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, geometry.contentOffset.y + geometry.contentInsets.top)
            } action: { _, offset in
                top = offset
            }
            .onScrollPhaseChange { _, next in
                if next == .interacting { moved = true }
                if next == .idle { save() }
            }
            .onChange(of: phase) { _, value in
                if value != .active { save() }
            }
            .onAppear {
                if !visited {
                    visited = true
                    if let id = place.reveal, let anchor = reader.index.revealAnchors[id] {
                        revealDestination = RevealDestination(id: anchor, selection: id, block: place.revealBlock)
                    }
                }
                save()
            }
            .onDisappear { save() }
            .sheet(item: $revealDestination) { destination in
                BookRevealSheet(destination: destination, items: reader.index.reveals(at: destination.id),
                                searchQuery: destination.selection != nil ? query : nil,
                                compact: horizontalSizeClass == .compact || verticalSizeClass == .compact)
            }
        }
    }

    private func openReveal(at anchor: String) {
        revealDestination = RevealDestination(id: anchor, selection: nil, block: nil)
    }

    private func save() {
        guard reader.path.last == .page(place, query: query) || reader.path.isEmpty else { return }
        guard reader.index.children(of: place.chapter).contains(where: { $0.kind == .block }) else { return }
        guard moved, !frames.isEmpty else { reader.remember(place); return }
        if let visible = reader.index.visiblePlace(chapter: place.chapter, top: top, frames: frames) {
            reader.remember(visible)
        }
    }
}

private struct BookBlock: View {
    @EnvironmentObject private var reader: BookViewModel
    let item: ContentModel
    var navigationHeading: String? = nil
    var reveal: (() -> Void)? = nil

    var body: some View {
        let helpers = reveal == nil ? [] : reader.index.reveals(at: item.id)
        let saved = reader.saved.contains(item.id)
        let label = saved ? "Кыстыргычны бетерергә" : "Кыстыргыч өстәргә"
        let symbol = saved ? "bookmark.fill" : "bookmark"
        let visibleHeading = item.heading != nil && item.heading != navigationHeading
        ContentView(title: item.blockLabel, content: item, navigationHeading: navigationHeading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 4)
            .padding(.top, (saved || !helpers.isEmpty) && !visibleHeading ? 44 : 4)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
            .contextMenu {
                Button {
                    reader.toggle(item.id)
                } label: { Label(label, systemImage: symbol) }
            }
            .accessibilityAction(named: Text(label)) { reader.toggle(item.id) }
            .overlay(alignment: .topLeading) {
                if let reveal, !helpers.isEmpty {
                    RevealButton(items: helpers, anchor: item.id, action: reveal)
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
    let items: [BookIndex.RevealItem]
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
        .accessibilityLabel(items.count == 1 ? items[0].kind.label : "Ярдәм")
        .accessibilityIdentifier("reveal." + anchor)
    }
}

private struct LessonToolbar: ViewModifier {
    @EnvironmentObject private var reader: BookViewModel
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
            if let previous { reader.open(previous.id) }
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
            if let next { reader.open(next.id) }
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

private struct RevealDestination: Identifiable {
    let id: String
    let selection: String?
    let block: String?
}

private struct BookRevealSheet: View {
    @Environment(\.dismiss) private var dismiss
    let destination: RevealDestination
    let items: [BookIndex.RevealItem]
    let searchQuery: String?
    let compact: Bool
    @State private var path: [String]

    init(destination: RevealDestination, items: [BookIndex.RevealItem], searchQuery: String?, compact: Bool) {
        self.destination = destination
        self.items = items
        self.searchQuery = searchQuery
        self.compact = compact
        _path = State(initialValue: items.count > 1 ? destination.selection.map { [$0] } ?? [] : [])
    }

    var body: some View {
        if compact {
            navigation
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        } else {
            navigation
                .presentationSizing(.form.fitted(horizontal: false, vertical: true))
        }
    }

    private var navigation: some View {
        NavigationStack(path: $path) {
            Group {
                if items.count == 1, let item = items.first {
                    detail(item)
                } else {
                    menuContent
                        .navigationTitle("Ярдәм")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { closeButton }
                }
            }
            .navigationDestination(for: String.self) { id in
                if let item = items.first(where: { $0.id == id }) {
                    detail(item)
                }
            }
        }
    }

    @ViewBuilder
    private var menuContent: some View {
        if compact {
            ScrollView { menuRows }
                .scrollBounceBehavior(.basedOnSize)
        } else {
            ViewThatFits(in: .vertical) {
                menuRows.fixedSize(horizontal: false, vertical: true)
                ScrollView { menuRows }
            }
        }
    }

    private var menuRows: some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                NavigationLink(value: item.id) {
                    HStack {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.heading).foregroundStyle(.primary)
                                if item.title != nil {
                                    Text(item.typeLabel).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } icon: {
                            Image(systemName: item.kind.symbol).foregroundStyle(.tint)
                        }
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if item.id != items.last?.id { Divider() }
            }
        }
        .padding(.horizontal)
    }

    @ToolbarContentBuilder
    private var closeButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Ябарга", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
        }
    }

    private func detail(_ item: BookIndex.RevealItem) -> some View {
        RevealDetail(item: item, block: item.id == destination.selection ? destination.block : nil,
                     query: item.id == destination.selection ? searchQuery : nil, compact: compact)
            .navigationTitle(item.heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { closeButton }
    }
}

private struct RevealDetail: View {
    @EnvironmentObject private var reader: BookViewModel
    let item: BookIndex.RevealItem
    let block: String?
    let query: String?
    let compact: Bool

    var body: some View {
        if let node = reader.index.nodes[item.id] {
            // On compact screens the system detent owns the height. A scroll
            // view keeps even very short content at the top and retains the
            // same search anchor while the user expands or collapses the sheet.
            if compact {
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
            ScrollView { blocksContent(node) }
                .scrollBounceBehavior(.basedOnSize)
                .task {
                    if let block {
                        await Task.yield()
                        proxy.scrollTo(block, anchor: .top)
                    }
                }
        }
    }

    private func blocksContent(_ node: ContentModel) -> some View {
        VStack(spacing: 16) {
            let blocks = node.kind == .chapter ? node.contents ?? [] : [node]
            ForEach(blocks) { block in
                BookBlock(item: block, navigationHeading: block.id == blocks.first?.id ? item.heading : nil)
                    .modifier(BookSearchPulse(query: self.block == block.id || (self.block == nil && node.kind == .block) ? query : nil))
                    .id(block.id)
            }
        }
        .padding()
    }
}
