import Foundation
import Testing
@testable import QyiCore

private let login = (200, #"{"userId":"fixture-user","token":"first","maxAge":0}"#)
private let renewed = (200, #"{"userId":"fixture-user","token":"second","maxAge":0}"#)
private let success = (200, #"{"translated_text":"你好","is_sensitive":false}"#)
private let denied = (401, #"{"message":"expired"}"#)

private actor MockService {
    private var replies: [(Int, String)]
    private(set) var requests: [URLRequest] = []

    init(_ replies: [(Int, String)]) { self.replies = replies }

    nonisolated func client(deviceID: String = "test") -> HunyuanClient {
        HunyuanClient(deviceID: deviceID) { try await self.send($0) }
    }

    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        guard !replies.isEmpty else { throw URLError(.badServerResponse) }
        let (status, body) = replies.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}

private func json(_ request: URLRequest) throws -> [String: Any] {
    let data = try #require(request.httpBody)
    let object = try JSONSerialization.jsonObject(with: data)
    return try #require(object as? [String: Any])
}

@Test func defaultDirectionAndSessionReuse() async throws {
    let service = MockService([login, success, success])
    let client = service.client(deviceID: "device-for-test")
    #expect(try await client.translate("  Hello  ") == "你好")
    _ = try await client.translate("你好", direction: .chineseToEnglish)

    let requests = await service.requests
    #expect(requests.map { $0.url?.path } == ["/api/login/anon", "/api/v1/translate", "/api/v1/translate"])
    #expect(requests.allSatisfy { $0.httpMethod == "POST" && $0.value(forHTTPHeaderField: "x-source") == "pc_plugin" })
    #expect(try json(requests[0])["deviceId"] as? String == "device-for-test")
    #expect(requests[0].value(forHTTPHeaderField: "x-token") == nil)
    #expect(requests[1].value(forHTTPHeaderField: "x-id") == "fixture-user")
    #expect(requests[1].value(forHTTPHeaderField: "x-token") == "first")
    let body = try json(requests[1])
    #expect(body["source_text"] as? String == "Hello")
    #expect(body["source_language"] as? String == "en")
    #expect(body["target_language"] as? String == "zh")
    #expect(body["scene"] as? String == "web_selection")
    #expect(body["stream"] as? Bool == false)
    let reverse = try json(requests[2])
    #expect(reverse["source_language"] as? String == "zh" && reverse["target_language"] as? String == "en")
}

@Test func emptyAndOversizedInputsStayLocal() async {
    let service = MockService([])
    let client = service.client()
    await #expect(throws: TranslationError.empty) { try await client.translate("  \n \t ") }
    await #expect(throws: TranslationError.tooLong) { try await client.translate(String(repeating: "字", count: 5001)) }
    #expect(await service.requests.isEmpty)
}

@Test func detectsDirectionForEachRequestAndHonorsAnOverride() async throws {
    let service = MockService([login, success, success, success])
    let client = service.client()
    _ = try await client.translate("会议推迟了")
    _ = try await client.translate("Please check the calendar.")
    _ = try await client.translate("会议推迟了", direction: .englishToChinese)
    let requests = await service.requests.dropFirst()
    let bodies = try requests.map(json)
    #expect(bodies.compactMap { $0["source_language"] as? String } == ["zh", "en", "en"])
    #expect(bodies.compactMap { $0["target_language"] as? String } == ["en", "zh", "zh"])
}

@Test func exactLengthLimit() async throws {
    let service = MockService([login, success])
    let client = service.client()
    #expect(try await client.translate(String(repeating: "A", count: 5000)) == "你好")
}

@Test func overlappingTranslationsShareLogin() async throws {
    let service = MockService([login, success, success])
    let client = service.client()
    async let first = client.translate("Morning")
    async let second = client.translate("Evening")
    let results = try await [first, second]
    #expect(results == ["你好", "你好"])
    let paths = await service.requests.map { $0.url?.path }
    #expect(paths == ["/api/login/anon", "/api/v1/translate", "/api/v1/translate"])
}

@Test func expiredSessionRenewsOnceWithSameDevice() async throws {
    let service = MockService([login, denied, renewed, success])
    let client = service.client(deviceID: "same-device")
    #expect(try await client.translate("Hello") == "你好")
    let requests = await service.requests
    #expect(try json(requests[0])["deviceId"] as? String == "same-device")
    #expect(try json(requests[2])["deviceId"] as? String == "same-device")
    #expect(requests[3].value(forHTTPHeaderField: "x-token") == "second")
    let firstBody = try json(requests[1]) as NSDictionary
    let retriedBody = try json(requests[3]) as NSDictionary
    #expect(firstBody == retriedBody)
}

@Test func repeatedUnauthorizedStops() async {
    let service = MockService([login, denied, renewed, denied])
    let client = service.client()
    await #expect(throws: TranslationError.http(401, "expired")) { try await client.translate("Hello") }
    #expect(await service.requests.count == 4)
}

@Test func invalidLoginDoesNotSendText() async {
    let service = MockService([(200, #"{"userId":"fixture","token":""}"#)])
    let client = service.client()
    await #expect(throws: TranslationError.invalidReply) { try await client.translate("Hello") }
    #expect(await service.requests.count == 1)
}

@Test func malformedAndSensitiveResponses() async {
    let service = MockService([login, (200, "broken"), (200, #"{"translated_text":" "}"#), (200, #"{"is_sensitive":true}"#)])
    let client = service.client()
    await #expect(throws: TranslationError.invalidReply) { try await client.translate("Hello") }
    await #expect(throws: TranslationError.invalidReply) { try await client.translate("Hello") }
    await #expect(throws: TranslationError.sensitive) { try await client.translate("Hello") }
}

@Test func serviceErrorIsReportedWithoutRetry() async {
    let service = MockService([login, (429, #"{"message":"请稍后重试"}"#)])
    let client = service.client()
    await #expect(throws: TranslationError.http(429, "请稍后重试")) { try await client.translate("Hello") }
    #expect(await service.requests.count == 2)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["QYI_LIVE_TEST"] == "1"))
func liveTranslationInBothDirections() async throws {
    let client = HunyuanClient(deviceID: UUID().uuidString)
    let chinese = try await client.translate("The moon orbits the Earth.")
    #expect(chinese.contains("月") && chinese.contains("地球"))
    let english = try await client.translate("月亮围绕地球运行。").lowercased()
    #expect(english.contains("moon") && english.contains("earth"))
}

@Test func repeatedTranslationUsesMemoryAndRespectsDirection() async throws {
    let service = MockService([login, success, success, (200, #"{"translated_text":"reverse"}"#)])
    let client = service.client()
    _ = try await client.translate("Hello", direction: .englishToChinese)
    _ = try await client.translate("Goodbye", direction: .englishToChinese)
    #expect(try await client.translate("  Hello\n", direction: .englishToChinese) == "你好")
    #expect(try await client.translate("Hello", direction: .chineseToEnglish) == "reverse")
    #expect(await service.requests.count == 4)
}

@Test func boundedCacheEvictsOldTranslationsAndRetriesErrors() async throws {
    let count = HunyuanClient.cacheLimit
    let service = MockService([login, (429, #"{"message":"retry"}"#)] + Array(repeating: success, count: count + 2))
    let client = service.client()
    await #expect(throws: TranslationError.http(429, "retry")) { try await client.translate("entry 0") }
    for i in 0...count { _ = try await client.translate("entry \(i)") }
    _ = try await client.translate("entry \(count)")
    _ = try await client.translate("entry 0")
    #expect(await service.requests.count == count + 4)
}

@Test func wordDetailsAreLazyAndCachedSeparatelyFromQuickTranslation() async throws {
    let inner = #"{"is_word":true,"senses":[{"definition":"金融机构"}]}"#
    let entryReply = String(decoding: try JSONEncoder().encode(["translated_text": inner]), as: UTF8.self)
    let service = MockService([login, success, (200, entryReply)])
    let client = service.client()
    _ = try await client.translate("bank")
    #expect(await service.requests.count == 2)
    #expect(try await client.lookup("bank").senses.first?.definition == "金融机构")
    _ = try await client.translate("bank")
    _ = try await client.lookup("  bank ")
    let requests = await service.requests
    #expect(requests.count == 3)
    #expect(try json(requests[1])["scene"] as? String == "web_selection")
    #expect(try json(requests[2])["scene"] as? String == "web_selection_word")
}
