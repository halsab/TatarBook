import SwiftUI

struct NavigationLinkView: View {
    @Environment(BookViewModel.self) private var reader: BookViewModel
    let node: ContentModel

    var body: some View {
        Button { reader.open(node.id) } label: {
            Text(.init(node.title ?? ""))
                .font(.system(.title3, design: .serif))
                .bold()
                .frame(maxWidth: .infinity)
                .padding(8)
        }
        .buttonStyle(.bordered)
    }
}

struct BookmarksPage: View {
    @Environment(BookViewModel.self) private var reader: BookViewModel

    var body: some View {
        List {
            ForEach(reader.saved, id: \.self) { id in
                if let item = reader.index.nodes[id] {
                    Button { reader.open(id) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            let path = reader.index.path(id)
                            if !path.isEmpty {
                                Text(verbatim: path).font(.caption).foregroundStyle(.secondary)
                            }
                            if let title = item.bookmarkHeading {
                                Text(verbatim: title).font(.system(.headline, design: .serif))
                            }
                            if let text = item.bookmarkExcerpt {
                                Text(verbatim: text).font(.system(.body, design: .serif)).lineLimit(2)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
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
        .navigationTitle("Кыстыргычлар")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(BookNavigationBackground())
    }
}

struct BookSearchPage: View {
    @Environment(BookViewModel.self) private var reader: BookViewModel
    let scope: String?
    @State private var input = ""
    @State private var hits: [BookIndex.Hit] = []
    @State private var applied: SearchRequest?

    private struct SearchRequest: Equatable {
        let query: String
        let scope: String?
        let bookVersion: String
    }

    private var request: SearchRequest {
        SearchRequest(query: query, scope: scope, bookVersion: reader.bookVersion)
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
            Button { reader.open(hit.id, query: request.query) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    let path = reader.index.path(hit.id)
                    if !path.isEmpty {
                        Text(verbatim: path).font(.caption).foregroundStyle(.secondary)
                    }
                    if reader.index.revealContaining(hit.id) == nil,
                       let title = reader.index.nodes[hit.id]?.heading, title != hit.text {
                        Text(verbatim: title).font(.headline)
                    }
                    if let revealID = reader.index.revealContaining(hit.id),
                       let reveal = reader.index.nodes[revealID],
                       let kind = reveal.revealKind {
                        Label(kind.label, systemImage: kind.symbol)
                            .font(.system(.body, design: .serif))
                            .foregroundStyle(.secondary)
                    }
                    // Preserve the exact match context, including results inside an
                    // answer sheet where several blocks share the same visible path.
                    Text(excerpt(hit.text))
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
            hits = reader.index.results(pending.query, scope: pending.scope)
            applied = pending
        }
    }

    private func excerpt(_ text: String) -> AttributedString {
        guard let range = BookSearch.match(request.query, in: text) else { return AttributedString(text) }
        let bounds = BookSearch.excerptBounds(in: text, match: range)
        let before = text[bounds.lowerBound..<range.lowerBound]
        let after = text[range.upperBound..<bounds.upperBound]
        var result = AttributedString((bounds.lowerBound != text.startIndex ? "…" : "") + String(before))
        var match = AttributedString(String(text[range]))
        match.backgroundColor = Color.yellow.opacity(0.38)
        result += match
        result += AttributedString(String(after) + (bounds.upperBound != text.endIndex ? "…" : ""))
        return result
    }
}
