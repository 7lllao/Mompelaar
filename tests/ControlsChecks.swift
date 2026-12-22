// --- Module Summary ---
// What: Verify Escape is scoped to active dictation and cannot be confused with start/stop, and that the string rests in silence.
// Connects to: DictationKeys.swift, HotKey.swift, WaveformDisplay.swift and test_controls.py.
// Phase: 7 — implementation 2026-11-11.
// Decisions: B19; inspect explicit commands only, never synthesize keyboard input in this test.
import Foundation

func require(_ value: Bool, _ reason: String) {
    if !value { fputs("FAILED: \(reason)\n", stderr); exit(1) }
}
@main struct ControlsChecks {
    static func main() {
        if CommandLine.arguments[1] == "phases" {
            let phases: [(DictationPhase, Bool)] = [(.idle,false),(.pending,false),(.armed,true),
                                                   (.recording,true),(.processing,true),(.inserting,true)]
            for (phase, expected) in phases { require(phase.canCancelWithEscape == expected, "Escape scope") }
        } else if CommandLine.arguments[1] == "string" {
            var display = WaveformDisplay()
            require(display.push(0) == 0 && display.push(.nan) == 0, "no artificial speech")
            require(display.push(0.2) > 0.2, "soft speech boosted")
            require(display.push(2) <= 1, "bounded meter")
            for _ in 0..<16 { _ = display.push(0) }
            require(display.value == 0, "silence settles flat")
            _ = display.push(0.7); display.reset()
            require(display.value == 0, "new recording empty")
        } else {
            require(HotKey.command(signature: 0x44494354, id: 1, cancellationEnabled: false) == .toggle, "normal shortcut remains available")
            require(HotKey.command(signature: 0x44494354, id: 1, cancellationEnabled: true) == .toggle, "normal shortcut never cancels")
            require(HotKey.command(signature: 0x44494354, id: 2, cancellationEnabled: true) == .cancel, "Escape cancels")
            require(HotKey.command(signature: 0x44494354, id: 2, cancellationEnabled: false) == nil, "Escape free when inactive")
            require(HotKey.command(signature: 0, id: 1, cancellationEnabled: true) == nil, "foreign shortcut rejected")
            require(HotKey.command(signature: 0x44494354, id: 99, cancellationEnabled: true) == nil, "unknown command rejected")
        }
    }
}
