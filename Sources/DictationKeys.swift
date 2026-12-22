// --- Module Summary ---
// What: Define dictation phases and the explicit keyboard commands allowed during them.
// Connects to: Controller.swift, HotKey.swift and tests/ControlsChecks.swift.
// Phase: 7 — implementation 2026-11-11.
// Decisions: B19; Escape belongs only to an active operation, never idle or pending recovery.
import Foundation

enum DictationPhase {
    case idle, armed, recording, processing, inserting, pending
    var canCancelWithEscape: Bool {
        switch self {
        case .armed, .recording, .processing, .inserting: return true
        case .idle, .pending: return false
        }
    }
}
enum DictationCommand { case toggle, cancel }
