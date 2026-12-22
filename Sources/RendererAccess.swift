// --- Module Summary ---
// What: Select and request accessibility preparation for known web renderers.
// Connects to: FieldAccess.swift and RendererChecks.swift; injected activation callbacks.
// Phase: 9 — implementation 2026-12-07.
// Decisions: B20/B21; no field reads, keyboard events or system permission changes.
import Foundation

final class RendererAccess {
    private var prepared: [Int32: Date] = [:]

    static func isElectron(bundleID: String?, frameworks: Set<String>) -> Bool {
        return frameworks.contains("Electron Framework.framework") ||
            ["org.whispersystems.signal-desktop", "com.spotify.client"].contains(bundleID ?? "")
    }
    static func isChromium(frameworks: Set<String>) -> Bool {
        return !frameworks.isDisjoint(with: ["Codex Framework.framework", "Chromium Framework.framework"])
    }
    /// Web renderers report field text unreliably while typing, so typing is guarded by app and window instead.
    static func isWebRenderer(bundleID: String?, frameworks: Set<String>) -> Bool {
        return isElectron(bundleID: bundleID, frameworks: frameworks) || isChromium(frameworks: frameworks)
    }
    func prepare(pid: Int32, launched: Date?, bundleID: String?, frameworks: Set<String>,
                 readRole: () -> Void, enable: (String) -> Bool) {
        if let launched = launched, prepared[pid] == launched { return }
        let electron = Self.isElectron(bundleID: bundleID, frameworks: frameworks)
        let chromium = Self.isChromium(frameworks: frameworks)
        guard electron || chromium else { return }
        if !electron { readRole() }
        let attribute = electron ? "AXManualAccessibility" : "AXEnhancedUserInterface"
        if enable(attribute), let launched = launched { prepared[pid] = launched }
    }
}
