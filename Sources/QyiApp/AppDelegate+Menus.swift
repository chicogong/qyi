import AppKit
import ServiceManagement

extension AppDelegate: NSMenuDelegate {
    private func menuItem(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    func buildMenus() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = StatusIcon.make()
        statusItem.button?.toolTip = "轻译"
        updateStatusMenu()

        // An accessory app still needs an Edit menu for standard text shortcuts.
        let main = NSMenu()
        let application = NSMenu()
        main.addItem(withTitle: "轻译", action: nil, keyEquivalent: "").submenu = application
        let services = NSMenu()
        application.addItem(withTitle: "服务", action: nil, keyEquivalent: "").submenu = services
        NSApp.servicesMenu = services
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

    func updateStatusMenu() {
        let menu = NSMenu()
        menu.addItem(menuItem("打开轻译", action: #selector(showPanel)))
        let selection = menuItem("快捷翻译", action: #selector(translateFromShortcut), key: model.shortcut?.key ?? "")
        selection.keyEquivalentModifierMask = model.shortcut?.modifiers ?? []
        menu.addItem(selection)
        menu.addItem(menuItem("翻译剪贴板", action: #selector(translateClipboard)))
        menu.addItem(.separator())
        menu.addItem(menuItem("仅用系统服务选词", action: #selector(toggleServiceShortcut)))
        menu.addItem(menuItem("允许读取其他应用的选区…", action: #selector(requestSelectionAccess)))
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
        let serviceOnly = menu.items.first { $0.action == #selector(toggleServiceShortcut) }
        serviceOnly?.isHidden = model.hasSelectionAccess || preferredShortcut != .commandShiftE
        serviceOnly?.state = model.usesServiceShortcut ? .on : .off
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
}
