import SwiftUI

struct NavigationLinkView: View {
    @EnvironmentObject private var reader: BookViewModel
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
    @EnvironmentObject private var reader: BookViewModel

    var body: some View {
        List {
            ForEach(reader.saved, id: \.self) { id in
                if let item = reader.index.nodes[id] {
                    Button { reader.open(id) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(verbatim: reader.index.path(id)).font(.caption).foregroundStyle(.secondary)
                            Text(verbatim: item.blockLabel).font(.system(.headline, design: .serif))
                            if let text = item.passages.first(where: { $0 != item.heading }) {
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
            if reader.saved.isEmpty {
                ContentUnavailableView("Кыстыргычлар юк", systemImage: "bookmark",
                    description: Text("Китапта кыстыргыч билгесенә басыгыз яки өзекне басып тотыгыз."))
            }
        }
        .navigationTitle("Кыстыргычлар")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct BookSearchPage: View {
    @EnvironmentObject private var reader: BookViewModel
    @State private var hits: [BookIndex.Hit] = []
    @State private var applied = ""

    var body: some View {
        List(hits) { hit in
            Button { reader.open(hit.id, highlight: true) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    let path = reader.index.path(hit.id)
                    if !path.isEmpty {
                        Text(verbatim: path).font(.caption).foregroundStyle(.secondary)
                    }
                    if let title = reader.index.nodes[hit.id]?.heading, title != hit.text {
                        Text(verbatim: title).font(.headline)
                    }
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
        .searchable(text: $reader.query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Китаптан эзләү")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .navigationTitle("Китаптан эзләү")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if hits.isEmpty && !applied.isEmpty {
                ContentUnavailableView("Бернәрсә дә табылмады", systemImage: "magnifyingglass")
            }
        }
        .task(id: reader.query) {
            let query = reader.query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard query != applied else { return }
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(130)) }
            guard !Task.isCancelled else { return }
            applied = query
            hits = reader.index.results(query)
        }
    }

    private func excerpt(_ text: String) -> AttributedString {
        guard let range = BookSearch.match(applied, in: text) else { return AttributedString(text) }
        let before = text[..<range.lowerBound]
        let after = text[range.upperBound...]
        var result = AttributedString((before.count > 46 ? "…" : "") + String(before.suffix(46)))
        var match = AttributedString(String(text[range]))
        match.backgroundColor = Color.yellow.opacity(0.38)
        result += match
        result += AttributedString(String(after.prefix(90)) + (after.count > 90 ? "…" : ""))
        return result
    }
}
