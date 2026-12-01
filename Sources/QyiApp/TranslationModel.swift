import AppKit
import Combine
import QyiCore

@MainActor
final class TranslationModel: ObservableObject {
    enum Phase: Equatable {
        case idle, loading, result(String), error(String)
    }

    @Published var source = "" {
        didSet { if oldValue != source { reset() } }
    }
    @Published private(set) var direction = Direction.englishToChinese
    @Published private(set) var phase = Phase.idle
    @Published private(set) var copied = false
    @Published var shortcut: TranslationShortcut?

    private let client: HunyuanClient
    private var request: Task<Void, Never>?

    init() {
        let key = "anonymousDeviceID"
        let deviceID = UserDefaults.standard.string(forKey: key) ?? UUID().uuidString
        UserDefaults.standard.set(deviceID, forKey: key)
        client = HunyuanClient(deviceID: deviceID)
    }

    var sourceLanguage: String { direction == .englishToChinese ? "英语" : "简体中文" }
    var targetLanguage: String { direction == .englishToChinese ? "简体中文" : "英语" }
    var canTranslate: Bool { !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && phase != .loading }

    func translateToChinese(_ text: String?) {
        let input = text ?? ""
        if direction == .englishToChinese, source == input {
            if case .result = phase { return }
            if phase == .loading { return }
        }
        reset()
        direction = .englishToChinese
        source = input
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            phase = .error("没有读到文字，请在上方输入或粘贴英文。")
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
                let result = try await client.translate(input, direction: selectedDirection)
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
        let previous = phase
        let original = source
        reset()
        direction = direction.reversed
        if case let .result(text) = previous {
            source = text
            phase = .result(original)
        }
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

    private func reset() {
        request?.cancel()
        request = nil
        phase = .idle
        copied = false
    }
}
