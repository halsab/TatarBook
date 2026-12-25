import Foundation

@main
struct DictionaryReadingRegression {
    private static func matches(_ word: Word, _ query: String) -> Bool {
        let form = Word.searchForm(query)
        return !form.isEmpty && word.indexedSearchForms.contains { $0.contains(form) }
    }

    static func main() throws {
        let decoder = JSONDecoder()
        let oldData = #"{"id":"w1","tatar":"белем","oldTatar":"عِلْم","ru":["знание"],"explanationTt":"Кеше туплаган мәгълүмат."}"#.data(using: .utf8)!
        let old = try decoder.decode(Word.self, from: oldData)
        precondition(old.readingTt == nil && old.visibleReadingTt == nil)
        precondition(matches(old, " БЕЛЕМ ") && matches(old, "علم") && matches(old, "ЗНАНИЕ"))
        precondition(matches(old, "мәгълүмат") && !matches(old, "гыйлем"))
        let oldEncoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as! [String: Any]
        precondition(!oldEncoded.keys.contains("readingTt"))

        let newData = #"{"id":"w1","tatar":"белем","oldTatar":"عِلْم","ru":["знание"],"explanationTt":"Кеше туплаган мәгълүмат.","readingTt":"гыйлем"}"#.data(using: .utf8)!
        let word = try decoder.decode(Word.self, from: newData)
        precondition(word.visibleReadingTt == "гыйлем")
        for query in ["белем", "علم", "знание", "мәгълүмат", " ГЫЙЛЕМ ", "[гыйлем]"] {
            precondition(matches(word, query), "missing query " + query)
        }
        precondition(!matches(word, "unrelated") && !matches(word, " "))
        let encoded = try JSONEncoder().encode(word)
        let roundTrip = try decoder.decode(Word.self, from: encoded)
        precondition(roundTrip == word)

        precondition(Word(id: "example", tatar: "гыйлем", oldTatar: "علم", readingTt: " ГЫЙЛЕМ ").visibleReadingTt == nil)
        precondition(Word(id: "example", tatar: "йолдыз", oldTatar: "يولدز", readingTt: " и\u{0306}олдыз ").visibleReadingTt == nil)
        precondition(Word(id: "example", tatar: "аб-и хәят", oldTatar: "آب حيات", readingTt: "аб-и   хәят").visibleReadingTt == nil)
        precondition(Word(id: "example", tatar: "белем", oldTatar: "علم", readingTt: " \n ").visibleReadingTt == nil)
        precondition(Word(id: "example", tatar: "белем", oldTatar: "علم", readingTt: " гыйлем ").visibleReadingTt == "гыйлем")

        for reading in ["null", "42", #"["гыйлем"]"#] {
            let raw = "{\"id\":\"w1\",\"tatar\":\"белем\",\"oldTatar\":\"علم\",\"readingTt\":" + reading + "}"
            let decoded = try decoder.decode(Word.self, from: Data(raw.utf8))
            precondition(decoded.readingTt == nil && decoded.visibleReadingTt == nil)
        }
        // The real entry w00121 contains a decorative tatweel. Plain Arabic
        // input must still find it. Joining controls likewise aren't letters.
        let stretched = Word(id: "w00121", tatar: "бәхет", oldTatar: "بحـت")
        let joined = Word(id: "joined", tatar: "гөмбә", oldTatar: "كومبه‌سى")
        let wordWithHamza = Word(id: "hamza", tatar: "а", oldTatar: "أ")
        precondition(matches(stretched, "بحت"))
        precondition(matches(joined, "كومبهسى"))
        precondition(!matches(wordWithHamza, "ا"))
        precondition(stretched.oldTatar == "بحـت")

        let alphabet = Array("аәбвгдеёжҗзийклмнңоөпрстуүфхһцчшщъыьэюя")
        let reversed = alphabet.reversed().map {
            Word(id: String($0), tatar: String($0), oldTatar: "ب")
        }
        let sorted = DictionarySearchIndex(reversed)
        precondition(sorted.words.map(\.tatar) == alphabet.map { String($0) })
        let index = DictionarySearchIndex([stretched, joined, wordWithHamza, word])
        precondition(index.matches("بحت")?.map(\.id) == ["w00121"])
        precondition(index.matches("كومبهسى")?.map(\.id) == ["joined"])
        precondition(index.matches("  [ГЫЙЛЕМ] ")?.map(\.id) == ["w1"])
        precondition(index.matches("ـ")?.isEmpty == true)
        precondition(index.matches(" ")?.count == 4)
        precondition(index.matches("искомое отсутствует")?.isEmpty == true)
        precondition(index.matches("بحت", isCancelled: { true }) == nil)
        print("PASS: optional reading, multilingual search, formatting, Tatar collation and cancellation")
    }
}
