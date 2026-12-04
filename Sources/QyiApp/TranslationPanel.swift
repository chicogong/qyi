import AppKit
import QyiCore

@MainActor
final class TranslationPanel: NSPanel, NSWindowDelegate {
    var dismiss: (() -> Void)?
    var submit: (() -> Void)?
    var copyTranslation: (() -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    private let preferenceKey = "preferredReadingFrame"
    private var preferredFrame: NSRect = .zero
    private var lastAutomaticFrame: NSRect?
    private var applyingFrame = false
    private var displayedRequest: UUID?
    private var reserved = false
    private var finishedStream = false
    private var readerScrolled = false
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

    func fitOutput(_ measurement: OutputMeasurement) {
        if displayedRequest != measurement.requestID {
            displayedRequest = measurement.requestID
            manuallySized = false
            reserved = false
            finishedStream = false
            readerScrolled = false
        }
        guard !preferredFrame.isEmpty, !inLiveResize, !manuallySized, let screen = screen ?? NSScreen.main else { return }
        let ideal: CGFloat?
        switch measurement.sizing {
        case .compact: ideal = nil
        case .reserve:
            guard !reserved else { return }
            reserved = true
            let lineHeight = NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: 17)) + 3
            ideal = max(frame.height, compactHeight + 5 * lineHeight)
        case let .fit(height):
            if reserved {
                guard !finishedStream else { return }
                finishedStream = true
                guard !readerScrolled, !hasScrolledResult(in: contentView) else { return }
            }
            ideal = frameRect(forContentRect: NSRect(x: 0, y: 0, width: frame.width, height: height)).height
        }
        let target = ReadingPanelLayout.frame(anchor: preferredFrame, compactHeight: compactHeight,
                                             fittingHeight: ideal, visible: screen.visibleFrame)
        guard abs(target.height - frame.height) > 1 || abs(target.width - frame.width) > 1
                || abs(target.minY - frame.minY) > 1 || abs(target.minX - frame.minX) > 1 else { return }
        applyingFrame = true
        setFrame(target, display: true)
        lastAutomaticFrame = frame
        applyingFrame = false
    }

    private func hasScrolledResult(in view: NSView?) -> Bool {
        guard let view else { return false }
        if let scroll = view as? NSScrollView, !(scroll.documentView is NSTextView),
           let document = scroll.documentView {
            let visible = scroll.documentVisibleRect
            let offset = document.isFlipped ? visible.minY - document.bounds.minY : document.bounds.maxY - visible.maxY
            if offset > 1 { return true }
        }
        return view.subviews.contains { hasScrolledResult(in: $0) }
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

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if event.type == .keyDown, flags == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "c",
           (firstResponder as? NSTextInputClient)?.hasMarkedText() != true, copyTranslation?() == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if reserved, !finishedStream, event.type == .scrollWheel, event.scrollingDeltaY != 0 { readerScrolled = true }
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
