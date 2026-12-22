// --- Module Summary ---
// What: Run local Whisper: transcribe while recording (StreamWorker), or one completed recording (whisper-cli).
// Connects to: Controller.swift, SessionFiles, StreamWorker.cpp, Checks.swift, PreloadChecks.swift and StreamChecks.swift.
// Phase: 17 — Whisper inside the app 2026-12-22 (phase 11 base 2026-12-22).
// Decisions: B02/B09/B11/B25/B29/B38; no network or transcript logs; bounded child and pipe lifetime.
import Foundation
import Darwin

final class WhisperRunner {
    static let standardModel = "ggml-large-v3.bin"
    /// The choice from the settings window; it applies from the next recording on.
    static var chosenModel = standardModel
    /// The usual folder of whisper.cpp, so that models which are already on the Mac are found.
    static let models = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/whisper.cpp/models")
    let binary: URL
    var model: URL { fixedModel ?? Self.models.appendingPathComponent(Self.chosenModel) }
    private let fixedModel: URL?
    let pauseModel: URL
    let worker: URL
    let timeout: TimeInterval
    var isRunning: Bool { process != nil }
    /// The file name of the model that the latest recording went through.
    private(set) var usedModel = ""
    private var process: Process?
    private var input: FileHandle?
    private var watchdog: DispatchWorkItem?
    private var finalize: (() -> Void)?
    private var cancelled = false
    private var timedOut = false
    private var submitted = false
    private var live = false
    private var inputFinished = true
    private var inputFailed = false
    private var exited = false

    init(binary: URL? = nil, model: URL? = nil, worker: URL? = nil, pauseModel: URL? = nil, timeout: TimeInterval = 180) {
        let contents = Bundle.main.bundleURL.appendingPathComponent("Contents")   // scripts/build.py puts them there
        self.binary = binary ?? contents.appendingPathComponent("MacOS/whisper-cli")
        fixedModel = model
        self.pauseModel = pauseModel ?? contents.appendingPathComponent("Resources/for-tests-silero-v6.2.0-ggml.bin")
        self.worker = worker ?? contents.appendingPathComponent("MacOS/StreamWorker")
        self.timeout = timeout
    }
    func validate() throws {
        guard FileManager.default.isExecutableFile(atPath: binary.path) else {
            throw DictationFailure(L("Whisper is missing from the app. Download Mompelaar again."))
        }
        guard FileManager.default.isReadableFile(atPath: model.path) else {
            throw DictationFailure(L("The Whisper model %@ is not on this Mac. Download a model under Settings → Model.", model.lastPathComponent))
        }
    }
    func prepare(output: URL, language: SpeechLanguage, completion: @escaping (Result<String, Error>) -> Void) throws {
        try start(binary, arguments: arguments(input: "-", output: output, language: language), pipe: try guardedPipe(),
                  output: output, completion: completion)
    }
    /// Transcribes the growing recording during speech; submitRecording then only waits for the last piece.
    func prepareLive(audio: URL, output: URL, language: SpeechLanguage,
                     completion: @escaping (Result<String, Error>) -> Void) throws {
        guard FileManager.default.isExecutableFile(atPath: worker.path),
              FileManager.default.isReadableFile(atPath: pauseModel.path) else {
            throw DictationFailure(L("Recognition during speech is not available."))
        }
        try start(worker, arguments: [model.path, pauseModel.path, language.code, audio.path, output.path],
                  pipe: try guardedPipe(), output: output, completion: completion)
        live = true
    }
    func run(audio: URL, output: URL, language: SpeechLanguage = .dutch, completion: @escaping (Result<String, Error>) -> Void) {
        do {
            try start(binary, arguments: arguments(input: audio.path, output: output, language: language), pipe: nil,
                      output: output, completion: completion)
        } catch { completion(.failure(error)) }
    }
    private func arguments(input: String, output: URL, language: SpeechLanguage) -> [String] {
        ["-m", model.path, "-l", language.code, "-mc", "0", "-f", input, "-otxt", "-of", output.path, "-nt", "-np"]
    }
    private func guardedPipe() throws -> Pipe {
        let pipe = Pipe()
        guard fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw DictationFailure(L("The audio connection to Whisper could not be secured."))
        }
        return pipe
    }
    private func start(_ executable: URL, arguments: [String], pipe: Pipe?, output: URL,
                       completion: @escaping (Result<String, Error>) -> Void) throws {
        try validate()
        guard process == nil else { throw DictationFailure(L("Whisper is still busy.")) }
        cancelled = false; timedOut = false; submitted = false; live = false
        inputFinished = true; inputFailed = false; exited = false
        usedModel = model.lastPathComponent
        let child = Process()
        child.executableURL = executable
        child.arguments = arguments
        if let pipe = pipe { child.standardInput = pipe } else { child.standardInput = FileHandle.nullDevice }
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        child.terminationHandler = { [weak self] child in
            DispatchQueue.main.async {
                guard let self = self, self.process === child else { return }
                self.exited = true
                self.finishIfReady(child, output: output, completion: completion)
            }
        }
        do { try child.run() } catch { throw DictationFailure(L("Whisper could not start.")) }
        // The parent must not retain a reader: child exit must unblock a pending writer.
        try? pipe?.fileHandleForReading.close()
        process = child
        input = pipe?.fileHandleForWriting
        finalize = { [weak self, weak child] in
            guard let self = self, let child = child else { return }
            self.finishIfReady(child, output: output, completion: completion)
        }
        if pipe == nil { setDeadline(child, seconds: timeout) }
    }
    func submit(audio: URL) throws {
        guard let child = process, child.isRunning, let writer = input, !submitted, !cancelled else {
            throw DictationFailure(L("Whisper is not ready for this recording. Activate again."))
        }
        let size = try audio.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= 4_000_000 else { throw DictationFailure(L("The recording is empty or too large.")) }
        try transfer(audio: audio, size: size, child: child, writer: writer, budget: timeout)
    }
    func submitRecording(audio: URL) throws {
        guard let child = process, child.isRunning, let writer = input, !submitted, !cancelled else {
            throw DictationFailure(L("Whisper is not ready for this recording."))
        }
        let size = try audio.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, UInt64(size) <= UInt64(UInt32.max) else {
            throw DictationFailure(L("The recording is empty or exceeds the WAV size limit. The recording is kept."))
        }
        let budget = timeout + Double(size) / 32000
        if live {   // the worker reads the file itself; closing its input means "the recording is complete"
            submitted = true
            setDeadline(child, seconds: budget)
            try writer.close()
        } else { try transfer(audio: audio, size: size, child: child, writer: writer, budget: budget) }
    }
    private func transfer(audio: URL, size: Int, child: Process, writer: FileHandle, budget: TimeInterval) throws {
        submitted = true; inputFinished = false
        setDeadline(child, seconds: budget)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let failed: Bool
            do {
                let reader = try FileHandle(forReadingFrom: audio)
                defer { try? reader.close() }
                var remaining = size
                while remaining > 0 {
                    let block = try reader.read(upToCount: min(65536, remaining)) ?? Data()
                    guard !block.isEmpty else { throw DictationFailure(L("The recording is incomplete.")) }
                    try writer.write(contentsOf: block)
                    remaining -= block.count
                }
                let after = try reader.seekToEnd()
                guard after == UInt64(size) else { throw DictationFailure(L("The recording changed while it was read.")) }
                try writer.close(); failed = false
            } catch { failed = true }
            DispatchQueue.main.async {
                guard let self = self, self.process === child else { return }
                self.inputFinished = true; self.inputFailed = failed
                if failed { self.stop(child) }
                self.finalize?()
            }
        }
    }
    private func setDeadline(_ child: Process, seconds: TimeInterval) {
        watchdog?.cancel()
        let deadline = DispatchWorkItem { [weak self, weak child] in
            guard let self = self, let child = child, self.process === child, child.isRunning else { return }
            self.timedOut = true
            self.stop(child)
        }
        watchdog = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: deadline)
    }
    private func finishIfReady(_ child: Process, output: URL, completion: (Result<String, Error>) -> Void) {
        guard process === child, exited, inputFinished else { return }
        watchdog?.cancel()
        watchdog = nil
        let outcome = result(child: child, output: output)
        try? input?.close()
        input = nil
        finalize = nil
        process = nil
        completion(outcome)
    }
    private func result(child: Process, output: URL) -> Result<String, Error> {
        if cancelled { return .failure(DictationFailure(L("Cancelled."))) }
        if timedOut { return .failure(DictationFailure(L("Whisper did not answer in time. The recording can be recovered."))) }
        if input != nil && !submitted {
            return .failure(DictationFailure(L("Whisper stopped before the recording was done. Activate again.")))
        }
        if inputFailed { return .failure(DictationFailure(L("The recording could not be passed to Whisper completely."))) }
        guard child.terminationStatus == 0 else {
            return .failure(DictationFailure(L("Whisper stopped with an error. The text was not inserted.")))
        }
        do {
            let url = output.appendingPathExtension("txt")
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= 1_024_000 else { throw DictationFailure(L("No usable transcript received.")) }
            let text = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw DictationFailure(L("No speech recognised. Try again.")) }
            return .success(text)
        } catch { return .failure(DictationFailure(L("Whisper did not produce a readable transcript."))) }
    }
    func cancel() {
        cancelled = true
        watchdog?.cancel()
        if let child = process { stop(child) }
    }
    private func stop(_ child: Process) {
        guard child.isRunning else { return }
        child.terminate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak child] in
            if let child = child, child.isRunning { kill(child.processIdentifier, SIGKILL) }
        }
    }
}
