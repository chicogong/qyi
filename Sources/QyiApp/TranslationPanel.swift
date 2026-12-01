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
    private var expandedForResult = false
    private var applyingFrame = false
    private var displayedResult: String?
    private var manuallySizedResult: String?

    func restoreReadingFrame() {
        center()
        // Migrate the window position and size saved by earlier releases.
        _ = setFrameUsingName("TranslationPanel")
        if let saved = UserDefaults.standard.string(forKey: preferenceKey) {
            let rect = NSRectFromString(saved)
            if rect.width >= contentMinSize.width, rect.height >= contentMinSize.height {
                let screens = NSScreen.screens.filter { $0.visibleFrame.intersects(rect) }
                let destination = screens.max {
                    let a = $0.visibleFrame.intersection(rect), b = $1.visibleFrame.intersection(rect)
                    return a.width * a.height < b.width * b.height
                } ?? NSScreen.main
                if let destination {
                    setFrame(ReadingPanelLayout.frame(preferred: rect, fittingHeight: nil, visible: destination.visibleFrame), display: false)
                }
            }
        }
        preferredFrame = frame
        delegate = self
    }

    func fitOutput(contentHeight: CGFloat?, result: String?) {
        if result != displayedResult { manuallySizedResult = nil }
        displayedResult = result
        guard !preferredFrame.isEmpty, !inLiveResize, let screen = screen ?? NSScreen.main else { return }
        if let result, result == manuallySizedResult { return }
        if contentHeight == nil, !expandedForResult { return }
        let ideal = contentHeight.map { frameRect(forContentRect: NSRect(x: 0, y: 0, width: frame.width, height: $0)).height }
        let target = ReadingPanelLayout.frame(preferred: preferredFrame, fittingHeight: ideal, visible: screen.visibleFrame)
        expandedForResult = target.height > preferredFrame.height + 1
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
        preferredFrame = frame
        expandedForResult = false
        manuallySizedResult = displayedResult
        if !inLiveResize { savePreference() }
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        preferredFrame = frame
        expandedForResult = false
        manuallySizedResult = displayedResult
        savePreference()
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
