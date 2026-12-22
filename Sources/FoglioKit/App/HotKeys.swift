import AppKit
import Carbon.HIToolbox

/// Scorciatoie globali. L'API Carbon è l'unica che non richiede il permesso di Accessibilità.
@MainActor
final class HotKeys {
    static let shared = HotKeys()
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var installed = false

    func register(_ items: [(key: Int, action: () -> Void)]) {
        unregister()
        installHandler()
        for (i, item) in items.enumerated() {
            let id = UInt32(i + 1)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(item.key), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x464F_474C, id: id),
                                             GetApplicationEventTarget(), 0, &ref)
            guard status == noErr, let ref else { NSLog("Foglio: scorciatoia globale non disponibile (\(status))"); continue }
            refs.append(ref)
            actions[id] = item.action
        }
    }

    func unregister() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        actions = [:]
    }

    private func installHandler() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let key = id.id
            MainActor.assumeIsolated { HotKeys.shared.actions[key]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
