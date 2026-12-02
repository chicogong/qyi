import AppKit
import Combine
import QyiCore

@MainActor
final class TranslationModel: ObservableObject {
    enum Phase: Equatable {
        case idle, readingSelection, loading, result(String), error(String)
    }

    @Published var source = "" {
        didSet {
            guard oldValue != source else { return }
            reset()
            if inputSource != nil { inputSource = nil }
            let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
            hasSourceText = !trimmed.isEmpty
            if !hasSourceText, manualDirection != nil { manualDirection = nil }
            let direction = Direction.inferred(from: trimmed)
            if direction != detectedDirection { detectedDirection = direction }
        }
    }
    @Published private(set) var inputSource: TextSource?
    private var hasSourceText = false
    @Published private var detectedDirection = Direction.englishToChinese
    @Published private(set) var manualDirection: Direction?
    @Published private(set) var phase = Phase.idle
    @Published private(set) var copied = false
    @Published var shortcut: TranslationShortcut?
    @Published private(set) var hasSelectionAccess = false
    @Published var usesServiceShortcut = false

    private let translateText: @Sendable (String, Direction) async throws -> String
    private(set) var request: Task<Void, Never>?

    convenience init() {
        let key = "anonymousDeviceID"
        let deviceID = UserDefaults.standard.string(forKey: key) ?? UUID().uuidString
        UserDefaults.standard.set(deviceID, forKey: key)
        let client = HunyuanClient(deviceID: deviceID)
        self.init { text, direction in try await client.translate(text, direction: direction) }
    }

    init(translateText: @escaping @Sendable (String, Direction) async throws -> String) {
        self.translateText = translateText
    }

    var direction: Direction { manualDirection ?? detectedDirection }
    var sourceLanguage: String { direction == .englishToChinese ? "英语" : "中文" }
    var targetLanguage: String { direction == .englishToChinese ? "简体中文" : "英语" }
    var canTranslate: Bool { hasSourceText && phase != .loading && phase != .readingSelection }

    func translateIncoming(_ text: String?, fixedDirection: Direction? = nil, from origin: TextSource? = nil) {
        let input = text ?? ""
        let previousDirection = direction
        source = input
        if inputSource != origin { inputSource = origin }
        if manualDirection != fixedDirection { manualDirection = fixedDirection }
        if direction != previousDirection || phase == .readingSelection { reset() }
        guard hasSourceText else {
            phase = .error("没有读到文字，请在上方输入或粘贴原文。")
            return
        }
        translate()
    }

    func translate() {
        guard canTranslate else { return }
        reset()
        phase = .loading
        let input = source
        let selectedDirection = direction
        request = Task {
            do {
                let result = try await translateText(input, selectedDirection)
                guard !Task.isCancelled else { return }
                phase = .result(result)
            } catch {
                guard !Task.isCancelled else { return }
                if let urlError = error as? URLError {
                    phase = .error(urlError.code == .timedOut ? "翻译超时，请再试一次。" : "无法连接到混元翻译，请检查网络后重试。")
                } else {
                    phase = .error(error.localizedDescription)
                }
            }
            request = nil
        }
    }

    func swap() {
        let reversed = direction.reversed
        let previous = phase
        let original = source
        reset()
        if case let .result(text) = previous {
            source = text
            phase = .result(original)
        }
        manualDirection = reversed
    }

    func resumeAutomaticDirection() {
        let previous = direction
        manualDirection = nil
        if direction != previous { reset() }
    }

    func copyResult() {
        guard case let .result(text) = phase else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        copied = pasteboard.setString(text, forType: .string)
    }

    func cancelIfLoading() {
        if phase == .loading { reset() }
    }

    func setSelectionAccess(_ granted: Bool) {
        hasSelectionAccess = granted
    }

    func prepareForInput() {
        if inputSource != nil { inputSource = nil }
        // Keep an unfinished draft. A new empty invocation replaces the previous translation.
        switch phase {
        case .result, .loading: source = ""
        case .readingSelection, .error: reset()
        case .idle: break
        }
    }

    func beginSelectionRead() {
        prepareForInput()
        phase = .readingSelection
    }

    func endSelectionRead() {
        if phase == .readingSelection { reset() }
    }

    private func reset() {
        request?.cancel()
        request = nil
        if phase != .idle { phase = .idle }
        if copied { copied = false }
    }
}
