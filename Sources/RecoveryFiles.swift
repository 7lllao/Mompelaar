// --- Module Summary ---
// What: Keep a complete recognized session until delivery is confirmed or deliberately cancelled.
// Connects to: Controller.swift and SessionFiles in AudioCapture.swift.
// Phase: 6 — implementation 2026-11-11.
// Decisions: B17; uncertain insertion must retain the only complete WAV and transcript privately.
import Foundation

final class RecoveryFiles {
    private var session: SessionFiles?
    func hold(_ session: SessionFiles) { self.session = session }
    func delivered() -> Bool {
        let cleaned = session?.clean() ?? true
        session = nil
        return cleaned
    }
    func keep() { session?.retainForRecovery(); session = nil }
    func cancel() { _ = session?.clean(); session = nil }
}
