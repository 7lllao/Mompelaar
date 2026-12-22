// --- Module Summary ---
// What: Request Electron accessibility and read text through public range APIs when Value is absent.
// Connects to: TargetField.swift, TargetPolicy.swift and the macOS Accessibility framework.
// Phase: 9 — implementation 2026-12-07.
// Decisions: B18/B21; bounded field reads, no focus changes and no transcript diagnostics.
import AppKit
import ApplicationServices

enum FieldAccess {
    private static let renderer = RendererAccess()
    static func prepare(_ app: NSRunningApplication) {
        let names = frameworks(app)
        let element = AXUIElementCreateApplication(app.processIdentifier)
        renderer.prepare(pid: app.processIdentifier, launched: app.launchDate,
                         bundleID: app.bundleIdentifier, frameworks: names, readRole: {
            var role: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        }, enable: { attribute in
            AXUIElementSetAttributeValue(element, attribute as CFString, kCFBooleanTrue) == .success
        })
    }
    static func isWebRenderer(_ app: NSRunningApplication) -> Bool {
        return RendererAccess.isWebRenderer(bundleID: app.bundleIdentifier, frameworks: frameworks(app))
    }
    private static func frameworks(_ app: NSRunningApplication) -> Set<String> {
        let folder = app.bundleURL?.appendingPathComponent("Contents/Frameworks", isDirectory: true)
        return Set(folder.flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path) } ?? [])
    }
    static func keyboardEditable(_ element: AXUIElement) -> Bool {
        var editable: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, "AXEditable" as CFString, &editable) == .success,
           let value = editable as? Bool { return value }
        for attribute in [kAXValueAttribute, kAXSelectedTextAttribute] {
            var settable = DarwinBoolean(false)
            if AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success,
               settable.boolValue { return true }
        }
        return false
    }
    static func text(_ element: AXUIElement) throws -> String {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success,
           let text = value as? String { return text }
        var count: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &count) == .success,
              let number = count as? NSNumber, number.intValue >= 0, number.intValue <= 256000 else { throw unreadable() }
        if number.intValue == 0 { return "" }
        var range = CFRange(location: 0, length: number.intValue)
        guard let parameter = AXValueCreate(.cfRange, &range) else { throw unreadable() }
        var attributed: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXAttributedStringForRangeParameterizedAttribute as CFString,
                                                         parameter, &attributed) == .success,
              let attributed = attributed as? NSAttributedString else { throw unreadable() }
        return attributed.string
    }
    private static func unreadable() -> DictationFailure { DictationFailure(L("The text of the field is not readable.")) }
}
