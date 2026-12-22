// --- Module Summary ---
// What: Verify background-write classification, blind-target eligibility and latest-transcript storage.
// Connects to: DeliveryPolicy.swift, LatestTranscript.swift, RendererAccess.swift, Domain.swift and test_delivery.py.
// Phase: 9 — implementation 2026-12-07.
// Decisions: B21; synthetic text only, no Accessibility, keyboard events or pasteboard writes.
import Foundation

func require(_ condition: Bool, _ label: String) {
    if !condition { fputs("FAILED: \(label)\n", stderr); exit(1) }
}
@main struct DeliveryChecks {
    static func main() {
        switch CommandLine.arguments[1] {
        case "background": background()
        case "blind": blind()
        case "renderer": renderer()
        case "latest": latest(URL(fileURLWithPath: CommandLine.arguments[2]))
        default: require(false, "unknown mode")
        }
    }
    static func background() {
        let saved = "Hallo ", expected = "Hallo wereld"
        require(DeliveryPolicy.backgroundOutcome(saved: saved, expected: expected, readBack: expected) == .delivered, "exact write delivered")
        require(DeliveryPolicy.backgroundOutcome(saved: saved, expected: expected, readBack: "Hallo\u{00a0}wereld") == .delivered,
                "non-breaking space accepted")
        require(DeliveryPolicy.backgroundOutcome(saved: saved, expected: expected, readBack: saved) == .unsupported, "untouched field falls back")
        require(DeliveryPolicy.backgroundOutcome(saved: saved, expected: expected, readBack: "Hallo wer") == .uncertain, "partial write is uncertain")
        require(DeliveryPolicy.backgroundOutcome(saved: saved, expected: expected, readBack: nil) == .uncertain, "unreadable field is uncertain")
    }
    static func blind() {
        require(DeliveryPolicy.allowsBlind(focusReadable: false, role: "", subrole: "", enabled: nil), "no accessible focus may be blind")
        require(DeliveryPolicy.allowsBlind(focusReadable: true, role: "AXTextArea", subrole: "", enabled: true),
                "terminal text area (reported read-only) may be blind")
        require(DeliveryPolicy.allowsBlind(focusReadable: true, role: "AXGroup", subrole: "", enabled: true), "custom editor may be blind")
        require(DeliveryPolicy.allowsBlind(focusReadable: true, role: "AXUnknownTerminalView", subrole: "", enabled: nil),
                "unknown roles are allowed universally")
        for inert in ["AXButton", "AXMenuItem", "AXList", "AXOutline", "AXTable", "AXLink", "AXCheckBox", "AXSlider"] {
            require(!DeliveryPolicy.allowsBlind(focusReadable: true, role: inert, subrole: "", enabled: true), inert + " refused")
        }
        require(!DeliveryPolicy.allowsBlind(focusReadable: true, role: "AXTextField", subrole: "AXSecureTextField", enabled: true),
                "password refused")
        require(DeliveryPolicy.prefersTyping(role: "AXTextArea", editable: false), "terminal output keeps typed input")
        require(!DeliveryPolicy.prefersTyping(role: "AXTextArea", editable: true) &&
                !DeliveryPolicy.prefersTyping(role: "", editable: false), "other apps may paste")
        require(!DeliveryPolicy.allowsBlind(focusReadable: true, role: "AXTextField", subrole: "", enabled: false), "disabled refused")
    }
    static func renderer() {
        require(RendererAccess.isWebRenderer(bundleID: "com.google.antigravity", frameworks: ["Electron Framework.framework"]),
                "Electron editor uses window-guarded typing")
        require(RendererAccess.isWebRenderer(bundleID: nil, frameworks: ["Chromium Framework.framework"]), "Chromium detected")
        require(RendererAccess.isWebRenderer(bundleID: "com.spotify.client", frameworks: []), "known Electron bundle detected")
        require(!RendererAccess.isWebRenderer(bundleID: "com.apple.TextEdit", frameworks: []), "native app keeps verified typing")
    }
    static func latest(_ root: URL) {
        let store = LatestTranscript(project: root)
        require(store.text == nil, "starts empty")
        require(!store.save("   "), "blank transcript refused")
        require(store.save("Eerste tekst"), "first transcript saved")
        require(store.save("Tweede tekst"), "second transcript replaces first")
        require(store.text == "Tweede tekst", "memory holds latest")
        let reloaded = LatestTranscript(project: root)
        require(reloaded.text == "Tweede tekst", "latest survives restart")
        let file = root.appendingPathComponent("runtime/laatste-transcriptie.txt")
        let mode = (try? FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber)?.intValue
        require(mode == 0o600, "private file permissions")
    }
}
