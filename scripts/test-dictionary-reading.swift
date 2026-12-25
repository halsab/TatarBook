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

        for (field, invalidValue) in [("readingTt", "42"), ("readingTt", #"["гыйлем"]"#),
                                      ("ru", #""знание""#), ("explanationTt", "42"),
                                      ("readingTt", "null"), ("ru", "null"), ("explanationTt", "null")] {
            let raw = "{\"id\":\"w1\",\"tatar\":\"белем\",\"oldTatar\":\"علم\",\"" + field + "\":" + invalidValue + "}"
            do {
                _ = try decoder.decode(Word.self, from: Data(raw.utf8))
                preconditionFailure("Accepted malformed optional field: " + field)
            } catch DecodingError.typeMismatch(_, _) {
                precondition(invalidValue != "null")
            } catch DecodingError.valueNotFound(_, _) {
                precondition(invalidValue == "null")
            }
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
        let sorted = DictionarySearchIndex.prepare(Array(reversed))!
        precondition(sorted.words.map(\.tatar) == alphabet.map { String($0) })
        let index = DictionarySearchIndex.prepare([stretched, joined, wordWithHamza, word])!
        precondition(index.matches("بحت")?.map(\.id) == ["w00121"])
        precondition(index.matches("كومبهسى")?.map(\.id) == ["joined"])
        precondition(index.matches("  [ГЫЙЛЕМ] ")?.map(\.id) == ["w1"])
        precondition(index.matches("ـ")?.isEmpty == true)
        precondition(index.matches(" ")?.count == 4)
        precondition(index.matches("искомое отсутствует")?.isEmpty == true)
        precondition(index.matches("بحت", isCancelled: { true }) == nil)
        let deep = Word(id: "a", tatar: "аб", oldTatar: "اب", explanationTt: "Су турында.")
        let prefix = Word(id: "b", tatar: "суган", oldTatar: "سوغان")
        let exact = Word(id: "c", tatar: "су", oldTatar: "سو")
        let substring = Word(id: "d", tatar: "басу", oldTatar: "باسو")
        let rank = DictionarySearchIndex.prepare([deep, prefix, exact, substring])!
        precondition(rank.matches("су")?.map(\.id) == ["c", "b", "d", "a"])
        // A complete translation outranks partial spelling, translation, and
        // explanatory hits; within each rank Tatar collation is unchanged.
        let russianRank = DictionarySearchIndex.prepare([
            Word(id: "explanation", tatar: "аб", oldTatar: "اب", explanationTt: "дом"),
            Word(id: "partial", tatar: "агач", oldTatar: "اغاچ", ru: ["покрываться льдом"]),
            Word(id: "whole", tatar: "аз", oldTatar: "از", ru: ["домовой; дом отдыха"]),
            Word(id: "exact-translation", tatar: "өй", oldTatar: "ايو", ru: ["дом"]),
            Word(id: "head-prefix", tatar: "домбыра", oldTatar: "دومبرا"),
            Word(id: "head-exact", tatar: "дом", oldTatar: "دوم"),
            Word(id: "head-partial", tatar: "бездомный", oldTatar: "بدوم")
        ])!
        precondition(russianRank.matches("дом")?.map(\.id) == [
            "head-exact", "exact-translation", "head-prefix", "whole",
            "head-partial", "partial", "explanation"
        ])
        precondition(russianRank.matches("дом отдыха")?.map(\.id) == ["whole"])
        precondition(DictionarySearchQuery("  ДОМ  ") == DictionarySearchQuery("дом"))
        precondition(DictionarySearchQuery(" и\u{0306}олдыз ") == DictionarySearchQuery("йолдыз"))
        precondition(DictionarySearchQuery("  ") == .all)
        precondition(DictionarySearchQuery("ـ") == .text(""))
        precondition(DictionarySearchQuery("ـ") != DictionarySearchQuery(""))
        precondition(DictionarySearchQuery(" قَلم ") == DictionarySearchQuery("قلم"))
        precondition(russianRank.matches(query: .text("дом")) == russianRank.matches("дом"))
        precondition(rank.matches("\u{2067}سو\u{2069}")?.first?.id == "c")
        precondition(rank.matches("\u{2067}\u{2069}")?.isEmpty == true)
        precondition(DictionarySearchIndex.prepare([deep], isCancelled: { true }) == nil)
        var calls = 0
        precondition(DictionarySearchIndex.prepare([deep, exact, prefix], isCancelled: {
            calls += 1
            return calls > 3
        }) == nil && calls == 4)
        precondition(index.matches("", isCancelled: { true }) == nil)
        if CommandLine.arguments.count > 1 {
            let model = try decoder.decode(DictionaryModel.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
            let real = DictionarySearchIndex.prepare(model.content)!
            for (query, expectedID) in [("су", "w00623"), ("тел", "w00988"), ("ят", "w01208"), ("ләвәш", "w06004")] {
                let hits = real.matches(query)!
                precondition(hits.contains(where: { $0.id == expectedID }), "Missing actual entry: " + expectedID)
                let exactHeadword: (Word) -> Bool = { word in
                    [word.tatar, word.oldTatar, word.readingTt ?? ""]
                        .map(Word.searchForm).contains(Word.searchForm(query))
                }
                precondition(hits.first.map(exactHeadword) == true)
                precondition(hits.prefix(while: exactHeadword).contains(where: { $0.id == expectedID }))
            }
            precondition(real.matches("\u{2067}قلم\u{2069}")?.map(\.id) == real.matches("قلم")?.map(\.id))
            let homes = real.matches("дом")!.map(\.id)
            let teachers = real.matches("учитель")!.map(\.id)
            precondition(homes.firstIndex(of: "w00632")! < homes.firstIndex(of: "w03169")!)
            precondition(homes.firstIndex(of: "w01021")! < homes.firstIndex(of: "w03169")!)
            precondition(teachers.firstIndex(of: "w00025")! < teachers.firstIndex(of: "w05370")!)
            precondition(teachers.firstIndex(of: "w02595")! < teachers.firstIndex(of: "w05370")!)
            print("PASS: actual package, \(model.content.count) words")
        }
        print("PASS: optional reading, multilingual search, formatting, Tatar collation and cancellation")
    }
}
