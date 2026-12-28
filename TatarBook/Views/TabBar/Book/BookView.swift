import SwiftUI

struct BookView: View {
    @Environment(AppManager.self) private var app

    var body: some View {
        if let course = app.course {
            BookContentView(book: course.book, source: app.source.rawValue)
                .id(app.source.rawValue + ":" + course.book.version)
        } else {
            ScaledProgressView()
        }
    }
}

// Keep the native floating controls and the system's variable scroll-edge blur.
struct BookNavigationBackground: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .toolbarBackground(.automatic, for: .navigationBar)
                .scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            legacyBackground(content)
        }
        #else
        legacyBackground(content)
        #endif
    }

    private func legacyBackground(_ content: Content) -> some View {
        content
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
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
        case result(String, query: String?)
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
                        BookSearchPage(scope: current) { id, query in
                            close(with: .result(id, query: query))
                        }
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { BookSheetCloseButton() } }
                    }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                case .bookmarks:
                    NavigationStack {
                        BookmarksPage { id in
                            close(with: .result(id, query: nil))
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
        case let .result(id, query):
            reader.open(id, query: query)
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
    let index: BookIndex
    let select: (String) -> Void
    @State private var expanded: Set<String> = []

    private var rows: [ContentModel] {
        func flatten(_ nodes: [ContentModel]) -> [ContentModel] {
            var result: [ContentModel] = []
            for item in nodes {
                if item.kind == .chapter {
                    result.append(item)
                    if expanded.contains(item.id) { result += flatten(index.children(of: item.id)) }
                } else if index.parents[item.id]?.last == current, item.heading != nil {
                    result.append(item)
                }
            }
            return result
        }
        return flatten(index.roots)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(rows) { item in
                    let open = expanded.contains(item.id)
                    let children = index.children(of: item.id)
                    let expandable = children.contains { $0.kind == .chapter || (current == item.id && $0.heading != nil) }
                    HStack {
                        Button {
                            select(item.id)
                        } label: {
                            Text(.init(item.title ?? item.blockLabel))
                                .font(.system(item.kind == .chapter ? .body : .callout, design: .serif))
                                .fontWeight(current == item.id ? .semibold : .regular)
                                .foregroundStyle(current == item.id ? AnyShapeStyle(.tint) :
                                    AnyShapeStyle(item.kind == .chapter ? Color.primary : Color.secondary))
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if expandable {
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
                            .accessibilityLabel((open ? "Ябарга: " : "Ачарга: ") + (item.title ?? ""))
                        }
                    }
                    .padding(.leading, CGFloat(index.parents[item.id]?.count ?? 0) * 12)
                }
                .listStyle(.plain)
                .task {
                    guard let current else { return }
                    expanded = Set((index.parents[current] ?? []) + [current])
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

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Button(role: .close) { dismiss() }
                .accessibilityLabel("Ябарга")
        } else {
            legacyCloseButton
        }
        #else
        legacyCloseButton
        #endif
    }

    private var legacyCloseButton: some View {
        Button("Ябарга", systemImage: "xmark") { dismiss() }
            .labelStyle(.iconOnly)
    }
}
