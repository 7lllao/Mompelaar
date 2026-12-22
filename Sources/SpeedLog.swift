// --- Module Summary ---
// What: Record per dictation how long recognition and insertion took after Stop.
// Connects to: Controller.swift and PhoneDictation.swift; writes runtime/snelheid.jsonl.
// Phase: 12 — phone recordings 2026-12-22 (phase 11 base 2026-12-22).
// Decisions: B25/B26; durations, counts and the route only — never text, app names or audio.
import Foundation

struct SpeedLog {
    private var stopped: Date?
    private var recognised: Date?
    private var entry: [String: Any] = [:]

    mutating func stopped(after audioSeconds: TimeInterval) {
        self = SpeedLog()
        stopped = Date()
        entry["opname_s"] = Self.rounded(audioSeconds)
    }
    mutating func transcribed(characters: Int, live: Bool) {
        guard let stopped = stopped else { return }
        let now = Date()
        recognised = now
        entry["herkennen_na_stop_s"] = Self.rounded(now.timeIntervalSince(stopped))
        entry["tekens"] = characters
        entry["tijdens_spreken"] = live
    }
    mutating func delivered(_ result: DeliveryResult, route: String) {
        guard let recognised = recognised else { return }
        entry["invoegen_s"] = Self.rounded(Date().timeIntervalSince(recognised))
        entry["route"] = route
        switch result {
        case .delivered: entry["uitkomst"] = "ingevoegd"
        case .held: entry["uitkomst"] = "klaargezet"
        case .uncertain: entry["uitkomst"] = "onzeker"
        }
        finish()
    }
    /// Phone text is shown for copying, not inserted; the time counts from the arrival of the complete recording.
    mutating func shownFromPhone() {
        entry["route"] = "telefoon"
        entry["uitkomst"] = "getoond"
        finish()
    }
    private mutating func finish() {
        entry["moment"] = ISO8601DateFormatter().string(from: Date())
        write()
        self = SpeedLog()
    }
    private func write() {
        let file = AppFolder.dictations.appendingPathComponent("snelheid.jsonl")
        do {
            var line = try JSONSerialization.data(withJSONObject: entry, options: .sortedKeys)
            line.append(0x0a)
            if !FileManager.default.fileExists(atPath: file.path) { try Data().write(to: file) }
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } catch { NSLog("Snelheidsmeting kon niet worden bewaard.") }
    }
    private static func rounded(_ seconds: TimeInterval) -> Double { (seconds * 100).rounded() / 100 }
}
