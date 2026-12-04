import Foundation

public struct DictionaryEntry: Equatable, Sendable {
    public struct Sense: Equatable, Sendable {
        public let partOfSpeech: String?
        public let definition: String
        public let example: Example?
    }

    public struct Example: Equatable, Sendable {
        public let sourceText: String
        public let translatedText: String
    }

    public let pronunciation: String?
    public let senses: [Sense]

    public static func accepts(_ input: String, direction: Direction) -> Bool {
        guard direction == .englishToChinese else { return false }
        let word = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return word.range(of: #"^[A-Za-z]+(?:[-'’][A-Za-z]+)*\z"#, options: .regularExpression) != nil
    }

    init(json: String) throws {
        struct Reply: Decodable {
            struct Pronunciation: Decodable { let text: String? }
            struct POS: Decodable { let label: String?; let code: String? }
            struct Pair: Decodable { let sourceText: String?; let translatedText: String? }
            struct Meaning: Decodable {
                let pos: POS?
                let definition: String?
                let example: Pair?
            }
            let isWord: Bool
            let pronunciation: Pronunciation?
            let senses: [Meaning]?
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let reply = try? decoder.decode(Reply.self, from: Data(json.utf8)), reply.isWord else {
            throw TranslationError.noDictionaryEntry
        }
        pronunciation = reply.pronunciation?.text.nonblank
        senses = (reply.senses ?? []).compactMap { meaning in
            guard let definition = meaning.definition.nonblank else { return nil }
            var example: Example?
            if let pair = meaning.example, let source = pair.sourceText.nonblank,
               let target = pair.translatedText.nonblank {
                example = Example(sourceText: source, translatedText: target)
            }
            return Sense(partOfSpeech: meaning.pos?.label.nonblank ?? meaning.pos?.code.nonblank,
                         definition: definition, example: example)
        }
        guard !senses.isEmpty else { throw TranslationError.noDictionaryEntry }
    }
}

private extension Optional where Wrapped == String {
    var nonblank: String? {
        guard let value = self?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
}
