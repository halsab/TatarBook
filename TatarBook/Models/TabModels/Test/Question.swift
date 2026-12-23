struct Question: Serializable, Identifiable {
    struct Option: Serializable, Identifiable {
        let id: String
        let text: String
        let isCorrect: Bool
    }

    let id: String
    let text: String
    let options: [Option]
    var shuffledOptions: [Option] { options.shuffled() }
}
