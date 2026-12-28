import Foundation

struct Question: Serializable, Identifiable {
    struct Option: Serializable, Identifiable {
        let id: String
        let text: String
        let isCorrect: Bool

        var content: TextContent {
            let arabic = text.range(of: #"\p{Arabic}"#, options: .regularExpression) != nil
                && text.range(of: #"[\p{Latin}\p{Cyrillic}]"#, options: .regularExpression) == nil
            return TextContent(title: nil, texts: [text], footer: nil, style: arabic ? "arabic" : nil)
        }
    }

    let id: String
    let context: [ContentModel]?
    let prompt: [ContentModel]
    let explanation: [ContentModel]?
    let options: [Option]

    private enum CodingKeys: String, CodingKey { case id, context, prompt, explanation, options }
}

extension Question {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id),
                  context: try c.decodePresent([ContentModel].self, forKey: .context),
                  prompt: try c.decode([ContentModel].self, forKey: .prompt),
                  explanation: try c.decodePresent([ContentModel].self, forKey: .explanation),
                  options: try c.decode([Option].self, forKey: .options))
    }
}
