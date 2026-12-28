import SwiftUI

struct NavigationLinkView: View {
    @Environment(BookViewModel.self) private var reader: BookViewModel
    let node: ContentModel

    var body: some View {
        AppActionButton { reader.open(node.id) } label: {
            Text(.init(node.title ?? ""))
                .font(.system(.title3, design: .serif))
                .bold()
                .frame(maxWidth: .infinity)
        }
    }
}

struct BookmarksPage: View {
    @Environment(BookViewModel.self) private var reader: BookViewModel
    let select: (String) -> Void
    @State private var previews: [String: BookBookmarkRow] = [:]

    var body: some View {
        List {
            ForEach(reader.saved, id: \.self) { id in
                if reader.index.nodes[id] != nil {
                    Button { select(id) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            if previews[id] == nil { ProgressView() }
                            if let path = previews[id]?.path, !path.isEmpty {
                                Text(verbatim: path).font(.caption).foregroundStyle(.secondary)
                            }
                            if let title = previews[id]?.title {
                                Text(verbatim: title).font(.system(.headline, design: .serif))
                            }
                            if let text = previews[id]?.excerpt {
                                Text(verbatim: text).font(.system(.body, design: .serif)).lineLimit(2)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(previews[id] == nil)
                } else {
                    Label("Бу өзек китапта юк", systemImage: "bookmark.slash").foregroundStyle(.secondary)
                }
            }
            .onDelete { offsets in
                let deleted = offsets.map { reader.saved[$0] }
                for id in deleted { reader.toggle(id) }
            }
        }
        .overlay {
            Group {
                if reader.saved.isEmpty {
                    ContentUnavailableView("Кыстыргычлар юк", systemImage: "bookmark",
                        description: Text("Кыстыргыч өстәр өчен китаптагы өзеккә басып торыгыз."))
                        .transition(.opacity)
                }
            }
            .animation(AppMotion.fade, value: reader.saved.isEmpty)
        }
        .task(id: reader.saved) {
            let ids = reader.saved
            guard let rows = try? await BookSearchStore.shared.bookmarks(ids, navigation: reader.index),
                  !Task.isCancelled, ids == reader.saved else { return }
            previews = rows
        }
        .navigationTitle("Кыстыргычлар")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(BookNavigationBackground())
    }
}

struct BookSearchPage: View {
    @Environment(BookViewModel.self) private var reader: BookViewModel
    let scope: String?
    let select: (String, String, BookFieldAnchor) -> Void
    @State private var input = ""
    @State private var hits: [BookSearchRow] = []
    @State private var applied: SearchRequest?

    private struct SearchRequest: Equatable {
        let query: String
        let scope: String?
    }

    private var request: SearchRequest {
        SearchRequest(query: query, scope: scope)
    }

    private var query: String {
        input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum Placeholder: Equatable { case instruction, noMatches, hidden }
    private var placeholder: Placeholder {
        if query.isEmpty { return .instruction }
        if request == applied && hits.isEmpty { return .noMatches }
        return .hidden
    }

    private var searchTitle: String {
        scope == nil ? "Китаптан эзләү" : "Бүлектән эзләү"
    }

    var body: some View {
        List(request == applied ? hits : []) { hit in
            Button { select(hit.id, request.query, hit.anchor) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    if !hit.path.isEmpty {
                        Text(verbatim: hit.path).font(.caption).foregroundStyle(.secondary)
                    }
                    if let title = hit.title {
                        Text(verbatim: title).font(.headline)
                    }
                    if let kind = hit.reveal {
                        Label(kind.label, systemImage: kind.symbol)
                            .font(.system(.body, design: .serif))
                            .foregroundStyle(.secondary)
                    }
                    // Preserve the exact match context, including results inside an
                    // answer sheet where several blocks share the same visible path.
                    Text(excerpt(hit.excerpt))
                        .font(.system(.body, design: .serif))
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .listStyle(.plain)
        .searchable(text: $input, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text(searchTitle))
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .navigationTitle(searchTitle)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(BookNavigationBackground())
        .overlay {
            Group {
                switch placeholder {
                case .instruction:
                    ContentUnavailableView(searchTitle, systemImage: "magnifyingglass",
                        description: Text(scope.flatMap { reader.index.nodes[$0]?.title }.map {
                            $0 + " бүлегеннән эзләү өчен сүз яки сүзтезмә кертегез."
                        } ?? "Эзләү өчен сүз яки сүзтезмә кертегез."))
                        .transition(.opacity)
                case .noMatches:
                    ContentUnavailableView("Бернәрсә дә табылмады", systemImage: "magnifyingglass",
                        description: Text("Башка сүз яки сүзтезмә белән эзләп карагыз."))
                        .transition(.opacity)
                case .hidden:
                    EmptyView()
                }
            }
            .animation(AppMotion.fade, value: placeholder)
        }
        .task(id: request) {
            let pending = request
            guard pending != applied else { return }
            if !pending.query.isEmpty { try? await Task.sleep(for: .milliseconds(130)) }
            guard !Task.isCancelled, pending == request else { return }
            guard !pending.query.isEmpty else {
                hits = []
                applied = pending
                return
            }
            guard let rows = try? await BookSearchStore.shared.search(pending.query, scope: pending.scope,
                        key: reader.searchKey, navigation: reader.index),
                  !Task.isCancelled, pending == request else { return }
            hits = rows
            applied = pending
        }
    }

    private func excerpt(_ excerpt: BookSearchExcerpt) -> AttributedString {
        var result = AttributedString(excerpt.before)
        var match = AttributedString(excerpt.match)
        match.backgroundColor = Color.yellow.opacity(0.38)
        result += match
        result += AttributedString(excerpt.after)
        return result
    }
}
