import AppKit
import SwiftUI

@MainActor
private final class TranslationPanel: NSPanel {
    var dismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53,
           (firstResponder as? NSTextInputClient)?.hasMarkedText() != true {
            dismiss?()
        } else {
            super.sendEvent(event)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = TranslationModel()
    private var panel: TranslationPanel!
    private var statusItem: NSStatusItem!
    private var previousApp: NSRunningApplication?
    private lazy var hotKey = GlobalHotKey { [weak self] in self?.translateClipboard() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildPanel()
        model.shortcutAvailable = hotKey.register()
        buildMenus()
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        showPanel()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel != nil { showPanel() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { hotKey.unregister() }

    private func buildPanel() {
        let rect = NSRect(x: 0, y: 0, width: 480, height: 320)
        panel = TranslationPanel(contentRect: rect, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = "轻译"
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        panel.dismiss = { [weak self] in self?.hidePanel() }
        panel.contentView = NSHostingView(rootView: TranslationView(model: model))
        panel.setContentSize(rect.size)
        panel.contentMinSize = NSSize(width: 350, height: 265)
        panel.center()
        panel.setFrameAutosaveName("TranslationPanel")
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
        let menu = NSMenu()
        menu.addItem(menuItem("打开轻译", action: #selector(showPanel)))
        let clipboard = menuItem("翻译剪贴板为中文", action: #selector(translateClipboard), key: model.shortcutAvailable ? "t" : "")
        clipboard.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(clipboard)
        if !model.shortcutAvailable {
            let notice = NSMenuItem(title: "全局快捷键 ⌃⌥T 不可用", action: nil, keyEquivalent: "")
            menu.addItem(notice)
        }
        menu.addItem(.separator())
        menu.addItem(menuItem("退出轻译", action: #selector(quit), key: "q"))
        statusItem.menu = menu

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

    @objc private func showPanel() {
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
        model.translateToChinese(text)
    }

    @objc func translateSelection(_ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = board.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error.pointee = "请选择要翻译的文字。"
            return
        }
        showPanel()
        model.translateToChinese(text)
    }

    @objc private func hidePanel() {
        let restoreFocus = NSApp.isActive
        panel.orderOut(nil)
        model.cancelIfLoading()
        if restoreFocus { previousApp?.activate(options: []) }
        previousApp = nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hidePanel()
        return false
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
