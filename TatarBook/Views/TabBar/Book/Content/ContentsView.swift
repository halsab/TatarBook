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
    @Namespace private var space

    var body: some View {
        if let page = reader.index.nodes[place.chapter] {
            ScrollView {
                VStack(spacing: 16) {
                    BookTitle(text: page.title ?? "")
                        .background(highlightColor(page.id), in: RoundedRectangle(cornerRadius: 12))
                    ForEach(reader.index.children(of: page.id)) { item in
                        if item.kind == .chapter {
                            NavigationLinkView(node: item)
                        } else {
                            BookBlock(item: item)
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
            .modifier(LessonToolbar(chapter: page) {
                revealDestination = RevealDestination(id: page.id, selection: nil, block: nil)
            })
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
                    if let id = place.reveal {
                        revealDestination = RevealDestination(id: page.id, selection: id, block: place.revealBlock)
                    }
                }
                save()
            }
            .onDisappear { save() }
            .sheet(item: $revealDestination) { destination in
                BookRevealSheet(destination: destination, items: reader.index.reveals(on: page.id))
            }
            .task(id: flash) {
                guard flash else { return }
                try? await Task.sleep(for: .milliseconds(1650))
                withAnimation(.easeOut(duration: 0.25)) { flash = false }
            }
        }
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

    var body: some View {
        let saved = reader.saved.contains(item.id)
        let label = saved ? "Кыстыргычны бетерергә" : "Кыстыргыч өстәргә"
        let symbol = saved ? "bookmark.fill" : "bookmark"
        ContentView(title: item.blockLabel, content: item)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 4)
            .padding(.top, saved && item.heading == nil ? 44 : 4)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
            .contextMenu {
                Button {
                    reader.toggle(item.id)
                } label: { Label(label, systemImage: symbol) }
            }
            .accessibilityAction(named: Text(label)) { reader.toggle(item.id) }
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

private struct LessonToolbar: ViewModifier {
    @EnvironmentObject private var reader: BookViewModel
    let chapter: ContentModel
    let reveal: () -> Void

    private var hasReveal: Bool {
        !reader.index.reveals(on: chapter.id).isEmpty
    }

    func body(content: Content) -> some View {
        if chapter.inSequence || hasReveal {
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
        HStack(spacing: 8) {
            Group {
                if chapter.inSequence { previousButton } else { Spacer(minLength: 0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if hasReveal {
                Button(action: reveal) {
                    Image(systemName: "lightbulb")
                        .frame(minWidth: 30, minHeight: 30)
                }
                .buttonBorderShape(.circle)
                .accessibilityLabel("Ярдәм")
                .accessibilityIdentifier("lesson.help")
            }

            Group {
                if chapter.inSequence { nextButton } else { Spacer(minLength: 0) }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .controlSize(.large)
        .padding(.horizontal)
        .padding(.vertical, 6)
        .accessibilityIdentifier("lesson.controls")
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
            .frame(minHeight: 30)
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
            .frame(minHeight: 30)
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
    let destination: RevealDestination
    let items: [BookIndex.RevealItem]
    @State private var path: [String]

    init(destination: RevealDestination, items: [BookIndex.RevealItem]) {
        self.destination = destination
        self.items = items
        _path = State(initialValue: items.count > 1 ? destination.selection.map { [$0] } ?? [] : [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if items.count == 1, let item = items.first {
                    detail(item)
                } else {
                    List(items) { item in
                        NavigationLink(value: item.id) {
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
                        }
                    }
                    .listStyle(.plain)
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
        .modifier(RevealSheetSizing(regular: sizeClass == .regular))
    }

    @ToolbarContentBuilder
    private var closeButton: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Ябарга", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
        }
    }

    private func detail(_ item: BookIndex.RevealItem) -> some View {
        RevealDetail(item: item, block: item.id == destination.selection ? destination.block : nil)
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
                        ForEach(node.kind == .chapter ? node.contents ?? [] : [node]) { block in
                            BookBlock(item: block).id(block.id)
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

private struct RevealSheetSizing: ViewModifier {
    let regular: Bool

    func body(content: Content) -> some View {
        // Fit on regular-width presentations. On iPhone the native sheet starts
        // at half-height and can expand if a list or explanation needs room.
        if regular {
            content.presentationSizing(.fitted)
        } else {
            content.presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}
