import AppKit
import Testing
@testable import QyiCore

@Test func restoresClipboardItemsAndTheirRepresentations() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let first = NSPasteboardItem()
    first.setString("old text", forType: .string)
    first.setString("<b>old text</b>", forType: .html)
    let custom = NSPasteboard.PasteboardType("io.github.chicogong.qyi.test")
    let second = NSPasteboardItem()
    second.setData(Data([1, 2, 3]), forType: custom)
    #expect(board.writeObjects([first, second]))
    let snapshot = try #require(ClipboardSnapshot(from: board))
    board.clearContents()
    board.setString("selected text", forType: .string)
    #expect(snapshot.restore(to: board, replacing: board.changeCount))
    let items = try #require(board.pasteboardItems)
    try #require(items.count == 2)
    #expect(items[0].string(forType: .string) == "old text")
    #expect(items[0].string(forType: .html) == "<b>old text</b>")
    #expect(items[1].data(forType: custom) == Data([1, 2, 3]))
}

@Test func preservesANewerCopyAndRestoresAnEmptyClipboard() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let empty = try #require(ClipboardSnapshot(from: board))
    board.setString("selection", forType: .string)
    let captured = board.changeCount
    board.clearContents()
    board.setString("later copy", forType: .string)
    #expect(!empty.restore(to: board, replacing: captured))
    #expect(board.string(forType: .string) == "later copy")
    #expect(empty.restore(to: board, replacing: board.changeCount))
    #expect(board.pasteboardItems?.isEmpty != false)
}
