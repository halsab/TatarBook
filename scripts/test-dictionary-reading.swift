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
        print("PASS: optional reading wire format, deduplicated label and multilingual search")
    }
}
