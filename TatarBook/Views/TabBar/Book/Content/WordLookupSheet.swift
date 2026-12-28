import SwiftUI

struct WordLookupDestination: Identifiable {
    let reference: InlineWordReference
    let words: [Word]

    var id: URL { reference.id }
}

struct WordLookupSheet: View {
    let words: [Word]
    @State private var detent: PresentationDetent = .fraction(1.0 / 3.0)

    var body: some View {
        NavigationStack {
            // Exactly the same rows as in DictionaryContentView; the
            // native list supplies scrolling and separators by itself.
            List(words) { word in
                WordView(word: word)
            }
            .listStyle(.plain)
            .navigationTitle("Сүзлек")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(BookNavigationBackground())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { BookSheetCloseButton() }
            }
        }
        .presentationDetents([.fraction(1.0 / 3.0), .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.scrolls)
    }
}

#Preview("Single translation · compact") {
    WordLookupSheet(words: [
        Word(id: "example-1", tatar: "чират", oldTatar: "نَوبت", ru: ["очередь", "черёд"],
             explanationTt: "Бер-бер артлы башкарыла торган эштәге чират.", readingTt: "нәүбәт")
    ])
    .preferredColorScheme(.dark)
}

#Preview("Dictionary rows") {
    WordLookupSheet(words: [
        Word(id: "example-1", tatar: "чират", oldTatar: "نَوبت", ru: ["очередь", "черёд"],
             explanationTt: "Бер-бер артлы башкарыла торган эштәге чират.", readingTt: "нәүбәт"),
        Word(id: "example-2", tatar: "бәс", oldTatar: "بس", ru: ["иней", "изморозь"])
    ])
}
