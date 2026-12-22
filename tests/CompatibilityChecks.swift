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
    static func delivery(_ root: URL) throws {
        let files = try SessionFiles(project: root)
        try Data([7,8,9]).write(to: files.audio)
        let recovery = RecoveryFiles()
        recovery.hold(files)
        check(FileManager.default.fileExists(atPath: files.audio.path), "audio available until delivery")
        check(recovery.delivered() && !FileManager.default.fileExists(atPath: files.directory.path), "confirmed delivery disposes temporary audio")
        let uncertain = try SessionFiles(project: root)
        try Data([1,2,3]).write(to: uncertain.audio)
        try "Complete synthetische tekst.".write(to: uncertain.output.appendingPathExtension("txt"), atomically: true, encoding: .utf8)
        recovery.hold(uncertain); recovery.keep(); recovery.cancel()
        check(FileManager.default.fileExists(atPath: uncertain.audio.path), "uncertain write retains audio")
        check(FileManager.default.fileExists(atPath: uncertain.output.appendingPathExtension("txt").path), "uncertain write retains complete transcript")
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
