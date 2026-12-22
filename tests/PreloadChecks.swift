// --- Module Summary ---
// What: Exercise preparation, single delivery, deadlines and cancellation through WhisperRunner.
// Connects to: WhisperRunner.swift, Domain.swift, SpeechLanguage.swift and test_preload.py.
// Phase: 3 — implementation 2026-11-10.
// Decisions: B11; assert lifecycle and byte delivery using only synthetic children.
import Foundation

func require(_ condition: Bool, _ name: String) {
    if !condition { fputs("FAILED: \(name)\n", stderr); exit(1) }
}
func pump(seconds: TimeInterval) {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
}
func waitFor(_ condition: () -> Bool, seconds: TimeInterval = 3) {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition() && Date() < deadline { pump(seconds: 0.01) }
    require(condition(), "bounded completion")
}
func rejects(_ body: () throws -> Void) {
    var rejected = false
    do { try body() } catch { rejected = true }
    require(rejected, "invalid operation rejected")
}
@main struct PreloadChecks {
    static func main() {
        let args = CommandLine.arguments
        let mode = args[1]
        let audio = URL(fileURLWithPath: args[4])
        let output = URL(fileURLWithPath: args[5])
        let timeout: TimeInterval = ["deadline", "timeout"].contains(mode) ? 0.2 : 2
        let runner = WhisperRunner(binary: URL(fileURLWithPath: args[2]), model: URL(fileURLWithPath: args[3]), timeout: timeout)
        var completed = 0
        var success = false
        do {
            try runner.prepare(output: output, language: SpeechLanguage(code: "en")!) { result in
                completed += 1
                if case .success(let text) = result { success = text == "synthetic result" }
                require(!runner.isRunning, "process released before callback")
            }
            waitFor { FileManager.default.fileExists(atPath: output.path + ".started") }
            if mode == "early-failure" {
                waitFor { completed > 0 }
            } else {
                require(runner.isRunning && completed == 0, "started before completed audio")
                require(!FileManager.default.fileExists(atPath: output.path + ".txt"), "no transcription before stop")
                rejects { try runner.prepare(output: output, language: .dutch) { _ in require(false, "duplicate callback") } }
                exercise(mode, runner: runner, audio: audio, output: output)
                waitFor { completed > 0 }
            }
            pump(seconds: 0.1)
            let expectedSuccess = ["normal", "early-submit", "deadline", "invalid"].contains(mode)
            require(completed == 1 && success == expectedSuccess, "exactly one matching result")
            rejects { try runner.submit(audio: audio) }
        } catch { fputs("FAILED: unexpected preparation error: \(error)\n", stderr); exit(1) }
    }
    static func exercise(_ mode: String, runner: WhisperRunner, audio: URL, output: URL) {
        if mode == "cancel" { runner.cancel(); return }
        if mode == "deadline" { pump(seconds: 0.35); require(runner.isRunning, "recording has its own deadline") }
        if mode == "invalid" {
            rejects { try runner.submit(audio: audio.appendingPathExtension("missing")) }
            let tooLarge = audio.appendingPathExtension("large")
            do { try Data(repeating: 0, count: 4_000_001).write(to: tooLarge) }
            catch { require(false, "synthetic fixture") }
            rejects { try runner.submit(audio: tooLarge) }
        }
        do { try runner.submit(audio: audio) } catch { require(false, "audio submitted") }
        rejects { try runner.submit(audio: audio) }
        if mode == "cancel-writer" { pump(seconds: 0.05); runner.cancel() }
    }
}
