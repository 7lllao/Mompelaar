// --- Module Summary ---
// What: Gate ordinary editable fields and exclude this helper and secure controls.
// Connects to: TargetField.swift and tests/ExtensionChecks.swift.
// Phase: 6 — implementation 2026-11-11.
// Decisions: B07; unsupported fields never fall back to blind typing.
import Foundation

enum TargetPolicy {
    static func accepts(role: String, subrole: String, writable: Bool, enabled: Bool? = nil) -> Bool {
        return ["AXTextField", "AXTextArea", "AXComboBox"].contains(role) &&
            subrole != "AXSecureTextField" && writable && enabled != false
    }
    static func acceptsKeyboard(role: String, subrole: String, enabled: Bool?, editable: Bool?) -> Bool {
        return ["AXTextField", "AXTextArea", "AXComboBox"].contains(role) &&
            !subrole.localizedCaseInsensitiveContains("secure") && enabled != false && editable != false
    }
    static func allowsApplication(pid: Int32, ownPID: Int32, bundleID: String?, ownBundleID: String) -> Bool {
        return pid > 0 && pid != ownPID && bundleID != ownBundleID
    }
}
