import AppKit
import Testing
@testable import QyiCore

@Test func newAndClipboardUsersGetAGlobalShortcutEvenWithoutSelectionAccess() {
    for preference in [nil, true] as [Bool?] {
        #expect(ShortcutBehavior(clipboardPreference: preference, hasSelectionAccess: false, isCommandShiftE: true) == .global)
    }
}

@Test func preservesTheExplicitSystemServiceChoice() {
    #expect(ShortcutBehavior(clipboardPreference: false, hasSelectionAccess: false, isCommandShiftE: true) == .selectionService)
    #expect(ShortcutBehavior(clipboardPreference: false, hasSelectionAccess: true, isCommandShiftE: true) == .global)
    #expect(ShortcutBehavior(clipboardPreference: false, hasSelectionAccess: false, isCommandShiftE: false) == .global)
}

@Test func emptyWhitespaceAndNontextClipboardsOpenManualInput() {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    #expect(TranslationClipboard.text(from: board) == nil)
    board.setString(" \n\t ", forType: .string)
    #expect(TranslationClipboard.text(from: board) == nil)
    board.clearContents()
    board.setData(Data([1, 2]), forType: .png)
    #expect(TranslationClipboard.text(from: board) == nil)
}

@Test func readsPlainAndRichTextWithoutReplacingTheClipboard() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let plain = NSPasteboardItem()
    plain.setString("Hello", forType: .string)
    let rich = NSPasteboardItem()
    rich.setData(Data("{\\rtf1\\ansi World}".utf8), forType: .rtf)
    #expect(board.writeObjects([plain, rich]))
    let generation = board.changeCount
    #expect(TranslationClipboard.text(from: board) == "Hello\nWorld")
    #expect(board.changeCount == generation)
}

@Test func filePathsAndConcealedCopiesDoNotBecomeTranslationRequests() {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let file = NSPasteboardItem()
    file.setString("file:///fixture.txt", forType: .fileURL)
    file.setString("/fixture.txt", forType: .string)
    let hidden = NSPasteboardItem()
    hidden.setString("private fixture", forType: .string)
    hidden.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
    #expect(board.writeObjects([file, hidden]))
    #expect(TranslationClipboard.text(from: board) == nil)
}
