import SwiftUI

struct BookView: View {
    @EnvironmentObject private var app: AppManager

    var body: some View {
        if let course = app.course {
            BookContentView(book: course.book, source: app.source.rawValue)
                .id("\(app.source.rawValue)-\(course.book.revision)")
                #if DEBUG
                .safeAreaInset(edge: .bottom) {
                    if app.updateFailed && app.source == .dev {
                        VStack(spacing: 4) {
                            Text("Dev: мәгълүматны йөкләп булмады.").font(.footnote)
                            Button("Кабатларга") { app.updateConfig() }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(.regularMaterial)
                    }
                }
                #endif
        } else {
            ScaledProgressView()
        }
    }
}

struct BookToolbar: ViewModifier {
    @EnvironmentObject private var reader: BookViewModel
    let current: String?
    @State private var showOutline = false
    @State private var destination: String?

    func body(content: Content) -> some View {
        content
            .navigationTitle("Китап")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Эчтәлек", systemImage: "list.bullet") { showOutline = true }
                    Button("Эзләү", systemImage: "magnifyingglass") { reader.path.append(.search) }
                    Button("Кыстыргычлар", systemImage: "bookmark") { reader.path.append(.bookmarks) }
                }
            }
            .sheet(isPresented: $showOutline, onDismiss: {
                if let destination {
                    self.destination = nil
                    if destination != current { reader.open(destination) }
                }
            }) {
                BookOutline(current: current, index: reader.index) { id in
                    destination = id
                    showOutline = false
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
    }
}

struct BookOutline: View {
    @Environment(\.dismiss) private var dismiss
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
                    if expanded.contains(item.id) { result += flatten(item.contents ?? []) }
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
                    let children = item.contents ?? []
                    let expandable = children.contains { $0.kind == .chapter || (current == item.id && $0.heading != nil) }
                    HStack(spacing: 4) {
                        if expandable {
                            Button {
                                if open { expanded.remove(item.id) } else { expanded.insert(item.id) }
                            } label: {
                                Image(systemName: open ? "chevron.down" : "chevron.forward")
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel((open ? "Ябарга: " : "Ачарга: ") + (item.title ?? ""))
                        }
                        Button {
                            select(item.id)
                        } label: {
                            Text(verbatim: item.title ?? item.blockLabel)
                                .font(item.kind == .chapter ? .body : .callout)
                                .fontWeight(current == item.id ? .bold : .regular)
                                .foregroundStyle(current == item.id ? Color.accentColor : Color.primary)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                    }
                    .buttonStyle(.borderless)
                    .padding(.leading, CGFloat(index.parents[item.id]?.count ?? 0) * 12)
                    .id(item.id)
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
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ябарга", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel("Ябарга")
                }
            }
        }
    }
}
