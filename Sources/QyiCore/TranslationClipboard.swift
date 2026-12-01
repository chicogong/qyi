import AppKit

public enum TranslationClipboard {
    public static func text(from board: NSPasteboard) -> String? {
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        let parts = (board.pasteboardItems ?? []).compactMap { item -> String? in
            guard !item.types.contains(.fileURL), !item.types.contains(concealed) else { return nil }
            if let text = nonempty(item.string(forType: .string)) { return text }
            guard let rtf = item.data(forType: .rtf) else { return nil }
            return nonempty(NSAttributedString(rtf: rtf, documentAttributes: nil)?.string)
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    private static func nonempty(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }
}
