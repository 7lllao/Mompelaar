// --- Module Summary ---
// What: Capture and safely update one explicitly selected editable text field.
// Connects to: Domain.swift and Controller.swift; macOS Accessibility API.
// Phase: 9 — implementation 2026-12-07.
// Decisions: B06/B07/B13/B21; verified input, re-identify a re-rendered field only by window and unchanged text.
import AppKit
import ApplicationServices

final class TargetField: ReturnDestination {
    let applicationName: String
    private(set) var element: AXUIElement
    let pid: pid_t
    let saved: TextSnapshot
    let webRenderer: Bool
    let placeholder: String
    let window: AXUIElement?
    private var returning: TargetReturn?
    var insertionCancelled = false
    var attemptedWrite = false

    private init(element: AXUIElement, pid: pid_t, saved: TextSnapshot, placeholder: String, applicationName: String,
                 webRenderer: Bool) {
        self.webRenderer = webRenderer
        self.element = element
        self.window = Self.containingWindow(element)
        self.pid = pid
        self.applicationName = applicationName
        self.saved = saved
        self.placeholder = placeholder
    }
    static func promptForAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    static func focused() throws -> TargetField {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
              TargetPolicy.allowsApplication(pid: app.processIdentifier, ownPID: ProcessInfo.processInfo.processIdentifier,
                                             bundleID: app.bundleIdentifier, ownBundleID: AppIdentity.bundleID) else {
            throw DictationFailure(L("Click in an editable text field of another app."))
        }
        FieldAccess.prepare(app)
        let application = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value = value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            throw DictationFailure(L("This field is not accessible. Choose another text field."))
        }
        let element = value as! AXUIElement
        let role = string(element, kAXRoleAttribute)
        guard TargetPolicy.acceptsKeyboard(role: role, subrole: string(element, kAXSubroleAttribute),
                                   enabled: boolean(element, kAXEnabledAttribute), editable: FieldAccess.keyboardEditable(element)) else {
            throw DictationFailure(L("This is not a supported input field. Click in a text field."))
        }
        let saved = try snapshot(element)
        _ = try InsertionPlan.make(saved: saved, current: saved, transcript: "controle")
        let hint = string(element, "AXPlaceholderValue")
        let placeholder = hint.isEmpty ? string(element, kAXDescriptionAttribute) : hint
        return TargetField(element: element, pid: app.processIdentifier, saved: saved, placeholder: placeholder,
                           applicationName: app.localizedName ?? L("the chosen app"), webRenderer: FieldAccess.isWebRenderer(app))
    }
    func isUnchanged() -> Bool {
        guard let other = try? Self.focused() else { return false }
        return matches(other) && saved == other.saved
    }
    private func matches(_ other: TargetField) -> Bool {
        guard pid == other.pid, CFEqual(element, other.element) else { return false }
        guard let window = window else { return true }
        guard let otherWindow = other.window else { return false }
        return CFEqual(window, otherWindow)
    }
    func insert(_ transcript: String, completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            guard isUnchanged() else { throw DictationFailure(L("The target field has changed. Choose a field again.")) }
            let parts = try TypingText.parts(try plannedInsertion(transcript))
            insertionCancelled = false
            send(parts, at: 0, expected: saved, completion: completion)
        } catch { completion(.failure(error)) }
    }
    /// The exact text to type at the saved caret, including spacing towards neighbouring text.
    func plannedInsertion(_ transcript: String) throws -> String {
        let normalized = try TypingText.normalized(transcript)
        let plan = try InsertionPlan.make(saved: saved, current: saved, transcript: normalized)
        return showsPlaceholder ? normalized : plan.insertion
    }
    private var showsPlaceholder: Bool { !placeholder.isEmpty && saved.text == placeholder }
    var endsAtCaret: Bool { showsPlaceholder || saved.caret.location == saved.text.utf16.count }
    func cancelInsertion() {
        insertionCancelled = true
        returning?.cancel()
    }
    func isContentUnchanged() -> Bool {
        guard relocateIfStale(), let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
              TargetPolicy.acceptsKeyboard(role: Self.string(element, kAXRoleAttribute),
                                   subrole: Self.string(element, kAXSubroleAttribute),
                                   enabled: Self.boolean(element, kAXEnabledAttribute), editable: FieldAccess.keyboardEditable(element)) else { return false }
        return (try? FieldAccess.text(element)) == saved.text
    }
    func restoreFocus(completion: @escaping (Result<Void, Error>) -> Void) {
        guard !insertionCancelled else { completion(.failure(DictationFailure(L("Cancelled.")))); return }
        let operation = TargetReturn(target: self)
        returning = operation
        operation.restore { [weak self] result in
            self?.returning = nil
            completion(result)
        }
    }
    func requestReturn() throws {
        guard isContentUnchanged(), let window = window,
              let app = NSRunningApplication(processIdentifier: pid) else {
            throw DictationFailure(L("The first window cannot be brought back. Your text is ready."))
        }
        // macOS 14 may ignore activate() from a background app; the Accessibility frontmost request is the second route.
        let activated = app.activate(options: [])
        let frontmost = AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString,
                                                     kCFBooleanTrue) == .success
        guard activated || frontmost else {
            throw DictationFailure(L("The first window cannot be brought back. Your text is ready."))
        }
        let raised = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        guard raised == .success || raised == .actionUnsupported else {
            throw DictationFailure(L("The first window is no longer available. Your text is ready."))
        }
    }
    func restoreCaretIfFocused() throws -> Bool {
        guard !insertionCancelled, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let window = window,
              let focusedWindow = Self.related(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute),
              CFEqual(window, focusedWindow) else { return false }
        guard let current = try? Self.focused(), current.pid == pid, CFEqual(element, current.element) else {
            guard AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success else {
                throw DictationFailure(L("The first field cannot be activated again. Your text is ready."))
            }
            return false
        }
        guard current.saved.text == saved.text else { throw DictationFailure(L("The text in the first field has changed.")) }
        if current.saved.caret != saved.caret {
            var range = CFRange(location: saved.caret.location, length: saved.caret.length)
            guard let value = AXValueCreate(.cfRange, &range),
                  AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success else {
                throw DictationFailure(L("The original cursor cannot be restored. Your text is ready."))
            }
        }
        return isUnchanged()
    }
    /// Web renderers may replace the field's accessibility node; accept the app's focused field only in the same window with the same text.
    private func relocateIfStale() -> Bool {
        var role: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .invalidUIElement else { return true }
        guard let window = window,
              let candidate = Self.related(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute),
              let candidateWindow = Self.containingWindow(candidate), CFEqual(window, candidateWindow),
              TargetPolicy.acceptsKeyboard(role: Self.string(candidate, kAXRoleAttribute),
                                           subrole: Self.string(candidate, kAXSubroleAttribute),
                                           enabled: Self.boolean(candidate, kAXEnabledAttribute),
                                           editable: FieldAccess.keyboardEditable(candidate)),
              (try? FieldAccess.text(candidate)) == saved.text else { return false }
        element = candidate
        return true
    }
    private static func containingWindow(_ element: AXUIElement) -> AXUIElement? {
        if let window = related(element, kAXWindowAttribute) { return window }
        var ancestor = element
        for _ in 0..<64 {
            if string(ancestor, kAXRoleAttribute) == kAXWindowRole { return ancestor }
            guard let parent = related(ancestor, kAXParentAttribute) else { return nil }
            ancestor = parent
        }
        return nil
    }
    static func related(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value = value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    private func currentSnapshot() throws -> TextSnapshot {
        guard !insertionCancelled, let other = try? Self.focused(),
              matches(other) else {
            throw DictationFailure(L("Input stopped: the chosen field is no longer active."))
        }
        return other.saved
    }
    private func send(_ parts: [String], at index: Int, expected: TextSnapshot,
                      completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            guard try currentSnapshot() == expected else {
                throw DictationFailure(L("The field or the cursor changed; further input was stopped."))
            }
            guard index < parts.count else { completion(.success(())); return }
            let units = Array(parts[index].utf16)
            guard let source = CGEventSource(stateID: .privateState),
                  let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                throw DictationFailure(L("macOS could not create the text input."))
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
            awaitAcknowledgement(parts, at: index, before: expected, remaining: 15, completion: completion)
        } catch { completion(.failure(error)) }
    }
    private func awaitAcknowledgement(_ parts: [String], at index: Int, before: TextSnapshot, remaining: Int,
                                      completion: @escaping (Result<Void, Error>) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [self] in
            do {
                let after = try currentSnapshot()
                if TypingText.acknowledges(before: before, after: after, part: parts[index], placeholder: placeholder) {
                    send(parts, at: index + 1, expected: after, completion: completion)
                } else if remaining > 0 {
                    awaitAcknowledgement(parts, at: index, before: before, remaining: remaining - 1, completion: completion)
                } else {
                    recordDiagnostic(before: before, after: after, part: parts[index])
                    throw DictationFailure(L("The text input was not confirmed; further input was stopped."))
                }
            } catch { completion(.failure(error)) }
        }
    }
    private func recordDiagnostic(before: TextSnapshot, after: TextSnapshot, part: String) {
        let counts = ["voor_tekens": before.text.utf16.count, "na_tekens": after.text.utf16.count,
                      "voor_cursor": before.caret.location, "na_cursor": after.caret.location,
                      "portie_tekens": part.utf16.count, "hint_tekens": placeholder.utf16.count]
        do {
            let data = try JSONSerialization.data(withJSONObject: counts)
            try data.write(to: AppFolder.dictations.appendingPathComponent("typing-status.json"), options: .atomic)
        } catch { NSLog("Invoerdiagnose kon niet worden opgeslagen.") }
    }
    static func snapshot(_ element: AXUIElement) throws -> TextSnapshot {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &raw) == .success,
              let raw = raw, CFGetTypeID(raw) == AXValueGetTypeID() else {
            throw DictationFailure(L("The cursor position is not available. Choose another field."))
        }
        var range = CFRange()
        guard AXValueGetValue(raw as! AXValue, .cfRange, &range), range.location >= 0, range.length >= 0 else {
            throw DictationFailure(L("The cursor position is invalid."))
        }
        return TextSnapshot(text: try FieldAccess.text(element), caret: NSRange(location: range.location, length: range.length))
    }
    static func string(_ element: AXUIElement, _ attribute: String) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return "" }
        return value as? String ?? ""
    }
    static func boolean(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? Bool
    }
}
