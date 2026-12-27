import Carbon

/// Global hotkey through Carbon: works without Accessibility permission.
final class HotKey {
    private static var handlers: [UInt32: () -> Void] = [:]
    private static var handlerInstalled = false

    private let id: UInt32
    private var ref: EventHotKeyRef?

    init(id: UInt32) {
        self.id = id
    }

    deinit {
        unregister()
    }

    @discardableResult
    func register(keyCode: UInt32, modifiers: UInt32, handler: @escaping () -> Void) -> OSStatus {
        unregister()
        HotKey.installHandlerIfNeeded()
        let hotKeyID = EventHotKeyID(signature: OSType(0x5348_4D4B), id: id) // 'SHMK'
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr { HotKey.handlers[id] = handler }
        return status
    }

    func unregister() {
        // A cancelled session may deinitialize after the next one has reused its ID.
        guard let ref else { return }
        UnregisterEventHotKey(ref)
        self.ref = nil
        HotKey.handlers[id] = nil
    }

    private static func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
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
            guard status == noErr, hotKeyID.signature == 0x5348_4D4B,
                  let handler = HotKey.handlers[hotKeyID.id] else { return OSStatus(eventNotHandledErr) }
            // Bind this event to the request that received it, even across a quick restart.
            DispatchQueue.main.async { handler() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
