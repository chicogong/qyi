import Foundation

/// Decodes complete SSE records. Line and UTF-8 boundaries may cross network reads.
struct TranslationEventStream {
    struct Event {
        let text: String
        enum End { case stop, incomplete }
        let end: End?
    }

    private var line: [UInt8] = []
    private var data: [String] = []
    private var eventType = ""
    private var afterCR = false

    mutating func consume(_ byte: UInt8) throws -> Event? {
        if afterCR {
            afterCR = false
            if byte == 10 { return nil }
        }
        guard byte == 10 || byte == 13 else {
            line.append(byte)
            return nil
        }
        afterCR = byte == 13
        if line.isEmpty {
            defer { data.removeAll(keepingCapacity: true); eventType = "" }
            guard !data.isEmpty else { return nil }
            return try Self.decode(data.joined(separator: "\n"), eventType: eventType)
        }
        defer { line.removeAll(keepingCapacity: true) }
        guard let field = String(bytes: line, encoding: .utf8) else { throw TranslationError.invalidReply }
        if field.hasPrefix("data:") {
            var value = field.dropFirst(5)
            if value.first == " " { value = value.dropFirst() }
            data.append(String(value))
        } else if field.hasPrefix("event:") {
            eventType = field.dropFirst(6).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    private static func decode(_ data: String, eventType: String) throws -> Event? {
        struct Packet: Decodable {
            struct Choice: Decodable {
                struct Delta: Decodable { let content: String? }
                let delta: Delta?
                let finishReason: String?
                enum CodingKeys: String, CodingKey {
                    case delta, finishReason = "finish_reason"
                }
            }
            let isSensitive: Bool?
            enum CodingKeys: String, CodingKey {
                case isSensitive = "is_sensitive", choices, error
            }
            let choices: [Choice]?
            let error: ErrorMessage?
            struct ErrorMessage: Decodable { let message: String? }
        }
        if data == "[DONE]", eventType != "error" { return Event(text: "", end: .stop) }
        guard let packet = try? JSONDecoder().decode(Packet.self, from: Data(data.utf8)) else {
            throw TranslationError.invalidReply
        }
        let choice = packet.choices?.first
        if packet.isSensitive == true || choice?.finishReason == "content_filter" { throw TranslationError.sensitive }
        guard eventType != "error", packet.error == nil else { throw TranslationError.invalidReply }
        guard let choice else { return nil }
        let end: Event.End?
        switch choice.finishReason {
        case nil, "": end = nil
        case "stop": end = .stop
        default: end = .incomplete
        }
        return Event(text: choice.delta?.content ?? "", end: end)
    }
}
