// --- Module Summary ---
// What: Recognise one recording during speech, and fall back to one pass over the complete recording when that fails.
// Connects to: Controller.swift, PhoneRecognition.swift, WhisperRunner.swift and tests/StreamChecks.swift.
// Use: start at recording start, finish after Stop; completion follows once, after every child process has ended.
// Phase: 11 — implementation 2026-12-22.
// Decisions: B25; the recording on disk is always complete, so a failed live attempt never costs text.
import Foundation

final class Recognition {
    private let runner: WhisperRunner
    private var audio = URL(fileURLWithPath: "/")
    private var output = URL(fileURLWithPath: "/")
    private var language = SpeechLanguage.automatic
    private var completion: ((Result<String, Error>) -> Void)?
    private var finishing = false
    private var cancelled = false
    /// True while (or after) the text came from recognition during speech.
    private(set) var live = false
    var isRunning: Bool { runner.isRunning }
    var usedModel: String { runner.usedModel }

    init(runner: WhisperRunner = WhisperRunner()) { self.runner = runner }
    func validate() throws { try runner.validate() }
    func start(audio: URL, output: URL, language: SpeechLanguage,
               completion: @escaping (Result<String, Error>) -> Void) throws {
        self.audio = audio; self.output = output; self.language = language; self.completion = completion
        finishing = false; cancelled = false; live = true
        do { try runner.prepareLive(audio: audio, output: output, language: language) { [weak self] in self?.ended($0) } }
        catch { try prepareComplete() }
    }
    /// Pass the complete recording when it is stored elsewhere than the growing one.
    func finish(audio complete: URL? = nil) throws {
        finishing = true
        audio = complete ?? audio
        if !runner.isRunning { try prepareComplete() }
        try runner.submitRecording(audio: audio)
    }
    func cancel() { cancelled = true; runner.cancel() }
    private func prepareComplete() throws {
        live = false
        try runner.prepare(output: output, language: language) { [weak self] in self?.ended($0) }
    }
    private func ended(_ result: Result<String, Error>) {
        if case .failure = result, !cancelled {
            if !finishing { return }   // the microphone is still recording; finish() handles the complete file
            if live, (try? prepareComplete()) != nil {
                do { try runner.submitRecording(audio: audio); return } catch { runner.cancel(); return }
            }
        }
        let callback = completion
        completion = nil
        callback?(result)
    }
}
