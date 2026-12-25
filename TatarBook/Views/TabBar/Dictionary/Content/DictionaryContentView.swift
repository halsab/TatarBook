import SwiftUI

struct DictionaryContentView: View {
    let filteredWords: [Word]
    @Binding var searchQuery: String
    let isSearching: Bool

    var body: some View {
        List(filteredWords) { word in
            WordView(word: word)
        }
        .listStyle(.plain)
        .overlay {
            if filteredWords.isEmpty {
                if isSearching {
                    ProgressView()
                } else if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView.search(text: searchQuery)
                } else {
                    ContentUnavailableView("Әлегә сүзләр юк", systemImage: "book.closed")
                }
            }
        }
        .searchable(text: $searchQuery, prompt: Text("Сүзне яза башлагыз..."))
    }
}

#Preview {
    DictionaryContentView(filteredWords: [], searchQuery: .constant(""), isSearching: false)
}
