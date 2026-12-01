import AppKit
import QyiCore

@MainActor
final class TranslationPanel: NSPanel, NSWindowDelegate {
    var dismiss: (() -> Void)?
    var submit: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    private let preferenceKey = "preferredReadingFrame"
    private var preferredFrame: NSRect = .zero
    private var lastAutomaticFrame: NSRect?
    private var applyingFrame = false
    private var displayedResult: String?
    private var manuallySized = false

    private var compactHeight: CGFloat {
        frameRect(forContentRect: NSRect(origin: .zero, size: contentMinSize)).height
    }

    func restoreReadingFrame() {
        center()
        _ = setFrameUsingName("TranslationPanel")
        var anchor = frame
        if let saved = UserDefaults.standard.string(forKey: preferenceKey) {
            let rect = NSRectFromString(saved)
            if rect.width >= contentMinSize.width, rect.height > 0 { anchor = rect }
        }
        let screen = NSScreen.screens.max { left, right in
            let a = left.visibleFrame.intersection(anchor), b = right.visibleFrame.intersection(anchor)
            return a.width * a.height < b.width * b.height
        }
        let destination = screen.flatMap { $0.visibleFrame.intersects(anchor) ? $0 : nil } ?? NSScreen.main
        if let destination {
            let target = ReadingPanelLayout.frame(anchor: anchor, compactHeight: compactHeight,
                                                  fittingHeight: nil, visible: destination.visibleFrame)
            setFrame(target, display: false)
        }
        preferredFrame = frame
        savePreference()
        delegate = self
    }

    func fitOutput(contentHeight: CGFloat?, result: String?) {
        if result != displayedResult { manuallySized = false }
        displayedResult = result
        guard !preferredFrame.isEmpty, !inLiveResize, !manuallySized, let screen = screen ?? NSScreen.main else { return }
        let ideal = contentHeight.map { frameRect(forContentRect: NSRect(x: 0, y: 0, width: frame.width, height: $0)).height }
        let target = ReadingPanelLayout.frame(anchor: preferredFrame, compactHeight: compactHeight,
                                             fittingHeight: ideal, visible: screen.visibleFrame)
        guard abs(target.height - frame.height) > 1 || abs(target.width - frame.width) > 1
                || abs(target.minY - frame.minY) > 1 || abs(target.minX - frame.minX) > 1 else { return }
        applyingFrame = true
        setFrame(target, display: true)
        lastAutomaticFrame = frame
        applyingFrame = false
    }

    func windowDidMove(_ notification: Notification) {
        guard !applyingFrame, frame != lastAutomaticFrame else { return }
        preferredFrame.origin = NSPoint(x: frame.minX, y: frame.maxY - preferredFrame.height)
        if !inLiveResize { savePreference() }
    }

    func windowDidResize(_ notification: Notification) {
        guard !applyingFrame, frame != lastAutomaticFrame else { return }
        rememberManualSize()
        if !inLiveResize { savePreference() }
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        rememberManualSize()
        savePreference()
    }

    private func rememberManualSize() {
        manuallySized = true
        preferredFrame = NSRect(x: frame.minX, y: frame.maxY - compactHeight, width: frame.width, height: compactHeight)
    }

    private func savePreference() {
        lastAutomaticFrame = nil
        UserDefaults.standard.set(NSStringFromRect(preferredFrame), forKey: preferenceKey)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        dismiss?()
        return false
    }

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown, (firstResponder as? NSTextInputClient)?.hasMarkedText() != true else {
            super.sendEvent(event)
            return
        }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if event.keyCode == 53, flags.isEmpty {
            dismiss?()
        } else if [36, 76].contains(event.keyCode), let editor = firstResponder as? NSTextView, editor.isEditable,
                  flags.isEmpty || flags == .shift {
            if flags == .shift {
                editor.insertNewline(nil)
            } else if !event.isARepeat {
                submit?()
            }
        } else {
            super.sendEvent(event)
        }
    }
}
