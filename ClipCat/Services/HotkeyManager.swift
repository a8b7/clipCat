import Carbon
import AppKit

final class HotkeyManager: @unchecked Sendable {
    private var toggleRef: EventHotKeyRef?
    private var ocrRef: EventHotKeyRef?

    private let toggleCallback: @Sendable () -> Void
    private let ocrCallback: @Sendable () -> Void

    @MainActor static var shared: HotkeyManager?

    // Carbon hotkey IDs
    private let toggleID = EventHotKeyID(signature: OSType(0x434C4354), id: 1) // 'CLCT'
    private let ocrID = EventHotKeyID(signature: OSType(0x4F435220), id: 2)   // 'OCR '

    @MainActor
    init(
        toggleCallback: @escaping @Sendable () -> Void,
        ocrCallback: @escaping @Sendable () -> Void
    ) {
        self.toggleCallback = toggleCallback
        self.ocrCallback = ocrCallback
        HotkeyManager.shared = self

        // Install Carbon event handler once
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: OSType(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            hotkeyHandler,
            1,
            &eventType,
            nil,
            nil
        )

        registerAll()
    }

    deinit {
        if let ref = toggleRef { UnregisterEventHotKey(ref) }
        if let ref = ocrRef { UnregisterEventHotKey(ref) }
    }

    // MARK: - Register / Re-register

    @MainActor
    func registerAll() {
        // Unregister old
        if let ref = toggleRef { UnregisterEventHotKey(ref); toggleRef = nil }
        if let ref = ocrRef { UnregisterEventHotKey(ref); ocrRef = nil }

        let storage = HotkeyStorage.shared

        // Register toggle hotkey
        let toggleStatus = RegisterEventHotKey(
            storage.toggleHotkey.keyCode,
            storage.toggleHotkey.modifiers,
            toggleID,
            GetApplicationEventTarget(),
            0,
            &toggleRef
        )
        if toggleStatus != noErr {
            print("Failed to register toggle hotkey: \(toggleStatus)")
        }

        // Register OCR hotkey
        let ocrStatus = RegisterEventHotKey(
            storage.ocrHotkey.keyCode,
            storage.ocrHotkey.modifiers,
            ocrID,
            GetApplicationEventTarget(),
            0,
            &ocrRef
        )
        if ocrStatus != noErr {
            print("Failed to register OCR hotkey: \(ocrStatus)")
        }
    }

    // MARK: - Accessors for the C handler

    nonisolated func fireToggle() { toggleCallback() }
    nonisolated func fireOCR() { ocrCallback() }
}

// MARK: - Carbon Event Handler

private func hotkeyHandler(
    _: EventHandlerCallRef?,
    event: EventRef?,
    _: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }

    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )
    guard status == noErr else { return status }

    DispatchQueue.main.async {
        guard let manager = HotkeyManager.shared else { return }
        if hotKeyID.signature == OSType(0x434C4354) && hotKeyID.id == 1 {
            manager.fireToggle()
        } else if hotKeyID.signature == OSType(0x4F435220) && hotKeyID.id == 2 {
            manager.fireOCR()
        }
    }
    return noErr
}
