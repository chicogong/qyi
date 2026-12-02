import Foundation

public enum SourceSelection: Equatable, Sendable {
    case text(String), none, permissionNeeded, unavailable
}

public enum TextSource: Equatable, Sendable {
    case selection, clipboard
}

public enum ShortcutInput: Equatable, Sendable {
    case text(String, from: TextSource)
    case manual

    /// Read the pasteboard only when the selection didn't supply text.
    public static func resolve(_ selection: SourceSelection, clipboard: () -> String?) -> Self {
        switch selection {
        case .text(let text) where !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            return .text(text, from: .selection)
        case .unavailable:
            // Protected inputs and interrupted copies must not send an unrelated pasteboard.
            return .manual
        case .text, .none, .permissionNeeded:
            guard let text = clipboard(), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .manual
            }
            return .text(text, from: .clipboard)
        }
    }
}
