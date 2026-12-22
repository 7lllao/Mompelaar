// --- Module Summary ---
// What: Verify renderer activation selection, callback order and lifetime caching.
// Connects to: RendererAccess.swift and test_renderer.py; no Accessibility calls.
// Phase: 8 — implementation 2026-11-11.
// Decisions: B20; injected requests contain no user interface data.
import Foundation

func check(_ condition: Bool, _ message: String) {
    if !condition { fputs("FAILED: \(message)\n", stderr); exit(1) }
}
@main struct RendererChecks {
    static func main() {
        let access = RendererAccess()
        let date = Date(timeIntervalSince1970: 100)
        var events: [String] = []
        var success = true
        func prepare(_ frameworks: Set<String>, pid: Int32 = 12, launched: Date? = date, bundle: String? = nil) {
            access.prepare(pid: pid, launched: launched, bundleID: bundle, frameworks: frameworks,
                           readRole: { events.append("role") }, enable: { events.append($0); return success })
        }
        switch CommandLine.arguments[1] {
        case "electron":
            prepare(["Electron Framework.framework"])
            prepare([], pid: 13, bundle: "org.whispersystems.signal-desktop")
            prepare([], pid: 14, bundle: "com.spotify.client")
            prepare(["Electron Framework.framework", "Codex Framework.framework"], pid: 15)
            check(events == Array(repeating: "AXManualAccessibility", count: 4), "existing Electron activation")
        case "chromium":
            prepare(["Codex Framework.framework"])
            prepare(["Chromium Framework.framework"], pid: 13)
            check(events == ["role", "AXEnhancedUserInterface", "role", "AXEnhancedUserInterface"], "cold renderer order")
        case "native":
            prepare(["Sparkle.framework"])
            prepare([], bundle: "local.fixture.native")
            check(events.isEmpty, "no activation of ordinary native apps")
        case "failure":
            success = false; prepare(["Codex Framework.framework"])
            success = true; prepare(["Codex Framework.framework"])
            prepare(["Codex Framework.framework"])
            check(events == ["role", "AXEnhancedUserInterface", "role", "AXEnhancedUserInterface"], "failure not cached")
        case "lifetime":
            prepare(["Codex Framework.framework"]); prepare(["Codex Framework.framework"])
            prepare(["Codex Framework.framework"], launched: date.addingTimeInterval(1))
            prepare(["Codex Framework.framework"], pid: 13)
            check(events == ["role", "AXEnhancedUserInterface", "role", "AXEnhancedUserInterface", "role", "AXEnhancedUserInterface"], "each new lifetime prepared")
        case "unknown":
            prepare(["Codex Framework.framework"], launched: nil)
            prepare(["Codex Framework.framework"], launched: nil)
            check(events == ["role", "AXEnhancedUserInterface", "role", "AXEnhancedUserInterface"], "unknown lifetime not cached")
        default: check(false, "unknown test")
        }
    }
}
