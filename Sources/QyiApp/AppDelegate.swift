import AppKit
@preconcurrency import ApplicationServices
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI
import QyiCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = TranslationModel()
    private var panel: TranslationPanel!
    private var statusItem: NSStatusItem!
    private var previousApp: NSRunningApplication?
    private var selectionTask: Task<Void, Never>?
    private let selectionReader = SelectedTextReader()
    private lazy var hotKey = GlobalHotKey { [weak self] in self?.translateFromShortcut() }
    private let shortcutKey = "translationShortcut"
    private let clipboardOnlyKey = "useClipboardWithoutSelectionAccess"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let launchedAtLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        buildPanel()
        let saved = UserDefaults.standard.string(forKey: shortcutKey).flatMap(TranslationShortcut.init(rawValue:))
        let choice = saved ?? .commandShiftE
        if hotKey.register(choice) { model.shortcut = choice }
        buildMenus()
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        if !launchedAtLogin { showPanel() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel != nil { showPanel() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        selectionTask?.cancel()
        hotKey.unregister()
    }

    func applicationDidBecomeActive(_ notification: Notification) { refreshSelectionAccess() }

    private func buildPanel() {
        let rect = NSRect(x: 0, y: 0, width: 480, height: 320)
        panel = TranslationPanel(contentRect: rect, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = "轻译"
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.dismiss = { [weak self] in self?.hidePanel() }
        panel.submit = { [weak self] in self?.model.translate() }
        let view = TranslationView(model: model, requestAccess: requestSelectionAccess,
                                   useClipboard: chooseClipboardFallback,
                                   fitOutput: { [weak self] size in self?.fitOutput(size) })
        panel.contentView = NSHostingView(rootView: view)
        panel.setContentSize(rect.size)
        panel.contentMinSize = NSSize(width: 350, height: 265)
        panel.restoreReadingFrame()
    }

    private func menuItem(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func buildMenus() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let symbol = NSImage(systemSymbolName: "character.bubble", accessibilityDescription: "轻译")
        symbol?.isTemplate = true
        statusItem.button?.image = symbol
        statusItem.button?.toolTip = "轻译"
        updateStatusMenu()

        // An accessory app still needs an Edit menu for standard text shortcuts.
        let main = NSMenu()
        let application = NSMenu()
        main.addItem(withTitle: "轻译", action: nil, keyEquivalent: "").submenu = application
        application.addItem(menuItem("关闭窗口", action: #selector(hidePanel), key: "w"))
        application.addItem(menuItem("退出轻译", action: #selector(quit), key: "q"))
        let edit = NSMenu(title: "编辑")
        main.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = main
    }

    private func updateStatusMenu() {
        let menu = NSMenu()
        menu.addItem(menuItem("打开轻译", action: #selector(showPanel)))
        let selection = menuItem("快捷翻译", action: #selector(translateFromShortcut), key: model.shortcut?.key ?? "")
        selection.keyEquivalentModifierMask = model.shortcut?.modifiers ?? []
        menu.addItem(selection)
        menu.addItem(menuItem("翻译剪贴板", action: #selector(translateClipboard)))
        menu.addItem(menuItem("启用选词翻译…", action: #selector(requestSelectionAccess)))
        let options = NSMenu()
        for choice in TranslationShortcut.allCases {
            let item = menuItem(choice.label, action: #selector(changeShortcut(_:)))
            item.representedObject = choice.rawValue
            item.state = choice == model.shortcut ? .on : .off
            options.addItem(item)
        }
        let title = model.shortcut == nil ? "选择可用快捷键" : "翻译快捷键"
        menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = options
        menu.addItem(menuItem("登录时启动", action: #selector(toggleLoginItem)))
        menu.addItem(menuItem("在系统设置中允许轻译…", action: #selector(openLoginSettings)))
        menu.addItem(.separator())
        menu.addItem(menuItem("退出轻译", action: #selector(quit), key: "q"))
        menu.delegate = self
        menuNeedsUpdate(menu)
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshSelectionAccess()
        menu.items.first { $0.action == #selector(requestSelectionAccess) }?.isHidden = model.hasSelectionAccess
        let status = SMAppService.mainApp.status
        let item = menu.items.first { $0.action == #selector(toggleLoginItem) }
        switch status {
        case .enabled: item?.state = .on
        case .requiresApproval: item?.state = .mixed
        default: item?.state = .off
        }
        menu.items.first { $0.action == #selector(openLoginSettings) }?.isHidden = status != .requiresApproval
    }

    @objc private func toggleLoginItem() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled, .requiresApproval:
                try service.unregister()
            default:
                try service.register()
                if service.status == .requiresApproval { openLoginSettings() }
            }
        } catch {
            if service.status == .requiresApproval {
                openLoginSettings()
            } else {
                let alert = NSAlert()
                alert.messageText = "未能更改登录启动设置"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    @objc private func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }

    @objc private func changeShortcut(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let choice = TranslationShortcut(rawValue: raw) else { return }
        guard hotKey.register(choice) else {
            let alert = NSAlert()
            alert.messageText = "无法启用 \(choice.label)"
            alert.informativeText = "这个组合键可能已被占用，请选择另一个快捷键。"
            alert.runModal()
            return
        }
        model.shortcut = choice
        UserDefaults.standard.set(raw, forKey: shortcutKey)
        updateStatusMenu()
    }

    @objc private func showPanel() {
        selectionTask?.cancel()
        selectionTask = nil
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: .focusTranslationSource, object: nil)
    }

    @objc private func translateClipboard() {
        let text = NSPasteboard.general.string(forType: .string)
        showPanel()
        model.translateIncoming(text)
    }

    private func refreshSelectionAccess() {
        let granted = AXIsProcessTrusted()
        guard model.hasSelectionAccess != granted else { return }
        if granted { UserDefaults.standard.removeObject(forKey: clipboardOnlyKey) }
        model.setSelectionAccess(granted)
    }

    @objc private func requestSelectionAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
        refreshSelectionAccess()
    }

    private func chooseClipboardFallback() {
        UserDefaults.standard.set(true, forKey: clipboardOnlyKey)
        translateClipboard()
    }

    @objc private func translateFromShortcut() {
        selectionTask?.cancel()
        refreshSelectionAccess()
        guard let front = NSWorkspace.shared.frontmostApplication else { translateClipboard(); return }
        let pid = front.processIdentifier
        if pid == ProcessInfo.processInfo.processIdentifier {
            if let editor = panel.firstResponder as? NSTextView, !editor.hasMarkedText(),
               let range = Range(editor.selectedRange(), in: editor.string), !range.isEmpty {
                model.translateIncoming(String(editor.string[range]))
            } else {
                translateClipboard()
            }
            return
        }
        guard model.hasSelectionAccess else { handleMissingSelectionAccess(); return }

        let allowCopy = front.bundleIdentifier != "com.apple.finder"
        selectionTask = Task { [weak self, selectionReader] in
            let selection = await selectionReader.read(from: pid, allowCopy: allowCopy)
            self?.finishSelection(selection, from: pid)
        }
    }

    private func finishSelection(_ selection: SourceSelection, from pid: pid_t) {
        guard !Task.isCancelled, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
        selectionTask = nil
        switch selection {
        case let .text(text):
            showPanel()
            model.translateIncoming(text)
        case .none: translateClipboard()
        case .permissionNeeded: handleMissingSelectionAccess()
        case .unavailable:
            showPanel()
            model.showInputNotice(.error("无法读取当前选区。可使用「服务 → 用轻译翻译」，或从菜单栏翻译剪贴板。"))
        }
    }

    private func handleMissingSelectionAccess() {
        refreshSelectionAccess()
        if UserDefaults.standard.bool(forKey: clipboardOnlyKey) {
            translateClipboard()
        } else {
            showPanel()
            model.showInputNotice(.selectionSetup)
        }
    }

    private func fitOutput(_ measurement: OutputMeasurement?) {
        guard let panel else { return }
        if case let .result(text) = model.phase {
            guard let measurement, measurement.text == text else { return }
            panel.fitOutput(contentHeight: measurement.idealHeight, result: text)
        } else if model.phase != .loading {
            panel.fitOutput(contentHeight: nil, result: nil)
        }
    }

    @objc func translateSelection(_ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = board.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error.pointee = "请选择要翻译的文字。"
            return
        }
        showPanel()
        // Existing Services shortcuts named “轻译为中文” explicitly request Chinese.
        model.translateIncoming(text, fixedDirection: userData == "automatic" ? nil : .englishToChinese)
    }

    @objc private func hidePanel() {
        selectionTask?.cancel()
        selectionTask = nil
        let restoreFocus = NSApp.isActive
        panel.orderOut(nil)
        model.cancelIfLoading()
        if restoreFocus { previousApp?.activate(options: []) }
        previousApp = nil
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
