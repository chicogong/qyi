import Carbon.HIToolbox
import AppKit

enum TranslationShortcut: String, CaseIterable {
    case commandShiftE, controlOptionT

    var label: String { self == .commandShiftE ? "⌘⇧E" : "⌃⌥T" }
    var key: String { self == .commandShiftE ? "e" : "t" }
    var keyCode: UInt32 { UInt32(self == .commandShiftE ? kVK_ANSI_E : kVK_ANSI_T) }
    var modifiers: NSEvent.ModifierFlags { self == .commandShiftE ? [.command, .shift] : [.control, .option] }
    var carbonModifiers: UInt32 { UInt32(self == .commandShiftE ? cmdKey | shiftKey : controlKey | optionKey) }
    var identifier: UInt32 { self == .commandShiftE ? 1 : 2 }
}

@MainActor
final class GlobalHotKey {
    private var handler: EventHandlerRef?
    private var hotKey: EventHotKeyRef?
    private var current: TranslationShortcut?
    private let action: () -> Void

    init(action: @escaping () -> Void) { self.action = action }

    func register(_ choice: TranslationShortcut) -> Bool {
        if choice == current { return true }
        guard handler != nil || installHandler() else { return false }
        var next: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x51594931, id: choice.identifier)
        let status = RegisterEventHotKey(choice.keyCode, choice.carbonModifiers, id,
                                         GetApplicationEventTarget(), 0, &next)
        guard status == noErr else { return false }
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = next
        current = choice
        return true
    }

    private func installHandler() -> Bool {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let target = GetApplicationEventTarget()
        let status = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard result == noErr, id.signature == 0x51594931 else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            let received = id.id
            return MainActor.assumeIsolated {
                guard received == shortcut.current?.identifier else { return OSStatus(eventNotHandledErr) }
                shortcut.action()
                return noErr
            }
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        return status == noErr
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
        current = nil
    }
}
