// --- Module Summary ---
// What: Exercise caret safety and Whisper process failures with synthetic data.
// Connects to: Domain.swift and WhisperRunner.swift; test_app.py and reference.py.
// Phase: 1 — implementation 2026-11-10.
// Decisions: B03, no real microphone or user text.
import Foundation

func require(_ condition: Bool, _ name: String) {
    if !condition { fputs("FAILED: \(name)\n", stderr); exit(1) }
}
func rejected(_ body: () throws -> Void) -> Bool {
    do { try body(); return false } catch { return true }
}
@main struct Checks {
    static func main() {
        if CommandLine.arguments.dropFirst().first == "--typing" {
            do {
                require(try TypingText.normalized("een\n\tzin") == "een zin", "no enter or tab")
                require(rejected { _ = try TypingText.normalized("a\u{001B}b") }, "control character")
                let text = "een 🐈 café met een langere zin"
                let parts = try TypingText.parts(text)
                require(TypingText.spaced("Een zin.") == "Een zin. " && TypingText.spaced("Zin. ") == "Zin. ", "one closing space")
                require(try TypingText.parts(TypingText.spaced("Een zin.")).joined() == "Een zin. ", "closing space is typed")
                require(parts.joined() == text && parts.allSatisfy { $0.utf16.count <= 16 }, "unicode chunks")
                let before = TextSnapshot(text: "", caret: NSRange(location: 0, length: 0))
                let after = TextSnapshot(text: "🐈", caret: NSRange(location: 2, length: 0))
                require(TypingText.acknowledges(before: before, after: after, part: "🐈"), "unicode acknowledgement")
                require(!TypingText.acknowledges(before: before, after: before, part: "a"), "missing input")
                let wrong = TextSnapshot(text: "b", caret: NSRange(location: 1, length: 0))
                require(!TypingText.acknowledges(before: before, after: wrong, part: "a"), "wrong input")
                let hint = TextSnapshot(text: "Voorbeeldtekst", caret: NSRange(location: 5, length: 0))
                let first = TextSnapshot(text: "Eerste portie", caret: NSRange(location: 13, length: 0))
                require(TypingText.acknowledges(before: hint, after: first, part: "Eerste portie", placeholder: hint.text), "placeholder transition")
                require(!TypingText.acknowledges(before: hint, after: first, part: "Eerste portie", placeholder: "Andere hint"), "unrelated label")
                let altered = TextSnapshot(text: "Andere portie", caret: first.caret)
                require(!TypingText.acknowledges(before: hint, after: altered, part: "Eerste portie", placeholder: hint.text), "wrong placeholder transition")
                let legacy = TextSnapshot(text: "Voorbeeldtekst!", caret: NSRange(location: 15, length: 0))
                let labelText = TextSnapshot(text: hint.text, caret: NSRange(location: 14, length: 0))
                require(TypingText.acknowledges(before: labelText, after: legacy, part: "!", placeholder: hint.text), "literal label text retained")
                print("typing: 10 checks passed")
                return
            } catch { fputs("FAILED: typing contract\n", stderr); exit(1) }
        }
        if CommandLine.arguments.dropFirst().first == "--levels" {
            require(AudioLevel.normalized(decibels: -160) == 0, "silence")
            require(AudioLevel.normalized(decibels: -30) > 0.5, "speech")
            require(AudioLevel.normalized(decibels: 1) == 1, "clipping bound")
            require(AudioLevel.normalized(decibels: .nan) == 0, "invalid level")
            print("meter: 4 checks passed")
            return
        }
        if CommandLine.arguments.count > 1 { processCheck(); return }
        let a = TextSnapshot(text: "Een 🐈 slaapt.", caret: NSRange(location: 7, length: 0))
        do {
            let plan = try InsertionPlan.make(saved: a, current: a, transcript: "  rustig  ")
            require(plan.expected == "Een 🐈 rustig slaapt.", "UTF16 caret and spacing")
            let changed = TextSnapshot(text: a.text + "!", caret: a.caret)
            require(rejected { _ = try InsertionPlan.make(saved: a, current: changed, transcript: "x") }, "changed text")
            let moved = TextSnapshot(text: a.text, caret: NSRange(location: 0, length: 0))
            require(rejected { _ = try InsertionPlan.make(saved: a, current: moved, transcript: "x") }, "changed caret")
            let selected = TextSnapshot(text: "abc", caret: NSRange(location: 0, length: 2))
            require(rejected { _ = try InsertionPlan.make(saved: selected, current: selected, transcript: "x") }, "selection protection")
            let split = TextSnapshot(text: "🐈", caret: NSRange(location: 1, length: 0))
            require(rejected { _ = try InsertionPlan.make(saved: split, current: split, transcript: "x") }, "surrogate boundary")
            require(rejected { _ = try InsertionPlan.make(saved: a, current: a, transcript: " \n ") }, "empty transcript")
            let end = TextSnapshot(text: "Hoi", caret: NSRange(location: 3, length: 0))
            let punctuation = try InsertionPlan.make(saved: end, current: end, transcript: ".")
            require(punctuation.expected == "Hoi.", "punctuation spacing")
            print("domain: 7 safety checks passed")
        } catch { fputs("FAILED: domain validation\n", stderr); exit(1) }
    }
    static func processCheck() {
        let args = CommandLine.arguments
        let runner = WhisperRunner(binary: URL(fileURLWithPath: args[2]),
                                   model: URL(fileURLWithPath: args[3]), timeout: args[1] == "timeout" ? 0.2 : 2)
        var done = false
        var passed = false
        runner.run(audio: URL(fileURLWithPath: args[4]), output: URL(fileURLWithPath: args[5])) { result in
            switch result {
            case .success(let text): passed = args[1] == "success" && text == "Een synthetische test."
            case .failure(let error):
                fputs("Process result: \(error.localizedDescription)\n", stderr)
                passed = args[1] != "success"
            }
            done = true
        }
        if args[1] == "cancel" { runner.cancel() }
        let deadline = Date().addingTimeInterval(6)
        while !done && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        require(done && passed, "process \(args[1])")
        print("process: \(args[1]) passed")
    }
}
