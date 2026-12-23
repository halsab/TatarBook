import SwiftUI

struct BookContentView: View {
    @StateObject private var reader: BookViewModel

    init(book: BookModel, source: String) {
        _reader = StateObject(wrappedValue: BookViewModel(book, source: source))
    }

    var body: some View {
        NavigationStack(path: $reader.path) {
            ScrollView {
                VStack(spacing: 16) {
                    BookTitle(text: "Иске имля")
                    if let place = reader.last, let chapter = reader.index.nodes[place.chapter] {
                        Button {
                            reader.path.append(.page(place))
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Label("Дәвам итәргә", systemImage: "book")
                                        .font(.subheadline)
                                    Text(verbatim: chapter.title ?? "")
                                        .font(.system(.headline, design: .serif))
                                        .foregroundStyle(.primary)
                                    if let id = place.block, let block = reader.index.nodes[id] {
                                        Text(verbatim: block.heading ?? block.passages.first ?? block.blockLabel)
                                            .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.forward")
                            }
                            .multilineTextAlignment(.leading)
                            .padding()
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.35)))
                        }
                    }
                    ForEach(reader.index.roots) { node in
                        NavigationLinkView(node: node)
                    }
                }
                .padding()
            }
            .modifier(BookToolbar(current: nil))
            .navigationDestination(for: BookRoute.self) { route in
                switch route {
                case let .page(place, highlight):
                    ContentsView(place: place, highlight: highlight)
                        .modifier(BookToolbar(current: place.chapter))
                case .search: BookSearchPage()
                case .bookmarks: BookmarksPage()
                }
            }
        }
        .environmentObject(reader)
    }
}

struct BookTitle: View {
    let text: String
    var body: some View {
        Text(.init(text))
            .font(.system(.title, design: .serif))
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: 1))
            .accessibilityAddTraits(.isHeader)
    }
}
