// --- Module Summary ---
// What: Decide how a transcript may be delivered: background write result and blind-target eligibility.
// Connects to: BackgroundWrite.swift, BlindTarget.swift and tests/DeliveryChecks.swift.
// Phase: 11 — terminals keep typed input 2026-12-22 (phase 9 base 2026-12-07).
// Decisions: B21/B22/B25; an unchanged field may fall back to typing; blind input is universal except inert or secure controls.
import Foundation

enum BackgroundOutcome: Equatable {
    case delivered
    case unsupported
    case uncertain
}
enum DeliveryPolicy {
    static func backgroundOutcome(saved: String, expected: String, readBack: String?) -> BackgroundOutcome {
        guard let readBack = readBack else { return .uncertain }
        let visible = readBack.replacingOccurrences(of: "\u{00a0}", with: " ")
        if visible == expected { return .delivered }
        if readBack == saved { return .unsupported }
        return .uncertain
    }
    /// Controls that never take typed text; typing there would trigger shortcuts or type-select instead.
    static let inertRoles: Set<String> = ["AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton",
                                          "AXMenu", "AXMenuBar", "AXMenuItem", "AXMenuBarItem", "AXLink", "AXSlider",
                                          "AXIncrementor", "AXImage", "AXList", "AXOutline", "AXTable", "AXRow", "AXCell",
                                          "AXTabGroup", "AXDisclosureTriangle", "AXColorWell", "AXToolbar", "AXScrollBar"]
    /// Terminals report read-only output. Command-line apps fold long pastes into a placeholder, so typing keeps the text readable.
    static func prefersTyping(role: String, editable: Bool) -> Bool { role == "AXTextArea" && !editable }
    /// Universal fallback for every app without a verifiable field (terminals report a read-only text area).
    static func allowsBlind(focusReadable: Bool, role: String, subrole: String, enabled: Bool?) -> Bool {
        if !focusReadable { return true }
        guard !subrole.localizedCaseInsensitiveContains("secure"), enabled != false else { return false }
        return !inertRoles.contains(role)
    }
}
