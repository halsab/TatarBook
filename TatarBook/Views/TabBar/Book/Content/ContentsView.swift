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
    let place: ReadingPlace
    let highlight: Bool
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var frames: [String: CGRect] = [:]
    @State private var top: CGFloat = 0
    @State private var restored = false
    @State private var moved = false
    @State private var flash = false
    @State private var visited = false
    @State private var revealDestination: RevealDestination?
    @State private var readerHeight: CGFloat = 0
    @Namespace private var space

    var body: some View {
        if let page = reader.index.nodes[place.chapter] {
            ScrollView {
                VStack(spacing: 16) {
                    BookTitle(text: page.title ?? "", hasLeadingAction: !reader.index.reveals(at: page.id).isEmpty)
                        .background(highlightColor(page.id), in: RoundedRectangle(cornerRadius: 12))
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
                                .background(highlightColor(item.id), in: RoundedRectangle(cornerRadius: 10))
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
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { readerHeight = $0 }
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
                    flash = highlight
                    if let id = place.reveal, let anchor = reader.index.revealAnchors[id] {
                        revealDestination = RevealDestination(id: anchor, selection: id, block: place.revealBlock)
                    }
                }
                save()
            }
            .onDisappear { save() }
            .sheet(item: $revealDestination) { destination in
                BookRevealSheet(destination: destination, items: reader.index.reveals(at: destination.id),
                                readerHeight: readerHeight)
            }
            .task(id: flash) {
                guard flash else { return }
                try? await Task.sleep(for: .milliseconds(1650))
                withAnimation(.easeOut(duration: 0.25)) { flash = false }
            }
        }
    }

    private func openReveal(at anchor: String) {
        revealDestination = RevealDestination(id: anchor, selection: nil, block: nil)
    }

    private func highlightColor(_ id: String) -> Color {
        flash && id == (place.block ?? place.chapter) ? .yellow.opacity(0.26) : .clear
    }

    private func save() {
        guard reader.path.last == .page(place, highlight: highlight) || reader.path.isEmpty else { return }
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
                }
            }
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
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let destination: RevealDestination
    let items: [BookIndex.RevealItem]
    let readerHeight: CGFloat
    @State private var path: [String]
    @State private var measuredHeight: CGFloat = 0
    @State private var expanded = false

    init(destination: RevealDestination, items: [BookIndex.RevealItem], readerHeight: CGFloat) {
        self.destination = destination
        self.items = items
        self.readerHeight = readerHeight
        _path = State(initialValue: items.count > 1 ? destination.selection.map { [$0] } ?? [] : [])
    }

    private var fittedDetent: PresentationDetent {
        guard measuredHeight > 0, readerHeight > 0 else { return .medium }
        // Fit short content. Keep longer content scrollable, with room to expand.
        return .height(ceil(min(max(140, measuredHeight), max(140, readerHeight * 0.85))))
    }

    private var currentID: String? {
        items.count == 1 ? items.first?.id : path.last
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if items.count == 1, let item = items.first {
                    detail(item)
                } else {
                    ScrollView {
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
                    .modifier(RevealContentMeasurement { height in
                        if currentID == nil { measuredHeight = height }
                    })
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
        .modifier(RevealSheetSizing(regular: sizeClass == .regular,
                                    compactHeight: verticalSizeClass == .compact,
                                    fitted: fittedDetent, expanded: $expanded))
    }

    @ToolbarContentBuilder
    private var closeButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Ябарга", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
        }
    }

    private func detail(_ item: BookIndex.RevealItem) -> some View {
        RevealDetail(item: item, block: item.id == destination.selection ? destination.block : nil)
            .modifier(RevealContentMeasurement { height in
                if currentID == item.id { measuredHeight = height }
            })
            .navigationTitle(item.heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { closeButton }
    }
}

private struct RevealDetail: View {
    @EnvironmentObject private var reader: BookViewModel
    let item: BookIndex.RevealItem
    let block: String?

    var body: some View {
        if let node = reader.index.nodes[item.id] {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 16) {
                        let blocks = node.kind == .chapter ? node.contents ?? [] : [node]
                        ForEach(blocks) { block in
                            BookBlock(item: block, navigationHeading: block.id == blocks.first?.id ? item.heading : nil)
                                .id(block.id)
                        }
                    }
                    .padding()
                }
                .task {
                    if let block {
                        await Task.yield()
                        proxy.scrollTo(block, anchor: .top)
                    }
                }
            }
        }
    }
}

// Measure the actual scroll content rather than guessing from character count.
// The navigation bar is native; include its reported top inset (at least its
// standard compact height) and the bottom inset in the initial detent.
private struct RevealContentMeasurement: ViewModifier {
    let report: (CGFloat) -> Void

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: CGFloat.self) { geometry in
            ceil(geometry.contentSize.height + max(44, geometry.contentInsets.top) + geometry.contentInsets.bottom)
        } action: { _, height in
            if height.isFinite, height > 0 { report(height) }
        }
    }
}

private struct RevealSheetSizing: ViewModifier {
    let regular: Bool
    let compactHeight: Bool
    let fitted: PresentationDetent
    @Binding var expanded: Bool

    func body(content: Content) -> some View {
        if regular {
            content.presentationSizing(.form.fitted(horizontal: false, vertical: true))
        } else if compactHeight {
            content.presentationDetents([.large])
        } else {
            content.presentationDetents([fitted, .large], selection: Binding(
                get: { expanded ? .large : fitted },
                set: { expanded = $0 == .large }
            ))
            .presentationDragIndicator(.visible)
        }
    }
}
