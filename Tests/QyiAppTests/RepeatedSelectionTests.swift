import Testing
@testable import QyiApp

@MainActor
@Test func replacingASelectionClearsItsResultAndUpdatesTheOpenPanel() async {
    let model = TranslationModel { text, _ in
        ["cup": "杯子", "umbrella": "雨伞"][text]!
    }
    model.translateIncoming("cup", from: .selection)
    await model.request?.value
    #expect(model.phase == .result("杯子"))

    model.beginSelectionRead()
    #expect(model.source.isEmpty)
    #expect(model.inputSource == nil)
    #expect(model.phase == .readingSelection)
    model.translateIncoming("umbrella", from: .selection)
    await model.request?.value
    #expect(model.source == "umbrella")
    #expect(model.inputSource == .selection)
    #expect(model.phase == .result("雨伞"))
}

@MainActor
@Test func lateReplyCannotReplaceTheNextSelection() async throws {
    // Keep the first response pending, even after the transport is cancelled.
    let (started, signal) = AsyncStream<CheckedContinuation<String, Never>>.makeStream()
    let model = TranslationModel { text, _ in
        if text == "cup" {
            return await withCheckedContinuation { signal.yield($0) }
        }
        return "雨伞"
    }
    model.translateIncoming("cup", from: .selection)
    let first = try #require(model.request)
    var iterator = started.makeAsyncIterator()
    let delayedReply = try #require(await iterator.next())
    model.beginSelectionRead()
    model.translateIncoming("umbrella", from: .selection)
    await model.request?.value
    delayedReply.resume(returning: "杯子")
    await first.value
    #expect(model.source == "umbrella")
    #expect(model.phase == .result("雨伞"))
}

@MainActor
@Test func interruptedReadPreservesAnUnsubmittedDraft() {
    let model = TranslationModel { _, _ in "译文" }
    model.source = "unfinished"
    model.beginSelectionRead()
    model.endSelectionRead()
    #expect(model.source == "unfinished")
    #expect(model.phase == .idle)
    #expect(model.canTranslate)
}
