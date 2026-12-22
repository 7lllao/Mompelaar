// --- Module Summary ---
// What: Keep only the current recording's bounded, finite microphone levels.
// Connects to: LevelMeter.swift and tests/ExtensionChecks.swift.
// Phase: 2 — implementation 2026-11-10.
// Decisions: B08; resetting removes every level from the previous recording.
import Foundation

struct LevelHistory {
    private(set) var levels = Array(repeating: Float(0), count: 24)
    mutating func push(_ level: Float) {
        levels.removeFirst()
        levels.append(level.isFinite ? min(1, max(0, level)) : 0)
    }
    mutating func reset() { levels = Array(repeating: 0, count: levels.count) }
}
