import SwiftUI

struct BookView: View {
    @EnvironmentObject private var app: AppManager

    var body: some View {
        if let course = app.course {
            BookContentView(book: course.book, source: app.source.rawValue)
                .id("\(app.source.rawValue)-\(course.book.revision)")
                .tint(app.tintColor)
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

// Use the system's floating glass bar and scroll-edge effect on iOS 26.
// On older systems remove the bar background, not the native bar or controls.
struct BookNavigationBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.toolbarBackground(.automatic, for: .navigationBar)
        } else {
            content.toolbarBackground(.hidden, for: .navigationBar)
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
            .modifier(BookNavigationBackground())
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
    @EnvironmentObject private var app: AppManager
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
                    HStack {
                        Button {
                            select(item.id)
                        } label: {
                            Text(.init(item.title ?? item.blockLabel))
                                .font(.system(item.kind == .chapter ? .body : .callout, design: .serif))
                                .fontWeight(current == item.id ? .semibold : .regular)
                                .foregroundStyle(current == item.id ? app.tintColor :
                                    (item.kind == .chapter ? Color.primary : Color.secondary))
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(current == item.id ? .isSelected : [])

                        if expandable {
                            Button {
                                if open { expanded.remove(item.id) } else { expanded.insert(item.id) }
                            } label: {
                                Image(systemName: open ? "chevron.down" : "chevron.forward")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(app.tintColor)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel((open ? "Ябарга: " : "Ачарга: ") + (item.title ?? ""))
                        }
                    }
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
            .modifier(BookNavigationBackground())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ябарга", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel("Ябарга")
                }
            }
        }
        .tint(app.tintColor)
    }
}
