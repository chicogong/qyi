public enum Direction: Sendable {
    case englishToChinese, chineseToEnglish

    public var reversed: Self { self == .englishToChinese ? .chineseToEnglish : .englishToChinese }
    var sourceCode: String { self == .englishToChinese ? "en" : "zh" }
    var targetCode: String { reversed.sourceCode }

    public static func inferred(from text: String) -> Self {
        var first: Self?
        var ideographs = 0
        var words = 0
        var insideWord = false

        // Count a product name in a Chinese sentence as a single word,
        // regardless of how many Latin letters it contains.
        for scalar in text.unicodeScalars.prefix(HunyuanClient.characterLimit) {
            if scalar.properties.isIdeographic {
                first = first ?? .chineseToEnglish
                ideographs += 1
                insideWord = false
            } else if scalar.properties.isAlphabetic {
                first = first ?? .englishToChinese
                if !insideWord { words += 1 }
                insideWord = true
            } else if !scalar.properties.isGraphemeExtend, scalar.properties.numericType == nil,
                      scalar != "'", scalar != "’", scalar != "_" {
                insideWord = false
            }
        }

        if ideographs == words { return first ?? .englishToChinese }
        return ideographs > words ? .chineseToEnglish : .englishToChinese
    }
}
