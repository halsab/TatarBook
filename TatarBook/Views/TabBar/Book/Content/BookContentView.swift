import SwiftUI

struct BookContentView: View {
    @State private var reader: BookViewModel? = nil
    let book: BookModel
    let source: String

    init(book: BookModel, source: String) {
        self.book = book
        self.source = source
    }

    var body: some View {
        if let reader {
            ReaderNavigation(reader: reader)
        } else {
            ScaledProgressView()
                .task {
                    guard reader == nil else { return }
                    reader = BookViewModel(book, source: source)
                }
        }
    }
}

private struct ReaderNavigation: View {
    @Bindable var reader: BookViewModel

    var body: some View {
        NavigationStack(path: $reader.path) {
            ScrollView {
                VStack(spacing: 16) {
                    BookTitle(text: "Иске имля")
                    if let place = reader.last {
                        Button {
                            reader.path.append(.page(place))
                        } label: {
                            Text("Дәвам итәргә")
                                .foregroundStyle(.tint)
                                .underline()
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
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
                case let .page(place, query):
                    ContentsView(place: place, query: query)
                        .modifier(BookToolbar(current: place.chapter))
                        .id(place)
                case let .search(scope): BookSearchPage(scope: scope)
                case .bookmarks: BookmarksPage()
                }
            }
        }
        .environment(reader)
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
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.tint, lineWidth: 1))
    }
}
