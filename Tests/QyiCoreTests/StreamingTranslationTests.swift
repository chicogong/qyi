import Foundation
import Testing
@testable import QyiCore

private final class FixtureProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var dataBody = request.httpBody ?? Data()
        if let input = request.httpBodyStream, dataBody.isEmpty {
            input.open()
            defer { input.close() }
            var buffer = [UInt8](repeating: 0, count: 2048)
            while true {
                let count = input.read(&buffer, maxLength: buffer.count)
                guard count > 0 else { break }
                dataBody.append(contentsOf: buffer.prefix(count))
            }
        }
        let body = (try? JSONSerialization.jsonObject(with: dataBody)) as? [String: Any] ?? [:]
        let text = body["source_text"] as? String ?? ""
        var status = 200
        var mime = "application/json"
        var payload = #"{"translated_text":"普通结果"}"#
        if request.url?.path.hasSuffix("/anon") == true {
            payload = #"{"userId":"fixture","token":"fixture"}"#
        } else if body["scene"] as? String == "web_selection_word" {
            let raw = #"{"is_word":true,"senses":[{"definition":"岸","pos":{"label":"n."},"example":{"source_text":"a bank","translated_text":"河岸"}},{"definition":"  "},{"definition":"金融机构","example":{"source_text":"unpaired"}}]}"#
            payload = String(decoding: try! JSONEncoder().encode(["translated_text":raw]), as: UTF8.self)
        } else if body["stream"] as? Bool == true {
            mime = "text/event-stream"
            let chunk = #"data: {"choices":[{"delta":{"content":"河岸"}}]}"# + "\r\n\r\n"
            if text.hasPrefix("disconnect-before") {
                client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
                return
            }
            if text.hasPrefix("JSON") { mime = "application/json" }
            else if text.hasPrefix("unsupported") { status = 415 }
            else if text.hasPrefix("denied") { status = 429 }
            else if text.hasPrefix("interrupted") { payload = chunk }
            else if text.hasPrefix("filtered") { payload = chunk + "data: {\"is_sensitive\":true}\n\n" }
            else if text.hasPrefix("truncated") { payload = chunk + "data: {\"choices\":[{\"finish_reason\":\"length\"}]}\n\n" }
            else { payload = ": heartbeat\r\n\r\ndata: {\"choices\":[]}\n\n" + chunk + chunk + "data: [DONE]\n\n" }
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": mime])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let data = Data(payload.utf8)
        for start in stride(from: 0, to: data.count, by: 5) {
            client?.urlProtocol(self, didLoad: data.subdata(in: start..<min(start + 5, data.count)))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

private actor Updates {
    var text = ""
    var starts = 0
    func record(_ update: TranslationProgress) {
        switch update {
        case .streamStarted: starts += 1
        case let .append(delta): text += delta
        }
    }
}

private func fixtureClient() -> HunyuanClient {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [FixtureProtocol.self]
    return HunyuanClient(deviceID: "fixture", session: URLSession(configuration: config))
}

@Test func lookupRecognizesSingleWordsAndDecodesNestedMeanings() async throws {
    for word in [" bank\n", "BANK", "don't", "well-known", "can’t"] {
        #expect(DictionaryEntry.accepts(word, direction: .englishToChinese))
    }
    for word in ["", "x y", "bank.com", "https://bank", "87", "银行", "-word", "word-"] {
        #expect(!DictionaryEntry.accepts(word, direction: .englishToChinese))
    }
    #expect(!DictionaryEntry.accepts("bank", direction: .chineseToEnglish))
    let client = fixtureClient()
    #expect(try await client.translate("bank") == "普通结果")
    let entry = try await client.lookup("bank")
    #expect(entry.senses.count == 2)
    #expect(entry.senses.first?.example?.translatedText == "河岸")
    #expect(entry.senses.last?.example == nil)
    #expect(try await client.lookup("bank") == entry)
    for raw in ["{}", #"{"is_word":false,"senses":[{"definition":"岸"}]}"#, #"{"is_word":true,"senses":[]}"#] {
        #expect(throws: TranslationError.noDictionaryEntry) { try DictionaryEntry(json: raw) }
    }
}

@Test func streamThresholdCompletionDirectionAndCache() async throws {
    let client = fixtureClient()
    let seen = Updates()
    let progress: HunyuanClient.ProgressHandler = { await seen.record($0) }
    for size in [499, 500, 5000] {
        let input = String(repeating: "A", count: size)
        let result = try await client.translate(input, direction: .englishToChinese, onProgress: progress)
        #expect(result == (size < 500 ? "普通结果" : "河岸河岸"))
        #expect(try await client.translate(input, direction: .englishToChinese, onProgress: progress) == result)
    }
    #expect(try await client.translate(String(repeating: "中", count: 500), onProgress: progress) == "普通结果")
    await #expect(throws: TranslationError.tooLong) {
        try await client.translate(String(repeating: "A", count: 5001), onProgress: progress)
    }
    #expect(await seen.starts == 2)
    #expect(await seen.text == "河岸河岸河岸河岸")
}

@Test func streamingHandlesJSONFallbackRefusalsAndBrokenEnds() async throws {
    let client = fixtureClient()
    let suffix = String(repeating: " real text", count: 70)
    let seen = Updates()
    let progress: HunyuanClient.ProgressHandler = { await seen.record($0) }
    for mode in ["JSON", "unsupported", "disconnect-before"] {
        #expect(try await client.translate(mode + suffix, onProgress: progress) == "普通结果")
    }
    for mode in ["interrupted", "truncated", "interrupted"] {
        await #expect(throws: TranslationError.incomplete) {
            try await client.translate(mode + suffix, onProgress: progress)
        }
    }
    await #expect(throws: TranslationError.sensitive) { try await client.translate("filtered" + suffix, onProgress: progress) }
    await #expect(throws: TranslationError.http(429, "")) { try await client.translate("denied" + suffix, onProgress: progress) }
    #expect(await seen.text == "河岸河岸河岸河岸")
}

@Test func SSEUsesRecordBoundariesAndIgnoresEmptyEvents() throws {
    let wire = ": comment\r\n\r\nevent: message\rdata: {\"choices\":\rdata: [{\"delta\":{\"content\":\"译😀\"},\"finish_reason\":\"stop\"}]}\r\r"
    var parser = TranslationEventStream()
    let events = try wire.utf8.compactMap { try parser.consume($0) }
    #expect(events.count == 1)
    #expect(events.first?.text == "译😀")
    #expect(events.first?.end == .stop)
}
