import Testing
@testable import QyiCore

@Test func selectionWinsWithoutReadingTheClipboard() {
    var reads = 0
    let input = ShortcutInput.resolve(.text("blue cup")) {
        reads += 1
        return "red bicycle"
    }
    #expect(input == .text("blue cup", from: .selection))
    #expect(reads == 0)
}

@Test(arguments: [SourceSelection.none, .permissionNeeded, .text(" \n")])
func noUsableSelectionFallsBackToClipboardThenManual(selection: SourceSelection) {
    #expect(ShortcutInput.resolve(selection) { "red bicycle" } == .text("red bicycle", from: .clipboard))
    #expect(ShortcutInput.resolve(selection) { nil } == .manual)
    #expect(ShortcutInput.resolve(selection) { "  " } == .manual)
}

@Test func interruptedOrProtectedSelectionLeavesTheClipboardAlone() {
    let input = ShortcutInput.resolve(.unavailable) {
        Issue.record("the clipboard should not be read")
        return "red bicycle"
    }
    #expect(input == .manual)
}
