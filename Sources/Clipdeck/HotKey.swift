import Carbon.HIToolbox
import AppKit

extension Shortcut {
    var modifiers: NSEvent.ModifierFlags {
        switch self {
        case .shift: [.shift, .command]
        case .option: [.option, .command]
        case .control: [.control, .command]
        case .both: [.control, .option]
        case .disabled: []
        }
    }

    fileprivate var carbonModifiers: UInt32 {
        let flags = modifiers
        var value = 0
        if flags.contains(.shift) { value |= shiftKey }
        if flags.contains(.command) { value |= cmdKey }
        if flags.contains(.option) { value |= optionKey }
        if flags.contains(.control) { value |= controlKey }
        return UInt32(value)
    }
}

final class HotKey {
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, pointer in
            guard let pointer, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == 0x434C444B else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<HotKey>.fromOpaque(pointer).takeUnretainedValue()
            hotKey.action()
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(_ shortcut: Shortcut) -> Bool {
        if let reference { UnregisterEventHotKey(reference); self.reference = nil }
        guard shortcut != .disabled else { return true }
        let id = EventHotKeyID(signature: 0x434C444B, id: 1)
        return handler != nil && RegisterEventHotKey(UInt32(kVK_ANSI_V), shortcut.carbonModifiers, id,
                                                     GetApplicationEventTarget(), 0, &reference) == noErr
    }

    deinit {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
    }
}
