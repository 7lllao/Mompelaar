// --- Module Summary ---
// What: Add someone's own Whisper model: look at its first bytes, copy it, let Whisper try it once, and only then use it.
// Connects to: WhisperModels.swift (folder and header), SettingsModel.swift, SettingsTabs.swift and tests/test_addition.py.
// Phase: 16 — implementation 2026-12-22.
// Decisions: B34; the chosen file stays where it is, an existing model is never replaced, and nothing is downloaded.
import AppKit
import UniformTypeIdentifiers

final class ModelAddition: ObservableObject {
    enum State: Equatable { case idle, busy, failed(String) }
    @Published private(set) var state = State.idle
    var onInstalled: ((String) -> Void)?
    private let folder: URL
    private let whisper: URL

    init(folder: URL = WhisperModel.folder, whisper: URL = WhisperRunner().binary) { self.folder = folder; self.whisper = whisper }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "bin") ?? .data]
        panel.prompt = L("Add model")
        panel.message = L("Choose a Whisper model in the ggml format. The file name ends in .bin.")
        if panel.runModal() == .OK, let file = panel.url { add(file) }
    }
    func add(_ file: URL) {
        guard state != .busy else { return }
        guard WhisperHeader(of: file) != nil else {
            state = .failed(L("This file is not a Whisper model in the ggml format.")); return
        }
        state = .busy
        DispatchQueue.global(qos: .userInitiated).async { [folder, whisper] in
            let result = Result { try Self.install(file, in: folder, whisper: whisper) }
            DispatchQueue.main.async { [weak self] in
                switch result {
                case .success(let name): self?.state = .idle; self?.onInstalled?(name)
                case .failure(let error): self?.state = .failed(error.localizedDescription)
                }
            }
        }
    }
    private static func install(_ file: URL, in folder: URL, whisper: URL) throws -> String {
        let inFolder = file.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL
        if inFolder, WhisperModel.isSafe(file.lastPathComponent) {
            try attempt(file, whisper: whisper)
            return file.lastPathComponent
        }
        let aside = folder.appendingPathComponent(".\(UUID().uuidString).toevoegen")   // a name that Whisper never uses
        defer { try? FileManager.default.removeItem(at: aside) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: file, to: aside)   // takes no extra room when both are on the same disk
        } catch { throw DictationFailure(L("The model could not be copied. Check the free space on this Mac.")) }
        try attempt(aside, whisper: whisper)
        let name = freeName(for: file.lastPathComponent, in: folder)
        do { try FileManager.default.moveItem(at: aside, to: folder.appendingPathComponent(name)) }
        catch { throw DictationFailure(L("The model could not be stored.")) }
        return name
    }
    /// The list and the settings only accept ggml-<name>.bin; a second model with the same name gets a number.
    static func freeName(for file: String, in folder: URL) -> String {
        var name = file.lowercased().hasSuffix(".bin") ? String(file.dropLast(4)) : file
        if name.lowercased().hasPrefix("ggml-") { name = String(name.dropFirst(5)) }
        name = name.replacingOccurrences(of: "[^A-Za-z0-9._-]+", with: "-", options: .regularExpression)
        if name.trimmingCharacters(in: CharacterSet(charactersIn: ".-_")).isEmpty { name = "model" }
        let taken = { (name: String) in FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) }
        guard taken("ggml-\(name).bin") else { return "ggml-\(name).bin" }
        var number = 2
        while taken("ggml-\(name)-\(number).bin") { number += 1 }
        return "ggml-\(name)-\(number).bin"
    }
    /// One second of silence; only the exit code counts. A damaged or incomplete model does not get past this.
    private static func attempt(_ model: URL, whisper: URL, timeout: TimeInterval = 120) throws {
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("stilte-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: audio) }
        try silence(seconds: 1).write(to: audio)
        let child = Process(), ended = DispatchSemaphore(value: 0)
        child.executableURL = whisper
        child.arguments = ["-m", model.path, "-f", audio.path, "-l", "en", "-nt", "-np"]
        child.standardOutput = FileHandle.nullDevice; child.standardError = FileHandle.nullDevice
        child.terminationHandler = { _ in ended.signal() }
        do { try child.run() } catch { throw DictationFailure(L("Whisper could not be started to try this model.")) }
        if ended.wait(timeout: .now() + timeout) == .timedOut { kill(child.processIdentifier, SIGKILL); ended.wait() }
        guard child.terminationReason == .exit, child.terminationStatus == 0 else {
            throw DictationFailure(L("Whisper cannot use this model. The file may be damaged or incomplete."))
        }
    }
    private static func silence(seconds: Int) -> Data {
        let bytes = seconds * 32_000
        var wav = Data("RIFF".utf8)
        let number = { (value: Int, size: Int) in wav.append(contentsOf: (0..<size).map { UInt8(value >> ($0 * 8) & 0xff) }) }
        number(36 + bytes, 4); wav.append(Data("WAVEfmt ".utf8))
        for (value, size) in [(16, 4), (1, 2), (1, 2), (16_000, 4), (32_000, 4), (2, 2), (16, 2)] { number(value, size) }
        wav.append(Data("data".utf8)); number(bytes, 4)
        return wav + Data(count: bytes)
    }
}
