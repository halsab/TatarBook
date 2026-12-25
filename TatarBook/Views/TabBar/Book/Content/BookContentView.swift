import SwiftUI

struct BookContentView: View {
    @StateObject private var reader: BookViewModel
    private let book: BookModel

    init(book: BookModel, source: String) {
        self.book = book
        _reader = StateObject(wrappedValue: BookViewModel(book, source: source))
    }

    var body: some View {
        NavigationStack(path: $reader.path) {
            ScrollView {
                VStack(spacing: 16) {
                    BookTitle(text: "Иске имля")
                    ForEach(reader.index.roots) { node in
                        NavigationLinkView(node: node)
                    }
                }
                .padding()
            }
            .modifier(BookToolbar(current: nil))
            .navigationDestination(for: BookRoute.self) { route in
                switch route {
                case let .page(place, query):
                    ContentsView(place: place, query: query)
                        .modifier(BookToolbar(current: place.chapter))
                case let .search(scope): BookSearchPage(scope: scope)
                case .bookmarks: BookmarksPage()
                }
            }
        }
        .environmentObject(reader)
        .onChange(of: book.version) { _, _ in reader.replaceBook(book) }
    }
}

struct BookTitle: View {
    let text: String
    var hasLeadingAction = false
    var body: some View {
        BookMatchText(value: text)
            .font(.system(.title, design: .serif))
            .multilineTextAlignment(.center)
            .padding(.horizontal, hasLeadingAction ? 28 : 0)
            .padding()
            .frame(maxWidth: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: 1))
            .accessibilityAddTraits(.isHeader)
    }
}
