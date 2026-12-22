// --- Module Summary ---
// What: Poll a synthetic phone inbox like PhoneDictation does and print each recognised text.
// Connects to: PhoneRecognition.swift, PhoneInbox.swift, Recognition.swift and test_phone_live.py.
// Use: phone-live <project folder> <folder with worker, cli and model> <number of recordings>; prints "early|text".
// Phase: 12 — implementation 2026-12-22.
// Decisions: B26; stub model and synthetic tones only.
import Foundation

@main struct PhoneLiveChecks {
    static func main() {
        let args = CommandLine.arguments
        let tools = URL(fileURLWithPath: args[2]), wanted = Int(args[3]) ?? 1
        let file = { (name: String) in tools.appendingPathComponent(name) }
        let inbox = PhoneInbox(project: URL(fileURLWithPath: args[1]))
        let recognition = PhoneRecognition(inbox: inbox) {
            WhisperRunner(binary: file("cli"), model: file("model"), worker: file("worker"), pauseModel: file("model"), timeout: 5)
        }
        var results = 0, working = false
        let deadline = Date().addingTimeInterval(20)
        while results < wanted, Date() < deadline {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
            recognition.follow(language: .dutch)
            guard !working, let recording = try? inbox.next(excluding: []) else { continue }
            working = true
            recognition.recognise(recording, language: .dutch) { result in
                let text = (try? result.get()) ?? "mislukt"
                print((recognition.startedEarly ? "vroeg" : "achteraf") + "|" + text)
                fflush(stdout)
                if recording.storedText != text { print("tekst niet bewaard") }
                try? inbox.finish(recording)
                results += 1; working = false
            }
        }
        recognition.shutdown()
        exit(results == wanted ? 0 : 1)
    }
}
