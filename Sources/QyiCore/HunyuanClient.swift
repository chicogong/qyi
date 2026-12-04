import Foundation

public enum TranslationError: LocalizedError, Equatable {
    case empty, tooLong, invalidReply, sensitive, incomplete, noDictionaryEntry
    case http(Int, String)

    public var errorDescription: String? {
        switch self {
        case .empty: "请输入要翻译的文字。"
        case .tooLong: "每次最多翻译 5000 个字符，请缩短原文后重试。"
        case .invalidReply: "混元返回了无法读取的结果，请重新翻译。"
        case .sensitive: "混元未提供这段文字的译文。"
        case .incomplete: "译文未完成，请重新翻译。"
        case .noDictionaryEntry: "暂时没有查到这个词的详细释义。"
        case let .http(code, detail):
            detail.isEmpty ? "混元服务暂时不可用（HTTP \(code)）。" : "混元返回错误（\(code)）\n\(detail)"
        }
    }
}

public enum TranslationProgress: Sendable {
    case streamStarted
    case append(String)
}

public actor HunyuanClient {
    public static let characterLimit = 5000
    public static let streamingThreshold = 500
    public typealias ProgressHandler = @Sendable (TranslationProgress) async -> Void
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private struct LoginBody: Encodable { let deviceId: String }
    private struct LoginReply: Decodable { let userId: String; let token: String; let maxAge: Double? }
    private struct Credentials { let userID: String; let token: String; let expires: Date? }

    private struct TranslationBody: Encodable {
        let sourceText: String
        let sourceLanguage: String
        let targetLanguage: String
        let scene: String
        var stream: Bool

        enum CodingKeys: String, CodingKey {
            case sourceText = "source_text", sourceLanguage = "source_language", targetLanguage = "target_language"
            case scene, stream
        }
    }

    private struct TranslationReply: Decodable { let translatedText: String?; let isSensitive: Bool? }
    private struct ServiceError: Decodable { let message: String? }
    private enum StreamFallback: Error { case beforeText }
    private enum Value { case translation(String), entry(DictionaryEntry) }
    private struct RecentResult {
        let text: String
        let direction: Direction
        let scene: String
        let value: Value
    }

    static let cacheLimit = 16
    private var recent: [RecentResult] = []
    private let deviceID: String
    private let session: URLSession
    private let transport: Transport
    private var cached: Credentials?
    private var loginTask: Task<Credentials, Error>?

    public init(deviceID: String, session: URLSession = URLSession(configuration: .ephemeral)) {
        self.init(deviceID: deviceID, session: session) { try await session.data(for: $0) }
    }

    init(deviceID: String, session: URLSession = URLSession(configuration: .ephemeral), transport: @escaping Transport) {
        self.deviceID = deviceID
        self.session = session
        self.transport = transport
    }

    public func translate(_ input: String, direction: Direction? = nil, onProgress: ProgressHandler? = nil) async throws -> String {
        let text = try validated(input)
        let resolved = direction ?? .inferred(from: text)
        let scene = "web_selection"
        if case let .translation(hit) = cachedValue(text, resolved, scene) { return hit }
        let stream = onProgress != nil && resolved == .englishToChinese && text.unicodeScalars.count >= Self.streamingThreshold
        let body = TranslationBody(sourceText: text, sourceLanguage: resolved.sourceCode, targetLanguage: resolved.targetCode,
                                   scene: scene, stream: stream)
        if stream { await onProgress?(.streamStarted) }
        let result = try await fetch(body, onProgress: onProgress)
        try Task.checkCancellation()
        remember(.translation(result), body: body, direction: resolved, size: result.utf8.count)
        return result
    }

    public func lookup(_ input: String) async throws -> DictionaryEntry {
        let text = try validated(input)
        let direction = Direction.englishToChinese
        guard DictionaryEntry.accepts(text, direction: direction) else { throw TranslationError.noDictionaryEntry }
        let scene = "web_selection_word"
        if case let .entry(hit) = cachedValue(text, direction, scene) { return hit }
        let body = TranslationBody(sourceText: text, sourceLanguage: direction.sourceCode, targetLanguage: direction.targetCode,
                                   scene: scene, stream: false)
        let raw = try await fetch(body, onProgress: nil)
        try Task.checkCancellation()
        let result = try DictionaryEntry(json: raw)
        remember(.entry(result), body: body, direction: direction, size: raw.utf8.count)
        return result
    }

    private func validated(_ input: String) throws -> String {
        try Task.checkCancellation()
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw TranslationError.empty }
        guard text.unicodeScalars.count <= Self.characterLimit else { throw TranslationError.tooLong }
        return text
    }

    private func cachedValue(_ text: String, _ direction: Direction, _ scene: String) -> Value? {
        recent.last { $0.text == text && $0.direction == direction && $0.scene == scene }?.value
    }

    private func remember(_ value: Value, body: TranslationBody, direction: Direction, size: Int) {
        guard size <= 65_536 else { return }
        recent.removeAll { $0.text == body.sourceText && $0.direction == direction && $0.scene == body.scene }
        if recent.count == Self.cacheLimit { recent.removeFirst() }
        recent.append(RecentResult(text: body.sourceText, direction: direction, scene: body.scene, value: value))
    }

    private func fetch(_ initial: TranslationBody, onProgress: ProgressHandler?) async throws -> String {
        var body = initial
        var canRenew = true
        while true {
            try Task.checkCancellation()
            let auth = try await credentials()
            try Task.checkCancellation()
            let request = try makeRequest("v1/translate", body: body, auth: auth, stream: body.stream)
            do {
                if body.stream, let onProgress { return try await streamed(request, onProgress: onProgress) }
                let (data, response) = try await transport(request)
                try Task.checkCancellation()
                try Self.validate(response, data: data)
                return try Self.translation(in: data)
            } catch TranslationError.http(401, let detail) {
                if cached?.token == auth.token { cached = nil }
                guard canRenew else { throw TranslationError.http(401, detail) }
                canRenew = false
            } catch StreamFallback.beforeText {
                body.stream = false
            }
        }
    }

    private func streamed(_ request: URLRequest, onProgress: ProgressHandler) async throws -> String {
        var text = ""
        do {
            let (bytes, response) = try await session.bytes(for: request)
            defer { bytes.task.cancel() }
            return try await withTaskCancellationHandler {
                guard let http = response as? HTTPURLResponse else { throw TranslationError.invalidReply }
                if [406, 415, 501].contains(http.statusCode) { throw StreamFallback.beforeText }
                if !(200..<300).contains(http.statusCode) || http.mimeType == "application/json" {
                    var data = Data()
                    for try await byte in bytes { data.append(byte) }
                    try Self.validate(http, data: data)
                    return try Self.translation(in: data)
                }
                guard http.mimeType == "text/event-stream" else { throw StreamFallback.beforeText }
                var decoder = TranslationEventStream()
                for try await byte in bytes {
                    guard let event = try decoder.consume(byte) else { continue }
                    try Task.checkCancellation()
                    if !event.text.isEmpty {
                        text += event.text
                        await onProgress(.append(event.text))
                    }
                    if event.end == .incomplete { throw TranslationError.incomplete }
                    if event.end == .stop {
                        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            throw TranslationError.invalidReply
                        }
                        return text
                    }
                }
                try Task.checkCancellation()
                if text.isEmpty { throw StreamFallback.beforeText }
                throw TranslationError.incomplete
            } onCancel: {
                bytes.task.cancel()
            }
        } catch let error as URLError {
            try Task.checkCancellation()
            if text.isEmpty, [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains(error.code) {
                throw StreamFallback.beforeText
            }
            throw error
        }
    }

    private func credentials() async throws -> Credentials {
        if let cached, cached.expires.map({ $0 > Date() }) ?? true { return cached }
        if let loginTask { return try await loginTask.value }
        let task = Task {
            defer { loginTask = nil }
            let request = try makeRequest("login/anon", body: LoginBody(deviceId: deviceID), auth: nil)
            let (data, response) = try await transport(request)
            try Self.validate(response, data: data)
            let reply: LoginReply = try Self.decode(data)
            guard !reply.userId.isEmpty, !reply.token.isEmpty else { throw TranslationError.invalidReply }
            let expiry = reply.maxAge.flatMap { $0 > 0 ? Date().addingTimeInterval($0) : nil }
            let auth = Credentials(userID: reply.userId, token: reply.token, expires: expiry)
            cached = auth
            return auth
        }
        loginTask = task
        return try await task.value
    }

    private func makeRequest<Body: Encodable>(_ path: String, body: Body, auth: Credentials?, stream: Bool = false) throws -> URLRequest {
        let baseURL = URL(string: "https://translate.hunyuan.tencent.com/api/")!
        var request = URLRequest(url: baseURL.appendingPathComponent(path), timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(stream ? "text/event-stream, application/json" : "application/json", forHTTPHeaderField: "Accept")
        request.setValue("pc_plugin", forHTTPHeaderField: "x-source")
        request.setValue(auth?.userID, forHTTPHeaderField: "x-id")
        request.setValue(auth?.token, forHTTPHeaderField: "x-token")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    private static func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw TranslationError.invalidReply }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONDecoder().decode(ServiceError.self, from: data))?.message ?? ""
            throw TranslationError.http(http.statusCode, String(detail.prefix(160)))
        }
    }

    private static func decode<T: Decodable>(_ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let decoded = try? decoder.decode(T.self, from: data) else { throw TranslationError.invalidReply }
        return decoded
    }

    private static func translation(in data: Data) throws -> String {
        let reply: TranslationReply = try decode(data)
        guard reply.isSensitive != true else { throw TranslationError.sensitive }
        guard let text = reply.translatedText?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            throw TranslationError.invalidReply
        }
        return text
    }
}
