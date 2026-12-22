// --- Module Summary ---
// What: Boost genuine speech for the display while smoothly returning silence to zero.
// Connects to: LevelMeter.swift and ControlsChecks.swift; capture/voice detection are unchanged.
// Phase: 5 — implementation 2026-11-11.
// Decisions: B14; visualization gain only, no artificial wave motion.
import Foundation

struct WaveformDisplay {
    private(set) var value: Float = 0
    mutating func push(_ level: Float) -> Float {
        let signal = level.isFinite && level > 0.15 ? min(1, Float(pow(Double(level), 0.7)) * 1.25) : 0
        value = max(signal, value * 0.55)
        if value < 0.02 { value = 0 }
        return value
    }
    mutating func reset() { value = 0 }
}
