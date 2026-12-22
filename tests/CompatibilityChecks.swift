// --- Module Summary ---
// What: Verify complete long audio delivery, settled cancellation and ordinary keyboard-field policy.
// Connects to: WhisperRunner.swift, TargetPolicy.swift, AudioCapture.swift and test_compatibility.py.
// Phase: 6 — implementation 2026-11-11.
// Decisions: B17/B18; synthetic bytes, no user audio or text.
import Foundation

func check(_ value: Bool, _ reason: String) {
    if !value { fputs("FAILED: \(reason)\n", stderr); exit(1) }
}
func pumpUntil(_ condition: () -> Bool) {
    let limit = Date().addingTimeInterval(5)
    while !condition() && Date() < limit {
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
    }
    check(condition(), "settled completion")
}
@main struct CompatibilityChecks {
    static func main() {
        do {
            let args = CommandLine.arguments
            if args[1] == "policy" { policy(); return }
            if args[1] == "delivery" { try delivery(URL(fileURLWithPath: args[6])); return }
            if args[1] == "retain" { try retain(URL(fileURLWithPath: args[6])); return }
            let runner = WhisperRunner(binary: URL(fileURLWithPath: args[2]), model: URL(fileURLWithPath: args[3]), timeout: 1)
            var calls = 0; var passed = false
            try runner.prepare(output: URL(fileURLWithPath: args[5]), language: .dutch) { result in
                calls += 1
                if case .success(let text) = result { passed = text == "Complete synthetische opname." }
                check(!runner.isRunning, "no child or writer before callback")
            }
            try runner.submitRecording(audio: URL(fileURLWithPath: args[4]))
            if args[1] == "cancel" { runner.cancel() }
            pumpUntil { calls == 1 }
            check(passed == (args[1] == "long"), "matching final result")
            check(calls == 1, "one callback")
        } catch { fputs("FAILED: unexpected error \(error)\n", stderr); exit(1) }
    }
    static func policy() {
        check(TargetPolicy.acceptsKeyboard(role: "AXTextArea", subrole: "", enabled: true, editable: nil), "keyboard input without AX writable Value")
        check(TargetPolicy.acceptsKeyboard(role: "AXTextField", subrole: "AXSearchField", enabled: nil, editable: true), "ordinary search field")
        check(!TargetPolicy.acceptsKeyboard(role: "AXButton", subrole: "", enabled: true, editable: true), "unknown focus refused")
        check(!TargetPolicy.acceptsKeyboard(role: "AXTextField", subrole: "AXSecureTextField", enabled: true, editable: true), "secure field refused")
        check(!TargetPolicy.acceptsKeyboard(role: "AXTextArea", subrole: "", enabled: true, editable: false), "readonly refused")
        check(!TargetPolicy.acceptsKeyboard(role: "AXTextArea", subrole: "", enabled: false, editable: true), "disabled refused")
    }
    /// Sound that is more than a day old goes; what is newer, still waits or belongs to the texts stays (B45).
    static func delivery(_ root: URL) throws {
        let runtime = root.appendingPathComponent("runtime"), old = Date(timeIntervalSinceNow: -25 * 3600)
        func place(_ path: String, _ date: Date? = nil) throws {
            let file = runtime.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1, 2, 3]).write(to: file)
            guard let date = date else { return }
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
            guard file.deletingLastPathComponent().lastPathComponent.count > 15 else { return }   // a folder of one recording
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.deletingLastPathComponent().path)
        }
        let session = UUID().uuidString, fresh = UUID().uuidString, busy = UUID().uuidString
        let gone = [session + "/audio.wav", "telefoon/klaar/a.wav", "telefoon/klaar/a.txt", "telefoon/verwerken/b.txt",
                    "telefoon/ontvangst/aaaaaaaaaaaaaaaaaaaa/00000.pcm"]
        let oldButKept = ["dictaten.jsonl", "laatste-transcriptie.txt", "andere-map-met-lange-naam/x.wav", "telefoon/inbox/c.wav", "telefoon/verwerken/d.wav"]
        let new = [fresh + "/audio.wav", "telefoon/klaar/e.wav", "telefoon/ontvangst/bbbbbbbbbbbbbbbbbbbb/00000.pcm"]
        for path in gone + oldButKept { try place(path, old) }
        for path in new { try place(path) }
        try place(busy + "/audio.wav", old)
        try Data([4]).write(to: runtime.appendingPathComponent(busy + "/transcript.txt"))
        KeptAudio.removeOld(in: root)
        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: runtime.appendingPathComponent(path).path) }
        for path in gone { check(!exists(path), "removed after a day: " + path) }
        check(!exists(session), "folder of an old recording removed too")
        for path in oldButKept + new + [busy + "/audio.wav"] { check(exists(path), "kept: " + path) }
        KeptAudio.removeOld(in: root.appendingPathComponent("does not exist"))
    }
    static func retain(_ root: URL) throws {
        let retained = try SessionFiles(project: root)
        try Data([1,2,3]).write(to: retained.audio)
        retained.retainForRecovery()
        check(retained.clean() && FileManager.default.fileExists(atPath: retained.audio.path), "failed audio retained")
        let temporary = try SessionFiles(project: root)
        try Data([4,5,6]).write(to: temporary.audio)
        check(temporary.clean() && !FileManager.default.fileExists(atPath: temporary.directory.path), "temporary audio disposed")
    }
}
