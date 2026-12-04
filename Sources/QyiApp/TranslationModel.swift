import AppKit
import Combine
import QyiCore

@MainActor
final class TranslationModel: ObservableObject {
    enum Phase: Equatable {
        case idle, readingSelection, loading, streaming(String), result(String), incomplete(String, String), error(String)

        var text: String? {
            switch self {
            case let .result(text), let .incomplete(text, _): text
            case let .streaming(text): text.isEmpty ? nil : text
            default: nil
            }
        }
    }

    enum LookupState: Equatable {
        case closed, loading, open, failed(String)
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

    @Published private(set) var lookupState = LookupState.closed
    @Published var showsExamples = false
    private(set) var entry: DictionaryEntry?
    private(set) var requestID = UUID()
    private(set) var lookupTask: Task<Void, Never>?
    private var pendingText = ""
    private var flushTask: Task<Void, Never>?
    typealias Translate = @Sendable (String, Direction, @escaping HunyuanClient.ProgressHandler) async throws -> String
    private let translateText: Translate
    private let lookupWord: @Sendable (String) async throws -> DictionaryEntry
    private(set) var request: Task<Void, Never>?

    convenience init() {
        let key = "anonymousDeviceID"
        let deviceID = UserDefaults.standard.string(forKey: key) ?? UUID().uuidString
        UserDefaults.standard.set(deviceID, forKey: key)
        self.init(client: HunyuanClient(deviceID: deviceID))
    }

    convenience init(client: HunyuanClient) {
        self.init(translate: { text, direction, progress in
            try await client.translate(text, direction: direction, onProgress: progress)
        }, lookup: { try await client.lookup($0) })
    }

    init(translate: @escaping Translate, lookup: @escaping @Sendable (String) async throws -> DictionaryEntry) {
        translateText = translate
        lookupWord = lookup
    }

    var direction: Direction { manualDirection ?? detectedDirection }
    var sourceLanguage: String { direction == .englishToChinese ? "英语" : "中文" }
    var targetLanguage: String { direction == .englishToChinese ? "简体中文" : "英语" }
    var canTranslate: Bool { hasSourceText && request == nil && phase != .readingSelection }
    var canLookUp: Bool {
        guard case .result = phase else { return false }
        return DictionaryEntry.accepts(source, direction: direction)
    }

    func toggleLookup() {
        guard canLookUp, lookupState != .loading else { return }
        if lookupState == .open {
            lookupState = .closed
            if showsExamples { showsExamples = false }
            return
        }
        if entry != nil { lookupState = .open; return }
        let id = requestID
        let word = source
        lookupState = .loading
        lookupTask = Task {
            do {
                let value = try await lookupWord(word)
                guard requestID == id, !Task.isCancelled else { return }
                entry = value
                lookupState = .open
            } catch {
                guard requestID == id, !Task.isCancelled else { return }
                lookupState = .failed(error.localizedDescription)
            }
            lookupTask = nil
        }
    }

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
        reset(startingRequest: true)
        phase = .loading
        let input = source
        let selectedDirection = direction
        let id = requestID
        request = Task { [self] in
            do {
                let result = try await translateText(input, selectedDirection) { progress in
                    await self.receive(progress, id: id)
                }
                guard requestID == id, !Task.isCancelled else { return }
                discardBuffer()
                phase = .result(result)
            } catch {
                guard requestID == id, !Task.isCancelled else { return }
                if error as? TranslationError == .sensitive {
                    discardBuffer()
                    phase = .error(error.localizedDescription)
                } else if case let .streaming(visible) = phase, !visible.isEmpty {
                    let partial = visible + pendingText
                    discardBuffer()
                    phase = .incomplete(partial, TranslationError.incomplete.localizedDescription)
                } else if let urlError = error as? URLError {
                    phase = .error(urlError.code == .timedOut ? "翻译超时，请再试一次。" : "无法连接到混元翻译，请检查网络后重试。")
                } else {
                    phase = .error(error.localizedDescription)
                }
            }
            request = nil
        }
    }

    private func receive(_ progress: TranslationProgress, id: UUID) {
        guard requestID == id, !Task.isCancelled else { return }
        switch progress {
        case .streamStarted:
            phase = .streaming("")
        case let .append(delta):
            guard case let .streaming(visible) = phase, !delta.isEmpty else { return }
            if visible.isEmpty { phase = .streaming(delta); return }
            pendingText += delta
            guard flushTask == nil else { return }
            flushTask = Task {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, requestID == id else { return }
                flush()
            }
        }
    }

    private func flush() {
        if !pendingText.isEmpty, case let .streaming(text) = phase {
            phase = .streaming(text + pendingText)
        }
        discardBuffer()
    }

    private func discardBuffer() {
        flushTask?.cancel()
        flushTask = nil
        pendingText = ""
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
        if request != nil { reset() }
        lookupTask?.cancel()
        lookupTask = nil
        if lookupState == .loading { lookupState = .closed }
    }

    func setSelectionAccess(_ granted: Bool) {
        hasSelectionAccess = granted
    }

    func prepareForInput() {
        if inputSource != nil { inputSource = nil }
        // Keep an unfinished draft. A new empty invocation replaces the previous translation.
        switch phase {
        case .result, .incomplete, .streaming, .loading: source = ""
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

    private func reset(startingRequest: Bool = false) {
        // Ordinary edits to an idle draft retain the editor's layout and input session.
        guard startingRequest || phase != .idle || request != nil || lookupTask != nil else { return }
        requestID = UUID()
        discardBuffer()
        lookupTask?.cancel()
        lookupTask = nil
        entry = nil
        if showsExamples { showsExamples = false }
        if lookupState != .closed { lookupState = .closed }
        request?.cancel()
        request = nil
        if phase != .idle { phase = .idle }
        if copied { copied = false }
    }
}
