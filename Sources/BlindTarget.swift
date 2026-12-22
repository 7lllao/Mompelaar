// --- Module Summary ---
// What: Remember app and window, and paste or type there only while that window is in front.
// Connects to: DeliveryPolicy.swift, PasteInput.swift, TargetField.swift (AX helpers), Domain.swift and Delivery.swift.
// Phase: 11 — paste and fast typing 2026-12-22 (phase 9 base 2026-12-07).
// Decisions: B21/B25; no focus stealing, no input during secure input, stop at any app or window change.
// Also guards input into a confirmed field after returning to its window.
import AppKit
import ApplicationServices
import Carbon

final class BlindTarget {
    /// Between portions of 16 characters; long enough to keep the main thread free, too short to notice.
    private static let typingInterval: TimeInterval = 0.002
    let applicationName: String
    let pid: pid_t
    private let window: AXUIElement
    private let prefersTyping: Bool
    private(set) var route = "typen"
    private var cancelled = false
    private(set) var attemptedWrite = false

    private init(pid: pid_t, window: AXUIElement, applicationName: String, prefersTyping: Bool = false) {
        self.pid = pid; self.window = window; self.applicationName = applicationName; self.prefersTyping = prefersTyping
    }
    /// Returns nil when the focused element is a verifiable field: that field must use the verified route.
    static func focused() -> BlindTarget? {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(), let app = NSWorkspace.shared.frontmostApplication,
              TargetPolicy.allowsApplication(pid: app.processIdentifier, ownPID: ProcessInfo.processInfo.processIdentifier,
                                             bundleID: app.bundleIdentifier, ownBundleID: AppIdentity.bundleID) else { return nil }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        guard let window = TargetField.related(application, kAXFocusedWindowAttribute) else { return nil }
        let allowed: Bool
        var prefersTyping = false
        if let element = TargetField.related(application, kAXFocusedUIElementAttribute) {
            let role = TargetField.string(element, kAXRoleAttribute)
            let subrole = TargetField.string(element, kAXSubroleAttribute)
            let enabled = TargetField.boolean(element, kAXEnabledAttribute)
            let editable = FieldAccess.keyboardEditable(element)
            let verifiable = TargetPolicy.acceptsKeyboard(role: role, subrole: subrole, enabled: enabled, editable: editable)
                && (try? TargetField.snapshot(element)) != nil
            guard !verifiable else { return nil }
            allowed = DeliveryPolicy.allowsBlind(focusReadable: true, role: role, subrole: subrole, enabled: enabled)
            prefersTyping = DeliveryPolicy.prefersTyping(role: role, editable: editable)
        } else {
            allowed = DeliveryPolicy.allowsBlind(focusReadable: false, role: "", subrole: "", enabled: nil)
        }
        guard allowed else { return nil }
        return BlindTarget(pid: app.processIdentifier, window: window, applicationName: app.localizedName ?? L("the chosen app"),
                           prefersTyping: prefersTyping)
    }
    /// Used after the field, text and caret were confirmed on return; afterwards only app and window are guarded.
    static func guarding(_ field: TargetField) -> BlindTarget? {
        guard let window = field.window else { return nil }
        return BlindTarget(pid: field.pid, window: window, applicationName: field.applicationName)
    }
    func isInFront() -> Bool {
        guard !cancelled, !IsSecureEventInputEnabled(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let current = TargetField.related(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute) else { return false }
        return CFEqual(window, current)
    }
    func cancel() { cancelled = true }
    /// Pastes when that is allowed and suits the app, otherwise types. Callers normalize the text first.
    func enter(_ text: String, completion: @escaping (Result<Void, Error>) -> Void) {
        guard !prefersTyping, PasteInput.allowed else { type(text, completion: completion); return }
        paste(text) { [self] result in
            switch result {
            case .success(.pasted): completion(.success(()))
            case .success(.ignored): type(text, completion: completion)
            case .failure(let error): completion(.failure(error))
            }
        }
    }
    func paste(_ text: String, completion: @escaping (Result<PasteInput.Outcome, Error>) -> Void) {
        guard isInFront() else { completion(.failure(notInFront())); return }
        PasteInput().offer(text, sendPaste: sendPasteShortcut) { [self] outcome in
            if outcome == .pasted { route = "plakken" }
            completion(.success(outcome))
        }
    }
    private func sendPasteShortcut() -> Bool {
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        attemptedWrite = true
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }
    private func notInFront() -> DictationFailure {
        DictationFailure(L("Input stopped: %@ is no longer in front.", applicationName))
    }
    /// Types the prepared text as-is; callers normalize it first.
    func type(_ text: String, completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            let parts = try TypingText.parts(text)
            send(parts, at: 0, completion: completion)
        } catch { completion(.failure(error)) }
    }
    private func send(_ parts: [String], at index: Int, completion: @escaping (Result<Void, Error>) -> Void) {
        guard index < parts.count else { completion(.success(())); return }
        guard isInFront() else {
            completion(.failure(notInFront()))
            return
        }
        let units = Array(parts[index].utf16)
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
            completion(.failure(DictationFailure(L("macOS could not create the text input.")))); return
        }
        for event in [down, up] {
            event.flags = []
            units.withUnsafeBufferPointer { pointer in
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: pointer.baseAddress!)
            }
        }
        attemptedWrite = true
        down.postToPid(pid)
        up.postToPid(pid)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.typingInterval) { [self] in send(parts, at: index + 1, completion: completion) }
    }
}
