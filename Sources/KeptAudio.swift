// --- Module Summary ---
// What: Remove sound and leftovers that are more than a day old: failed recordings, broken off sessions and phone uploads.
// Connects to: main.swift (at the start and every hour), AudioCapture.swift, PhoneInbox.swift and PhoneStore.swift, which make
//              these folders; tests/CompatibilityChecks.swift.
// Phase: 18 — implementation 2026-12-22.
// Decisions: B45; recognised sound is removed at once by Controller.swift and PhoneDictation.swift, this is only for the rest.
//            Phone recordings that still wait for recognition are never touched.
import Foundation

enum KeptAudio {
    /// Long enough to rescue a recording that could not be recognised.
    static let longest: TimeInterval = 24 * 3600

    static func removeOld(in root: URL = AppFolder.root, now: Date = Date()) {
        let runtime = root.appendingPathComponent("runtime"), phone = runtime.appendingPathComponent("telefoon")
        let sessions = contents(runtime).filter { UUID(uuidString: $0.lastPathComponent) != nil }
        let texts = contents(phone.appendingPathComponent("verwerken")).filter { $0.pathExtension != "wav" }
        let handled = contents(phone.appendingPathComponent("klaar")), unfinished = contents(phone.appendingPathComponent("ontvangst"))
        for item in sessions + texts + handled + unfinished {
            guard let changed = lastChange(item), now.timeIntervalSince(changed) > longest else { continue }
            do { try FileManager.default.removeItem(at: item) }
            catch { NSLog("Oude opname niet opgeruimd; controleer runtime.") }
        }
    }
    private static func contents(_ folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }
    /// The newest change of a file, or of a folder and the files in it; nil when that is unknown, so it stays.
    private static func lastChange(_ item: URL) -> Date? {
        let dates = ([item] + contents(item)).map { try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date }
        return dates.contains { $0 == nil } ? nil : dates.compactMap { $0 }.max()
    }
}
