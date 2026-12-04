import Testing
import Combine
@testable import QyiCore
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

extension TranslationModel {
    convenience init(translateText: @escaping @Sendable (String, Direction) async throws -> String) {
        self.init(translate: { text, direction, _ in try await translateText(text, direction) },
                  lookup: { _ in throw TranslationError.noDictionaryEntry })
    }
}

@MainActor
@Test func streamingPublishesFirstTextFlushesWhenQuietAndDropsSupersededWork() async throws {
    struct Pending: Sendable {
        let progress: HunyuanClient.ProgressHandler
        let finish: CheckedContinuation<String, Error>
    }
    let (calls, signal) = AsyncStream<Pending>.makeStream()
    let model = TranslationModel(translate: { text, _, progress in
        if text == "new" { return "新的" }
        return try await withCheckedThrowingContinuation { signal.yield(Pending(progress: progress, finish: $0)) }
    }, lookup: { _ in throw TranslationError.noDictionaryEntry })
    var iterator = calls.makeAsyncIterator()
    model.translateIncoming("first")
    let request = try #require(model.request)
    let first = try #require(await iterator.next())
    await first.progress(.streamStarted)
    await first.progress(.append("第一"))
    #expect(model.phase == .streaming("第一"))
    await first.progress(.append("段"))
    #expect(model.phase == .streaming("第一"))
    try await Task.sleep(for: .milliseconds(150))
    #expect(model.phase == .streaming("第一段"))
    await first.progress(.append("旧缓冲"))
    model.translateIncoming("new")
    await model.request?.value
    await first.progress(.append("旧增量"))
    first.finish.resume(returning: "旧结果")
    await request.value
    try await Task.sleep(for: .milliseconds(125))
    #expect(model.phase == .result("新的"))
    model.translateIncoming("second")
    let second = try #require(await iterator.next())
    await second.progress(.streamStarted)
    model.cancelIfLoading()
    await second.progress(.append("关闭后到达"))
    second.finish.resume(returning: "关闭后结束")
    #expect(model.phase == .idle)
}

@MainActor
@Test func partialResponseIsReadableAndRefusalClearsIt() async {
    for problem in [TranslationError.incomplete, .sensitive] {
        let model = TranslationModel(translate: { _, _, progress in
            await progress(.streamStarted)
            await progress(.append("甲"))
            await progress(.append("乙"))
            throw problem
        }, lookup: { _ in throw TranslationError.noDictionaryEntry })
        var published: [String] = []
        let subscription = model.$phase.sink { phase in
            if let text = phase.text { published.append(text) }
        }
        model.translateIncoming("source")
        await model.request?.value
        subscription.cancel()
        if problem == .sensitive {
            #expect(!published.contains("甲乙"))
            #expect(model.phase == .error(problem.localizedDescription))
        } else {
            #expect(model.phase == .incomplete("甲乙", "译文未完成，请重新翻译。"))
        }
        #expect(model.canTranslate)
        #expect(!model.canLookUp)
    }
}

@MainActor
@Test func staleDictionaryFailureCannotReplaceNextSelection() async throws {
    let (calls, signal) = AsyncStream<CheckedContinuation<DictionaryEntry, Error>>.makeStream()
    let model = TranslationModel(translate: { text, _, _ in text }, lookup: { _ in
        try await withCheckedThrowingContinuation { signal.yield($0) }
    })
    model.translateIncoming("bank")
    await model.request?.value
    #expect(model.canLookUp)
    model.toggleLookup()
    var iterator = calls.makeAsyncIterator()
    let finish = try #require(await iterator.next())
    let old = model.lookupTask
    model.translateIncoming("book")
    await model.request?.value
    finish.resume(throwing: TranslationError.noDictionaryEntry)
    await old?.value
    #expect(model.phase == .result("book"))
    #expect(model.lookupState == .closed)
}

@MainActor
@Test func failedLookupRetainsQuickResultAndCanBeRetried() async {
    actor Dictionary {
        var calls = 0
        func lookup() throws -> DictionaryEntry {
            calls += 1
            if calls == 1 { throw TranslationError.noDictionaryEntry }
            return try DictionaryEntry(json: #"{"is_word":true,"senses":[{"definition":"岸"}]}"#)
        }
    }
    let dictionary = Dictionary()
    let model = TranslationModel(translate: { _, _, _ in "银行" }, lookup: { _ in try await dictionary.lookup() })
    model.translateIncoming("bank")
    await model.request?.value
    model.toggleLookup()
    await model.lookupTask?.value
    #expect(model.phase == .result("银行"))
    #expect(model.lookupState == .failed(TranslationError.noDictionaryEntry.localizedDescription))
    model.toggleLookup()
    await model.lookupTask?.value
    #expect(model.entry?.senses.first?.definition == "岸")
    model.toggleLookup()
    model.toggleLookup()
    #expect(model.lookupState == .open)
    #expect(await dictionary.calls == 2)
}

@MainActor
@Test func typingInAnIdleEditorKeepsItsLayoutUntilSubmission() async {
    let model = TranslationModel { _, _ in "译文" }
    let draft = model.requestID
    model.source = "ca"
    model.source = "cat"
    #expect(model.requestID == draft)
    model.translate()
    #expect(model.requestID != draft)
    await model.request?.value
    #expect(model.phase == .result("译文"))
}
