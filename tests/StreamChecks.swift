// --- Module Summary ---
// What: Exercise recognition during speech and every fallback to the complete recording.
// Connects to: Recognition.swift, WhisperRunner.swift, Domain.swift, SpeechLanguage.swift and test_stream.py.
// Phase: 11 — implementation 2026-12-22.
// Decisions: B25; synthetic child processes only, no model or microphone.
import Foundation

func require(_ condition: Bool, _ name: String) {
    if !condition { fputs("FAILED: \(name)\n", stderr); exit(1) }
}
func pump(_ seconds: TimeInterval, until condition: () -> Bool = { false }) {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition() && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
}
@main struct StreamChecks {
    static func main() {
        let args = CommandLine.arguments
        let mode = args[1], folder = URL(fileURLWithPath: args[2])
        let file = { (name: String) in folder.appendingPathComponent(name) }
        let recognition = Recognition(runner: WhisperRunner(binary: file("cli"), model: file("model"), worker: file("worker"),
                                                            pauseModel: file("model"), timeout: 3))
        var results: [Result<String, Error>] = []
        do {
            try recognition.start(audio: file("audio.wav"), output: file("transcript"), language: .dutch) { result in
                require(!recognition.isRunning, "child ended before the result")
                results.append(result)
            }
            pump(0.4)
            require(results.isEmpty, "nothing is reported while the microphone records")
            if mode == "cancel" { recognition.cancel() } else { try recognition.finish() }
        } catch { require(false, "unexpected error \(error)") }
        pump(4) { !results.isEmpty }
        pump(0.1)
        require(results.count == 1, "exactly one result")
        let text = try? results[0].get()
        switch mode {
        case "live": require(text == "tijdens spreken" && recognition.live, "live text used")
        case "cancel": require(text == nil, "cancel gives no text")
        default: require(text == "volledige opname" && !recognition.live, "complete recording used after \(mode)")
        }
    }
}
