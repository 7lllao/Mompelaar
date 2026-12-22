// --- Module Summary ---
// What: Recognise a phone recording while it is still coming in, or completely when that was not possible.
// Connects to: PhoneDictation.swift (polls follow, hands over arrived recordings), PhoneInbox.swift and Recognition.swift.
// Phase: 12 — implementation 2026-12-22.
// Decisions: B26; one early attempt per recording, dropped after 120 s without audio or when cancelled on the phone;
//            the completed WAV always decides, so a dropped attempt costs time but never text.
import Foundation

final class PhoneRecognition {
    private final class Job {
        let id: String
        let output: URL
        let language: SpeechLanguage
        let recognition: Recognition
        var completion: ((Result<String, Error>) -> Void)?
        init(id: String, output: URL, language: SpeechLanguage, recognition: Recognition) {
            self.id = id; self.output = output; self.language = language; self.recognition = recognition
        }
    }
    private static let patience: TimeInterval = 120
    private let inbox: PhoneInbox
    private let makeRunner: () -> WhisperRunner
    private var early: (incoming: PhoneIncoming, job: Job)?
    private var current: Job?
    private var attempted: Set<String> = []
    /// Whether the last recording was recognised from its first seconds on.
    private(set) var startedEarly = false
    private(set) var usedModel: String?

    init(inbox: PhoneInbox, makeRunner: @escaping () -> WhisperRunner = { WhisperRunner() }) {
        self.inbox = inbox; self.makeRunner = makeRunner
    }
    /// Called at every poll: starts on a recording that is coming in and drops one that will not be finished.
    func follow(language: SpeechLanguage) {
        if let (incoming, _) = early {
            let abandoned = inbox.silence(of: incoming).map { $0 > Self.patience } ?? !inbox.hasArrived(incoming.id)
            if abandoned { dropEarly() }
        }
        guard early == nil, let incoming = inbox.incoming(), attempted.insert(incoming.id).inserted else { return }
        do {
            let output = try inbox.earlyOutput(for: incoming)
            early = (incoming, try start(id: incoming.id, audio: incoming.audio, output: output, language: language))
        } catch { NSLog("Meeluisteren met de telefoon lukt niet; de opname wordt na ontvangst herkend.") }
    }
    /// Reports exactly once, unless shutdown comes first; the text is then also stored next to the recording.
    func recognise(_ recording: PhoneRecording, language: SpeechLanguage,
                   completion: @escaping (Result<String, Error>) -> Void) {
        do {
            let begun = takeEarly(for: recording, language: language)
            startedEarly = begun != nil
            let job = try begun ?? start(id: recording.id, audio: recording.audio, output: recording.outputBase, language: language)
            current = job
            usedModel = job.recognition.usedModel
            job.completion = { [weak self] result in
                self?.current = nil
                if case .success = result { PhoneRecognition.store(job.output, for: recording) }
                completion(result)
            }
            try job.recognition.finish(audio: recording.audio)
        } catch {
            current?.completion = nil
            current?.recognition.cancel(); current = nil
            completion(.failure(error))
        }
    }
    func shutdown() {
        dropEarly()
        current?.completion = nil
        current?.recognition.cancel()
    }
    private func takeEarly(for recording: PhoneRecording, language: SpeechLanguage) -> Job? {
        guard let (incoming, job) = early, incoming.id == recording.id else { return nil }
        guard job.language == language, job.recognition.isRunning else { dropEarly(); return nil }
        early = nil
        return job
    }
    private func dropEarly() {
        early?.job.recognition.cancel()
        early = nil
    }
    private func start(id: String, audio: URL, output: URL, language: SpeechLanguage) throws -> Job {
        let job = Job(id: id, output: output, language: language, recognition: Recognition(runner: makeRunner()))
        try job.recognition.start(audio: audio, output: output, language: language) { [weak job] in job?.completion?($0) }
        return job
    }
    private static func store(_ output: URL, for recording: PhoneRecording) {
        guard output != recording.outputBase else { return }
        do { try FileManager.default.moveItem(at: output.appendingPathExtension("txt"), to: recording.text) }
        catch { NSLog("De telefoontekst kon niet naast de opname worden bewaard.") }
    }
}
