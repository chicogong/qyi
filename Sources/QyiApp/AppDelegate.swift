import AppKit
@preconcurrency import ApplicationServices
import Carbon.HIToolbox
import SwiftUI
import QyiCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: TranslationModel

    init(model: TranslationModel = TranslationModel()) {
        self.model = model
    }
    private(set) var panel: TranslationPanel!
    var statusItem: NSStatusItem!
    private var previousApp: NSRunningApplication?
    private var selectionTask: Task<Void, Never>?
    private var accessCheck: Task<Void, Never>?
    private let selectionReader = SelectedTextReader()
    private lazy var hotKey = GlobalHotKey { [weak self] in self?.translateFromShortcut() }
    private let shortcutKey = "translationShortcut"
    private let clipboardOnlyKey = "useClipboardWithoutSelectionAccess"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let launchedAtLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        buildPanel()
        model.setSelectionAccess(AXIsProcessTrusted())
        _ = configureShortcut(preferredShortcut)
        buildMenus()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(sourceAppActivated),
                                                         name: NSWorkspace.didActivateApplicationNotification, object: nil)
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        if !launchedAtLogin { showPanel() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel != nil, selectionTask == nil { showPanel() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        selectionTask?.cancel()
        accessCheck?.cancel()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        hotKey.unregister()
    }

    @objc private func sourceAppActivated(_ notification: Notification) {
        // A Services invocation can activate the receiver before it delivers the selected text.
        let leavingSettings = previousApp?.bundleIdentifier == "com.apple.systempreferences"
        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = app
        }
        if leavingSettings { refreshSelectionAccess() }
    }

    func buildPanel() {
        let rect = NSRect(x: 0, y: 0, width: 480, height: 222)
        panel = TranslationPanel(contentRect: rect, styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.title = "轻译"
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .canJoinAllApplications]
        panel.dismiss = { [weak self] in self?.hidePanel() }
        panel.submit = { [weak self] in self?.model.translate() }
        panel.copyTranslation = { [weak self] in
            guard let model = self?.model, case .result = model.phase else { return false }
            model.copyResult()
            return model.copied
        }
        let view = TranslationView(model: model, requestAccess: requestSelectionAccess,
                                   fitOutput: { [weak self] size in self?.fitOutput(size) })
        panel.contentView = NSHostingView(rootView: view)
        panel.setContentSize(rect.size)
        panel.contentMinSize = NSSize(width: 350, height: 222)
        panel.restoreReadingFrame()
    }

    var preferredShortcut: TranslationShortcut {
        UserDefaults.standard.string(forKey: shortcutKey).flatMap(TranslationShortcut.init(rawValue:)) ?? .commandShiftE
    }

    @discardableResult
    private func configureShortcut(_ choice: TranslationShortcut) -> Bool {
        let useService = ShortcutBehavior(clipboardPreference: UserDefaults.standard.object(forKey: clipboardOnlyKey) as? Bool,
                                          hasSelectionAccess: model.hasSelectionAccess,
                                          isCommandShiftE: choice == .commandShiftE) == .selectionService
        if useService {
            hotKey.unregister()
        } else if !hotKey.register(choice) {
            return false
        }
        model.usesServiceShortcut = useService
        model.shortcut = choice
        return true
    }

    @objc func toggleServiceShortcut() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: clipboardOnlyKey) as? Bool
        // This existing preference is false when the user explicitly chooses the text-only service.
        defaults.set(model.usesServiceShortcut, forKey: clipboardOnlyKey)
        guard configureShortcut(preferredShortcut) else {
            if let previous { defaults.set(previous, forKey: clipboardOnlyKey) }
            else { defaults.removeObject(forKey: clipboardOnlyKey) }
            showShortcutConflict(preferredShortcut)
            return
        }
        updateStatusMenu()
    }

    private func showShortcutConflict(_ choice: TranslationShortcut) {
        let alert = NSAlert()
        alert.messageText = "无法启用 \(choice.label)"
        alert.informativeText = "这个组合键可能已被占用，请选择另一个快捷键。"
        alert.runModal()
    }

    @objc func changeShortcut(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let choice = TranslationShortcut(rawValue: raw) else { return }
        guard configureShortcut(choice) else { showShortcutConflict(choice); return }
        UserDefaults.standard.set(raw, forKey: shortcutKey)
        updateStatusMenu()
    }

    @objc func showPanel() {
        selectionTask?.cancel()
        selectionTask = nil
        model.endSelectionRead()
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: .focusTranslationSource, object: nil)
    }

    @objc func translateClipboard() { present(.none) }

    private func present(_ selection: SourceSelection, fixedDirection: Direction? = nil, focusSelection: Bool = true) {
        let input = ShortcutInput.resolve(selection) { TranslationClipboard.text(from: .general) }
        switch input {
        case let .text(text, origin):
            model.translateIncoming(text, fixedDirection: fixedDirection, from: origin)
            if origin == .selection {
                // A nonactivating key panel receives Escape while the source app stays active.
                if focusSelection { panel.makeKeyAndOrderFront(nil) }
                else { panel.orderFrontRegardless() }
                return
            }
        case .manual:
            model.prepareForInput()
        }
        showPanel()
    }

    func refreshSelectionAccess() {
        let granted = AXIsProcessTrusted()
        guard model.hasSelectionAccess != granted else { return }
        if granted { UserDefaults.standard.removeObject(forKey: clipboardOnlyKey) }
        model.setSelectionAccess(granted)
        configureShortcut(preferredShortcut)
    }

    @objc func requestSelectionAccess() {
        refreshSelectionAccess()
        guard !model.hasSelectionAccess else { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
        // The consent panel returns asynchronously. Reconfigure the active shortcut as soon as macOS grants access.
        accessCheck?.cancel()
        accessCheck = Task { [weak self] in
            for _ in 0..<120 {
                guard let self, !Task.isCancelled else { return }
                self.refreshSelectionAccess()
                if self.model.hasSelectionAccess { return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @objc func translateFromShortcut() {
        selectionTask?.cancel()
        refreshSelectionAccess()
        let editor = panel.isKeyWindow ? panel.firstResponder as? NSTextView : nil
        if editor?.hasMarkedText() == true { return }
        if let editor, let range = Range(editor.selectedRange(), in: editor.string), !range.isEmpty {
            present(.text(String(editor.string[range])))
            return
        }
        guard let front = NSWorkspace.shared.frontmostApplication, front != .current else { translateClipboard(); return }
        guard model.hasSelectionAccess else { present(.permissionNeeded); return }

        model.beginSelectionRead()
        let pid = front.processIdentifier
        let allowCopy = front.bundleIdentifier != "com.apple.finder"
        selectionTask = Task { [weak self, selectionReader] in
            let selection = await selectionReader.read(from: pid, allowCopy: allowCopy)
            self?.finishSelection(selection, from: front)
        }
    }

    private func finishSelection(_ selection: SourceSelection, from sourceApp: NSRunningApplication) {
        guard !Task.isCancelled else { return }
        selectionTask = nil
        guard model.phase == .readingSelection else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let stillAtSource = front == sourceApp || front == .current
        // A captured selection stays valid across app switches. Only take the keyboard
        // if the user is still in the app that requested it.
        if case .text = selection {
            present(selection, focusSelection: stillAtSource)
            return
        }
        guard stillAtSource else {
            model.endSelectionRead()
            return
        }
        if selection == .permissionNeeded { refreshSelectionAccess() }
        present(selection)
    }

    private func fitOutput(_ measurement: OutputMeasurement?) {
        guard let panel, let measurement, measurement.requestID == model.requestID else { return }
        switch (model.phase, measurement.sizing) {
        case (.streaming, .reserve), (.result, .fit), (.incomplete, .fit), (.idle, .compact), (.error, .compact):
            panel.fitOutput(measurement)
        default: break
        }
    }

    @objc func translateSelection(_ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = board.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error.pointee = "请选择要翻译的文字。"
            return
        }
        selectionTask?.cancel()
        selectionTask = nil
        present(.text(text), fixedDirection: userData == "automatic" ? nil : .englishToChinese)
    }

    @objc func hidePanel() {
        selectionTask?.cancel()
        selectionTask = nil
        let restoreFocus = NSApp.isActive
        panel.orderOut(nil)
        model.endSelectionRead()
        model.cancelIfLoading()
        guard restoreFocus else { return }
        if let source = previousApp, !source.isTerminated {
            if #available(macOS 14.0, *) {
                NSApp.yieldActivation(to: source)
                source.activate(from: .current, options: [])
            } else {
                source.activate(options: [.activateIgnoringOtherApps])
            }
        } else {
            NSApp.hide(nil)
        }
        previousApp = nil
    }

    @objc func quit() { NSApp.terminate(nil) }
}
