import ApplicationServices
import AppKit
import Carbon.HIToolbox
import QyiCore

actor SelectedTextReader {
    func read(from pid: pid_t, allowCopy: Bool = true) -> SourceSelection {
        guard AXIsProcessTrusted() else { return .permissionNeeded }
        guard !Task.isCancelled else { return .unavailable }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var focus: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focus)
        if status == .apiDisabled { return .permissionNeeded }
        if status == .cannotComplete { return .unavailable }
        let deadline = ProcessInfo.processInfo.systemUptime + 0.45
        var current = axElement(focus)
        var knownRange: CFRange?
        var focusedCaret = false
        let focusedElement = current
        // Web views can expose the selection on the enclosing document.
        while let element = current {
            guard !Task.isCancelled, ProcessInfo.processInfo.systemUptime < deadline else { return .unavailable }
            if attribute(kAXSubroleAttribute, of: element) as? String == kAXSecureTextFieldSubrole {
                return .unavailable
            }
            var emptyRange = false
            if let range = attribute(kAXSelectedTextRangeAttribute, of: element),
               CFGetTypeID(range) == AXValueGetTypeID() {
                var selected = CFRange()
                if AXValueGetValue(range as! AXValue, .cfRange, &selected) {
                    if knownRange == nil || selected.length > 0 { knownRange = selected }
                    emptyRange = selected.length == 0
                    if selected.length > 0, let text = string(for: range, using: kAXStringForRangeParameterizedAttribute, on: element) {
                        return .text(text)
                    }
                }
            }
            if let markers = attribute("AXSelectedTextMarkerRange", of: element),
               let text = string(for: markers, using: "AXStringForTextMarkerRange", on: element) {
                return .text(text)
            }
            // Some editors update their live range before their AXSelectedText string.
            let selectedText = attribute(kAXSelectedTextAttribute, of: element)
            if !emptyRange, let text = nonempty(selectedText) { return .text(text) }
            if (emptyRange || selectedText != nil), let focusedElement, CFEqual(element, focusedElement),
               let role = attribute(kAXRoleAttribute, of: element) as? String,
               role == kAXTextFieldRole || role == kAXTextAreaRole || role == kAXComboBoxRole {
                focusedCaret = true
            }
            guard let parent = axElement(attribute(kAXParentAttribute, of: element)),
                  !CFEqual(parent, app), !CFEqual(parent, element) else { break }
            current = parent
        }
        let hasRange = (knownRange?.length ?? 0) > 0
        // A caret in the focused editor is authoritative. A web container's empty
        // AXSelectedText can coexist with a real selection in its document.
        if focusedCaret && !hasRange { return .none }
        guard allowCopy else { return hasRange ? .unavailable : .none }
        return copySelection(from: app, knownSelection: hasRange)
    }

    private func copySelection(from app: AXUIElement, knownSelection: Bool) -> SourceSelection {
        guard !IsSecureEventInputEnabled() else { return .unavailable }
        guard let copy = copyMenuItem(in: app), attribute(kAXEnabledAttribute, of: copy) as? Bool == true else {
            return knownSelection ? .unavailable : .none
        }
        let board = NSPasteboard.general
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        if board.availableType(from: [concealed]) != nil { return .unavailable }
        guard let saved = ClipboardSnapshot(from: board),
              !Task.isCancelled, board.changeCount == saved.changeCount,
              attribute(kAXFrontmostAttribute, of: app) as? Bool == true else { return .unavailable }

        // Use the source application's enabled Copy command. Key events can
        // be interpreted differently while the global shortcut is held down.
        AXUIElementSetMessagingTimeout(copy, 0.25)
        let action = AXUIElementPerformAction(copy, kAXPressAction as CFString)
        guard action == .success || action == .cannotComplete else { return .unavailable }
        let until = ProcessInfo.processInfo.systemUptime + 0.35
        while board.changeCount == saved.changeCount, ProcessInfo.processInfo.systemUptime < until {
            Thread.sleep(forTimeInterval: 0.012)
        }
        let copiedCount = board.changeCount
        if copiedCount == saved.changeCount { return action == .success && !knownSelection ? .none : .unavailable }
        guard copiedCount == saved.changeCount + 1 else { return .unavailable }
        let text = board.availableType(from: [.fileURL]) == nil ? board.string(forType: .string) : nil
        guard saved.restore(to: board, replacing: copiedCount) else { return .unavailable }
        guard action == .success, !Task.isCancelled else { return .unavailable }
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .none }
        return .text(text)
    }

    private func copyMenuItem(in app: AXUIElement) -> AXUIElement? {
        guard let bar = axElement(attribute(kAXMenuBarAttribute, of: app)),
              let topLevel = attribute(kAXChildrenAttribute, of: bar) as? [AXUIElement] else { return nil }
        let editMenus = topLevel.filter { ["Edit", "编辑", "編輯"].contains(attribute(kAXTitleAttribute, of: $0) as? String ?? "") }
        let candidates = editMenus.isEmpty ? Array(topLevel.dropFirst(2)) : editMenus
        let deadline = ProcessInfo.processInfo.systemUptime + 0.45
        for entry in candidates {
            guard let menu = (attribute(kAXChildrenAttribute, of: entry) as? [AXUIElement])?.first,
                  let items = attribute(kAXChildrenAttribute, of: menu) as? [AXUIElement] else { continue }
            for item in items {
                guard !Task.isCancelled, ProcessInfo.processInfo.systemUptime < deadline else { return nil }
                if (attribute(kAXMenuItemCmdCharAttribute, of: item) as? String)?.lowercased() == "c",
                   attribute(kAXMenuItemCmdModifiersAttribute, of: item) as? Int == 0 { return item }
            }
        }
        return nil
    }

    private func axElement(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func attribute(_ key: String, of element: AXUIElement) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(element, 0.12)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    private func string(for range: CFTypeRef, using key: String, on element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, key as CFString, range, &value) == .success else { return nil }
        return nonempty(value)
    }

    private func nonempty(_ value: CFTypeRef?) -> String? {
        guard let text = value as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }
}
