import SwiftUI

struct BookContentView: View {
    let reader: BookViewModel

    var body: some View {
        ReaderNavigation(reader: reader)
    }
}

private struct ReaderNavigation: View {
    @Bindable var reader: BookViewModel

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
            .onAppear { AppLog.reader.info("book root menu appeared roots=\(reader.index.roots.count)") }
            .modifier(BookToolbar(current: nil))
            .navigationDestination(for: BookRoute.self) { route in
                switch route {
                case let .page(place, query, anchor):
                    ContentsView(place: place, query: query, anchor: anchor)
                        .modifier(BookToolbar(current: place.chapter))
                        .id(place)
                case let .practice(test):
                    TestGameView(tests: [test], mode: .learning)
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
