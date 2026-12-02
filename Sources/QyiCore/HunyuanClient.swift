import Foundation

public enum TranslationError: LocalizedError, Equatable {
    case empty, tooLong, invalidReply, sensitive
    case http(Int, String)

    public var errorDescription: String? {
        switch self {
        case .empty: "请输入要翻译的文字。"
        case .tooLong: "每次最多翻译 5000 个字符，请缩短原文后重试。"
        case .invalidReply: "混元返回了无法读取的结果，请重新翻译。"
        case .sensitive: "混元未提供这段文字的译文。"
        case let .http(code, detail):
            detail.isEmpty ? "混元服务暂时不可用（HTTP \(code)）。" : "混元返回错误（\(code)）\n\(detail)"
        }
    }
}

public actor HunyuanClient {
    public static let characterLimit = 5000
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private struct LoginBody: Encodable { let deviceId: String }

    private struct LoginReply: Decodable {
        let userId: String
        let token: String
        let maxAge: Double?
    }

    private struct Credentials {
        let userID: String
        let token: String
        let expires: Date?
    }

    private struct TranslationBody: Encodable {
        let sourceText: String
        let sourceLanguage: String
        let targetLanguage: String
        let scene = "web_selection"
        let stream = false

        enum CodingKeys: String, CodingKey {
            case sourceText = "source_text"
            case sourceLanguage = "source_language"
            case targetLanguage = "target_language"
            case scene, stream
        }
    }

    private struct TranslationReply: Decodable {
        let translatedText: String?
        let isSensitive: Bool?
    }

    private struct ServiceError: Decodable { let message: String? }

    private struct RecentTranslation {
        let text: String
        let direction: Direction
        let result: String
    }

    private var recent: [RecentTranslation] = []
    static let cacheLimit = 16
    private let deviceID: String
    private let transport: Transport
    private var cached: Credentials?
    private var loginTask: Task<Credentials, Error>?

    public init(deviceID: String) {
        let session = URLSession(configuration: .ephemeral)
        self.init(deviceID: deviceID) { try await session.data(for: $0) }
    }

    init(deviceID: String, transport: @escaping Transport) {
        self.deviceID = deviceID
        self.transport = transport
    }

    public func translate(_ input: String, direction: Direction? = nil) async throws -> String {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw TranslationError.empty }
        guard text.unicodeScalars.count <= Self.characterLimit else { throw TranslationError.tooLong }
        let resolved = direction ?? .inferred(from: text)
        try Task.checkCancellation()
        if let hit = recent.last(where: { $0.text == text && $0.direction == resolved }) { return hit.result }
        let body = TranslationBody(sourceText: text, sourceLanguage: resolved.sourceCode, targetLanguage: resolved.targetCode)
        let result = try await translate(body, canRenew: true)
        try Task.checkCancellation()
        if result.utf8.count <= 65_536 {
            // Concurrent requests may finish with the same key. Keep only one entry.
            recent.removeAll { $0.text == text && $0.direction == resolved }
            if recent.count == Self.cacheLimit { recent.removeFirst() }
            recent.append(RecentTranslation(text: text, direction: resolved, result: result))
        }
        return result
    }

    private func translate(_ body: TranslationBody, canRenew: Bool) async throws -> String {
        try Task.checkCancellation()
        let auth = try await credentials()
        let reply: TranslationReply
        do {
            reply = try await post("v1/translate", body: body, auth: auth)
        } catch let error as TranslationError {
            guard case .http(401, _) = error else { throw error }
            if cached?.token == auth.token { cached = nil }
            guard canRenew else { throw error }
            return try await translate(body, canRenew: false)
        }
        guard reply.isSensitive != true else { throw TranslationError.sensitive }
        guard let text = reply.translatedText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { throw TranslationError.invalidReply }
        return text
    }

    private func credentials() async throws -> Credentials {
        if let cached, cached.expires.map({ $0 > Date() }) ?? true { return cached }
        if let loginTask { return try await loginTask.value }

        // A second translation can start while the first is still logging in.
        let task = Task {
            defer { loginTask = nil }
            let reply: LoginReply = try await post("login/anon", body: LoginBody(deviceId: deviceID))
            guard !reply.userId.isEmpty, !reply.token.isEmpty else { throw TranslationError.invalidReply }
            let expiry = reply.maxAge.flatMap { $0 > 0 ? Date().addingTimeInterval($0) : nil }
            let auth = Credentials(userID: reply.userId, token: reply.token, expires: expiry)
            cached = auth
            return auth
        }
        loginTask = task
        return try await task.value
    }

    private func post<Body: Encodable, Reply: Decodable>(_ path: String, body: Body, auth: Credentials? = nil) async throws -> Reply {
        try Task.checkCancellation()
        let baseURL = URL(string: "https://translate.hunyuan.tencent.com/api/")!
        var request = URLRequest(url: baseURL.appendingPathComponent(path), timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("pc_plugin", forHTTPHeaderField: "x-source")
        request.setValue(auth?.userID, forHTTPHeaderField: "x-id")
        request.setValue(auth?.token, forHTTPHeaderField: "x-token")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await transport(request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw TranslationError.invalidReply }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? decoder.decode(ServiceError.self, from: data))?.message ?? ""
            throw TranslationError.http(http.statusCode, String(detail.prefix(160)))
        }
        guard let decoded = try? decoder.decode(Reply.self, from: data) else { throw TranslationError.invalidReply }
        return decoded
    }
}
