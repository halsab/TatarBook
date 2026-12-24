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
                    if let place = reader.last, reader.index.nodes[place.chapter] != nil {
                        Button {
                            reader.path.append(.page(place))
                        } label: {
                            Text("Дәвам итәргә")
                                .underline()
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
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
