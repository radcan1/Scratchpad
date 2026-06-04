import Carbon
import AppKit

// Global — EventHandlerUPP cannot capture local context.
private var _triggerCallback: (() -> Void)?

private let carbonCallback: EventHandlerUPP = { _, _, _ -> OSStatus in
    DispatchQueue.main.async { _triggerCallback?() }
    return noErr
}

private func fourCC(_ s: String) -> FourCharCode {
    s.utf8.prefix(4).reduce(0) { ($0 << 8) | FourCharCode($1) }
}

final class HotkeyMonitor {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    var onTrigger: (() -> Void)? {
        didSet { _triggerCallback = onTrigger }
    }

    var isActive: Bool { hotKeyRef != nil }

    func register() {
        _triggerCallback = onTrigger

        let hotKeyID = EventHotKeyID(signature: fourCC("SCRP"), id: 1)
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        InstallEventHandler(
            GetApplicationEventTarget(),
            carbonCallback,
            1,
            &eventSpec,
            nil,
            &handlerRef
        )

        let status = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        if status != noErr {
            NSLog("Scratchpad: RegisterEventHotKey failed (status %d)", status)
        } else {
            NSLog("Scratchpad: ⌥Space registered")
        }
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    deinit { unregister() }
}
