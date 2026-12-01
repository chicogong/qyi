import Testing
@testable import QyiCore

@Test(arguments: [
    "hi", "Don't forget the release notes.", "Use the 中文 label in the sidebar.",
    "What does 你好 mean?", "Version 2.0 — ready!", "Café", "123.45% 🙂", ""
])
func detectsEnglishOrUsesDefault(_ input: String) {
    #expect(Direction.inferred(from: input) == .englishToChinese)
}

@Test(arguments: [
    "好", "會議改到週五下午。", "你好，世界！", "API 请求超时", "请更新 README.md",
    "修复 SwiftUI TextEditor 的 IME 问题", "2026 年见！", "𠮷"
])
func detectsChineseIncludingMixedTechnicalText(_ input: String) {
    #expect(Direction.inferred(from: input) == .chineseToEnglish)
}

@Test func breaksMixedLanguageTiesWithTheFirstScript() {
    #expect(Direction.inferred(from: "中文 hello world") == .chineseToEnglish)
    #expect(Direction.inferred(from: "hello world 中文") == .englishToChinese)
}
