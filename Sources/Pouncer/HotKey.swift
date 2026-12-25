import Carbon.HIToolbox

/// ⌃⌥⌘P anywhere brings the normal pointer back, or the cat. Registering one shortcut like this needs no permission.
@MainActor final class HotKey {
    private var hotKey: EventHotKeyRef?, handler: EventHandlerRef?
    private let action: @MainActor () -> Void

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, me in
            MainActor.assumeIsolated { Unmanaged<HotKey>.fromOpaque(me!).takeUnretainedValue().action() }
            return noErr
        }, 1, &type, me, &handler)
        let id = EventHotKeyID(signature: 0x504F_554E /* POUN */, id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_P), UInt32(controlKey | optionKey | cmdKey), id, GetEventDispatcherTarget(), 0, &hotKey)
    }
}
