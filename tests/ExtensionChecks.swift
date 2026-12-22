// --- Module Summary ---
// What: Verify field eligibility, meter lifetime, language persistence and explicit CLI language.
// Connects to: TargetPolicy.swift, LevelHistory.swift, SpeechLanguage.swift and WhisperRunner.swift.
// Phase: 2 — implementation 2026-11-10.
// Decisions: B07–B09; synthetic input only, no real accessibility or microphone access.
import Foundation

func check(_ condition: Bool, _ label: String) {
    if !condition { fputs("FAILED: \(label)\n", stderr); exit(1) }
}
@main struct ExtensionChecks {
    static func main() {
        let arguments = CommandLine.arguments
        switch arguments[1] {
        case "policy": policy()
        case "meter": meter()
        case "language": language(root: URL(fileURLWithPath: arguments[2]))
        case "runner": runner(arguments)
        default: exit(2)
        }
    }
    static func policy() {
        for role in ["AXTextField", "AXTextArea", "AXComboBox"] {
            check(TargetPolicy.accepts(role: role, subrole: "", writable: true), "ordinary editable role")
        }
        check(!TargetPolicy.accepts(role: "AXTextField", subrole: "AXSecureTextField", writable: true), "password")
        check(!TargetPolicy.accepts(role: "AXTextArea", subrole: "", writable: false), "readonly")
        check(!TargetPolicy.accepts(role: "AXTextField", subrole: "", writable: true, enabled: false), "disabled")
        check(!TargetPolicy.accepts(role: "AXButton", subrole: "", writable: true), "nonfield")
        check(TargetPolicy.allowsApplication(pid: 42, ownPID: 1, bundleID: "com.apple.TextEdit", ownBundleID: "helper"), "other app")
        check(!TargetPolicy.allowsApplication(pid: 1, ownPID: 1, bundleID: "other", ownBundleID: "helper"), "own pid")
        check(!TargetPolicy.allowsApplication(pid: 42, ownPID: 1, bundleID: "helper", ownBundleID: "helper"), "own bundle")
        print("policy passed")
    }
    static func meter() {
        var history = LevelHistory()
        history.push(0.9)
        history.push(0.5)
        check(history.levels.contains { $0 > 0 }, "measured levels")
        history.reset()
        check(history.levels.count == 24 && history.levels.allSatisfy { $0 == 0 }, "fresh session")
        history.push(0.2)
        check(history.levels.dropLast().allSatisfy { $0 == 0 } && history.levels.last == 0.2, "no previous session")
        history.push(.nan)
        check(history.levels.last == 0, "invalid meter value")
        print("meter reset passed")
    }
    static func language(root: URL) {
        do {
            check(SpeechLanguage.choices.count == 101, "all installed language codes plus auto")
            check(SpeechLanguage(code: "en") != nil && SpeechLanguage(code: "nl") != nil, "fixed choices")
            check(SpeechLanguage(code: "--translate") == nil, "untrusted choice")
            let settings = PreferenceStore(url: root.appendingPathComponent("settings.json"))
            check(settings.language == .automatic, "default detection")
            try settings.change { $0.speech = SpeechLanguage.dutch.code }
            check(PreferenceStore(url: settings.url).language == .dutch, "language roundtrip")
            try Data("{\"taal\":\"invalid\"}".utf8).write(to: settings.url)
            check(PreferenceStore(url: settings.url).failure != nil, "corrupt setting is not a silent default")
            print("language settings passed")
        } catch { fputs("FAILED: language settings\n", stderr); exit(1) }
    }
    static func runner(_ args: [String]) {
        guard let language = SpeechLanguage(code: args[2]) else { exit(2) }
        let runner = WhisperRunner(binary: URL(fileURLWithPath: args[3]), model: URL(fileURLWithPath: args[4]), timeout: 3)
        var done = false
        var succeeded = false
        runner.run(audio: URL(fileURLWithPath: args[5]), output: URL(fileURLWithPath: args[6]), language: language) { result in
            if case .success(let text) = result { succeeded = text == "synthetic result" }
            done = true
        }
        let deadline = Date().addingTimeInterval(6)
        while !done && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        check(done && succeeded, "explicit CLI language")
        print("language runner passed")
    }
}
