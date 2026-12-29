import SwiftUI

struct BookView: View {
    @Environment(AppManager.self) private var app
    @State private var readers = BookReaderStorage()

    var body: some View {
        if let course = app.course, let file = course.manifest.file(.book) {
            let key = BookSearchKey(source: app.source.rawValue, sha256: file.sha256)
            BookContentView(reader: readers.reader(for: key, book: course.book, inlineWords: course.inlineWords))
                .id(key)
        } else {
            ScaledProgressView()
        }
    }
}

// Keep the native floating controls and the system's variable scroll-edge blur.
struct BookNavigationBackground: ViewModifier {
    var includesBottomBar = false

    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if includesBottomBar {
                content
                    .toolbarBackground(.automatic, for: .navigationBar, .bottomBar)
                    .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
            } else {
                content
                    .toolbarBackground(.automatic, for: .navigationBar)
                    .scrollEdgeEffectStyle(.soft, for: .top)
            }
        } else {
            legacyBackground(content)
        }
        #else
        legacyBackground(content)
        #endif
    }

    @ViewBuilder private func legacyBackground(_ content: Content) -> some View {
        if includesBottomBar {
            content
                .toolbarBackground(.ultraThinMaterial, for: .navigationBar, .bottomBar)
                .toolbarBackground(.visible, for: .navigationBar, .bottomBar)
        } else {
            content
                .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
        }
    }
}

struct BookToolbar: ViewModifier {
    @Environment(BookViewModel.self) private var reader
    let current: String?
    @State private var activeSheet: ReaderSheet?
    @State private var destination: SheetDestination?

    private enum ReaderSheet: String, Identifiable {
        case outline, search, bookmarks
        var id: String { rawValue }
    }

    private enum SheetDestination {
        case outline(String)
        case result(String, query: String?, anchor: BookFieldAnchor?)
    }

    func body(content: Content) -> some View {
        content
            .navigationTitle("Китап")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(BookNavigationBackground())
            .toolbar {
                if current == nil, let place = reader.last {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Дәвам итәргә", systemImage: "clock.arrow.circlepath") {
                            reader.path.append(.page(place))
                        }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel("Дәвам итәргә")
                    }
                }
                #if compiler(>=6.4)
                if #available(iOS 27.0, *) {
                    ToolbarItem(placement: .topBarTrailing) { outlineButton }
                        .visibilityPriority(.high)
                    ToolbarItem(placement: .topBarTrailing) { searchButton }
                        .visibilityPriority(.high)
                    ToolbarItem(placement: .topBarTrailing) { bookmarksButton }
                        .visibilityPriority(.low)
                } else {
                    standardToolbarItems
                }
                #else
                standardToolbarItems
                #endif
            }
            .sheet(item: $activeSheet, onDismiss: openSelection) { sheet in
                switch sheet {
                case .outline:
                    BookOutline(current: current, index: reader.index) { id in
                        close(with: .outline(id))
                    }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                case .search:
                    NavigationStack {
                        BookSearchPage(scope: current) { id, query, anchor in
                            close(with: .result(id, query: query, anchor: anchor))
                        }
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { BookSheetCloseButton() } }
                    }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                case .bookmarks:
                    NavigationStack {
                        BookmarksPage { id in
                            close(with: .result(id, query: nil, anchor: nil))
                        }
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { BookSheetCloseButton() } }
                    }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                }
            }
    }

    private func close(with selection: SheetDestination) {
        destination = selection
        activeSheet = nil
    }

    private func openSelection() {
        guard let selection = destination else { return }
        destination = nil
        switch selection {
        case let .outline(id):
            if id != current { reader.selectOutline(id) }
        case let .result(id, query, anchor):
            reader.open(id, query: query, anchor: anchor)
        }
    }

    private var standardToolbarItems: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            outlineButton
            searchButton
            bookmarksButton
        }
    }

    private var outlineButton: some View {
        Button("Эчтәлек", systemImage: "list.bullet") { activeSheet = .outline }
    }

    private var searchButton: some View {
        Button("Эзләү", systemImage: "magnifyingglass") { activeSheet = .search }
    }

    private var bookmarksButton: some View {
        Button("Кыстыргычлар", systemImage: "bookmark") { activeSheet = .bookmarks }
    }
}

struct BookOutline: View {
    @Environment(\.layoutDirection) private var layoutDirection
    let current: String?
    let select: (String) -> Void
    @State private var expanded: Set<String> = []

    private enum Source {
        case course(BookIndex)
        case library([LibraryWorkLayout.OutlineEntry])
        case collection(LibraryCollection, Set<String>, currentChapter: String, outline: [LibraryWorkLayout.OutlineEntry])
    }
    private let source: Source

    private struct Row: Identifiable {
        let id: String
        let title: String
        let chapter: Bool
        let depth: Int
        let expandable: Bool
        var available: Bool = true
    }

    init(current: String?, index: BookIndex, select: @escaping (String) -> Void) {
        self.current = current
        self.source = .course(index)
        self.select = select
    }

    init(current: String?, libraryOutline: [LibraryWorkLayout.OutlineEntry], select: @escaping (String) -> Void) {
        self.current = current
        self.source = .library(libraryOutline)
        self.select = select
    }

    init(current: String?, collection: LibraryCollection, readyIDs: Set<String>, currentChapter: String,
         chapterOutline: [LibraryWorkLayout.OutlineEntry], select: @escaping (String) -> Void) {
        self.current = current
        self.source = .collection(collection, readyIDs, currentChapter: currentChapter, outline: chapterOutline)
        self.select = select
    }

    private func flattenLibrary(_ entries: [LibraryWorkLayout.OutlineEntry], depth: Int) -> [Row] {
        entries.flatMap { entry in
            let row = Row(id: entry.id, title: entry.title, chapter: true,
                          depth: depth, expandable: !entry.children.isEmpty)
            return [row] + (expanded.contains(entry.id) ? flattenLibrary(entry.children, depth: depth + 1) : [])
        }
    }

    private var rows: [Row] {
        switch source {
        case let .course(index):
            // Exactly the textbook's existing chapter and current-heading scope.
            func flatten(_ nodes: [ContentModel]) -> [Row] {
                var result: [Row] = []
                for item in nodes {
                    let children = index.children(of: item.id)
                    let row = Row(id: item.id, title: item.title ?? item.blockLabel,
                                  chapter: item.kind == .chapter,
                                  depth: index.parents[item.id]?.count ?? 0,
                                  expandable: children.contains { $0.kind == .chapter || (current == item.id && $0.heading != nil) })
                    if item.kind == .chapter {
                        result.append(row)
                        if expanded.contains(item.id) { result += flatten(children) }
                    } else if index.parents[item.id]?.last == current, item.heading != nil {
                        result.append(row)
                    }
                }
                return result
            }
            return flatten(index.roots)
        case let .library(entries):
            return flattenLibrary(entries, depth: 0)
        case let .collection(collection, readyIDs, currentChapter, outline):
            return collection.chapters.flatMap { chapter in
                let children = chapter.id == currentChapter ? outline : []
                let row = Row(id: chapter.id, title: chapter.title, chapter: true, depth: 0,
                              expandable: !children.isEmpty, available: readyIDs.contains(chapter.id))
                return [row] + (expanded.contains(chapter.id) ? flattenLibrary(children, depth: 1) : [])
            }
        }
    }

    private func ancestors(of id: String) -> [String] {
        switch source {
        case let .course(index): return index.parents[id] ?? []
        case let .library(entries):
            return libraryAncestors(of: id, in: entries)
        case let .collection(_, _, currentChapter, outline):
            return outline.isEmpty || id == currentChapter ? [] : [currentChapter] + libraryAncestors(of: id, in: outline)
        }
    }

    private func libraryAncestors(of id: String, in entries: [LibraryWorkLayout.OutlineEntry]) -> [String] {
        func find(_ entries: [LibraryWorkLayout.OutlineEntry], path: [String]) -> [String]? {
            for entry in entries {
                if entry.id == id { return path }
                if let result = find(entry.children, path: path + [entry.id]) { return result }
            }
            return nil
        }
        return find(entries, path: []) ?? []
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    if case let .collection(collection, readyIDs, _, _) = source {
                        Text("\(readyIDs.count)/\(collection.chapters.count) бүлек әзер")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(rows) { item in
                        let open = expanded.contains(item.id)
                        HStack {
                            Button {
                                if item.available { select(item.id) }
                            } label: {
                                Text(.init(item.title))
                                    .font(.system(item.chapter ? .body : .callout, design: .serif))
                                    .fontWeight(current == item.id ? .semibold : .regular)
                                    .foregroundStyle(current == item.id ? AnyShapeStyle(.tint) :
                                        AnyShapeStyle(item.chapter ? Color.primary : Color.secondary))
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!item.available)
                            if !item.available {
                                Text("Әзер түгел")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            if item.expandable {
                                Button {
                                    withAnimation(AppMotion.disclosure) {
                                        if open { expanded.remove(item.id) } else { expanded.insert(item.id) }
                                    }
                                } label: {
                                    Image(systemName: "chevron.forward")
                                        .rotationEffect(.degrees(open ? (layoutDirection == .rightToLeft ? -90 : 90) : 0))
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.tint)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel((open ? "Ябарга: " : "Ачарга: ") + item.title)
                            }
                        }
                        .padding(.leading, CGFloat(item.depth) * 12)
                    }
                }
                .listStyle(.plain)
                .task {
                    guard let current else { return }
                    expanded = Set(ancestors(of: current) + [current])
                    await Task.yield()
                    proxy.scrollTo(current, anchor: .center)
                }
            }
            .navigationTitle("Эчтәлек")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(BookNavigationBackground())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { BookSheetCloseButton() }
            }
        }
    }
}

struct BookSheetCloseButton: View {
    @Environment(\.dismiss) private var dismiss
    var onClose: () -> Void = {}

    private func close() {
        onClose()
        dismiss()
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Button(role: .close) { close() }
                .accessibilityLabel("Ябарга")
        } else {
            legacyCloseButton
        }
        #else
        legacyCloseButton
        #endif
    }

    private var legacyCloseButton: some View {
        Button("Ябарга", systemImage: "xmark", action: close)
            .labelStyle(.iconOnly)
    }
}
