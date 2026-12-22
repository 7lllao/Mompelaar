// --- Module Summary ---
// What: Drive ModelAddition with an invented model and Whisper, and report the outcome.
// Connects to: ModelAddition.swift, WhisperModels.swift and tests/test_addition.py.
// Phase: 16 — implementation 2026-12-22.
// Decisions: B34; folder and Whisper are given by the test, never the real ones.
import Foundation

@main enum AdditionChecks {
    static func main() {
        let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }   // file, folder, whisper
        let addition = ModelAddition(folder: args[1], whisper: args[2])
        var installed: String?
        addition.onInstalled = { installed = $0 }
        addition.add(args[0])
        let deadline = Date().addingTimeInterval(100)
        while addition.state == .busy, Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        if case .failed(let message) = addition.state { print("failed: " + message) } else { print(installed ?? "nothing") }
        for model in WhisperModel.installed(in: args[1]) { print("\(model.file) \(model.onlyEnglish)") }
    }
}
