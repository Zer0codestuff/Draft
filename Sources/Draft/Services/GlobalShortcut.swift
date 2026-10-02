import Carbon
import Foundation

@MainActor final class GlobalShortcut {
    var onInvoke: (() -> Void)?
    var error: String?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    func register(key: Int) {
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, data in
                guard let data else { return OSStatus(eventNotHandledErr) }
                let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(data).takeUnretainedValue()
                MainActor.assumeIsolated { shortcut.onInvoke?() }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let id = EventHotKeyID(signature: 0x44524654, id: 1)
        let status = RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey)
        error = status == noErr ? nil : "This shortcut is in use. Choose another one in Settings."
    }
}
