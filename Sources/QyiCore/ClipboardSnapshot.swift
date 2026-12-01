import AppKit

public struct ClipboardSnapshot {
    public let changeCount: Int
    private let items: [NSPasteboardItem]

    public init?(from board: NSPasteboard) {
        let before = board.changeCount
        var saved: [NSPasteboardItem] = []
        for original in board.pasteboardItems ?? [] {
            let copy = NSPasteboardItem()
            for type in original.types {
                // Materialize promised representations while their owner is current.
                guard let data = original.data(forType: type), copy.setData(data, forType: type) else { return nil }
            }
            saved.append(copy)
        }
        guard board.changeCount == before else { return nil }
        changeCount = before
        items = saved
    }

    public func restore(to board: NSPasteboard, replacing generation: Int) -> Bool {
        guard board.changeCount == generation else { return false }
        board.clearContents()
        return items.isEmpty || board.writeObjects(items)
    }
}
