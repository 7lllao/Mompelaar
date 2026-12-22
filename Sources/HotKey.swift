// --- Module Summary ---
// What: Register explicit start/stop and operation-scoped Escape without monitoring typed text.
// Connects to: Controller.swift, Shortcut.swift, DictationKeys.swift and Carbon Event Manager.
// Phase: 16 — own choice of shortcut 2026-12-22 (phase 7 base 2026-11-11).
// Decisions: B19/B34; dispatch by signature/id and invalidate queued cancellation when a session ends.
import Carbon
import Foundation

final class HotKey {
    private var reference: EventHotKeyRef?
    private var inUse: Shortcut?
    private var cancellationReference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var cancellationRequested = false
    private var cancellationEpoch = 0
    var action: (() -> Void)?
    var cancel: (() -> Void)?
    static func command(signature: UInt32, id: UInt32, cancellationEnabled: Bool) -> DictationCommand? {
        guard signature == 0x44494354 else { return nil }
        if id == 1 { return .toggle }
        return id == 2 && cancellationEnabled ? .cancel : nil
    }
    /// Exclusive: while this app holds the keys, no other app reacts to them too, so two dictation apps can never type
    /// at the same time. The shortcut in use stays when the new one is refused.
    func use(_ shortcut: Shortcut) -> Bool {
        if reference != nil, inUse == shortcut { return true }
        guard shortcut.isUsable, installHandler() else { return false }
        var fresh: EventHotKeyRef?
        guard RegisterEventHotKey(UInt32(shortcut.key), UInt32(shortcut.modifiers), EventHotKeyID(signature: 0x44494354, id: 1),
                                  GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &fresh) == noErr else { return false }
        release()
        reference = fresh; inUse = shortcut
        return true
    }
    func release() {
        if let reference = reference { UnregisterEventHotKey(reference) }
        reference = nil
    }
    private func installHandler() -> Bool {
        guard handler == nil else { return true }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, data in
            guard let event = event, let data = data else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier) == noErr,
                  identifier.signature == 0x44494354, [1,2].contains(identifier.id) else { return OSStatus(eventNotHandledErr) }
            Unmanaged<HotKey>.fromOpaque(data).takeUnretainedValue().enqueue(identifier)
            return noErr
        }
        return InstallEventHandler(GetApplicationEventTarget(), callback, 1, &type,
                                   Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
    }
    func setCancellationEnabled(_ enabled: Bool) -> Bool {
        if enabled == cancellationRequested { return !enabled || cancellationReference != nil }
        cancellationRequested = enabled; cancellationEpoch += 1
        if !enabled {
            if let reference = cancellationReference { UnregisterEventHotKey(reference) }
            cancellationReference = nil
            return true
        }
        guard handler != nil else { return false }
        let id = EventHotKeyID(signature: 0x44494354, id: 2)
        return RegisterEventHotKey(UInt32(kVK_Escape), 0, id, GetApplicationEventTarget(),
                                  OptionBits(kEventHotKeyExclusive), &cancellationReference) == noErr
    }
    private func enqueue(_ identifier: EventHotKeyID) {
        let epoch = cancellationEpoch
        DispatchQueue.main.async { [self] in
            if identifier.id == 2 && epoch != cancellationEpoch { return }
            switch Self.command(signature: identifier.signature, id: identifier.id,
                                cancellationEnabled: cancellationReference != nil) {
            case .toggle: action?()
            case .cancel: cancel?()
            case nil: break
            }
        }
    }
    deinit {
        if let reference = cancellationReference { UnregisterEventHotKey(reference) }
        release()
        if let handler = handler { RemoveEventHandler(handler) }
    }
}
