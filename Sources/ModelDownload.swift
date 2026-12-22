// --- Module Summary ---
// What: Download one official Whisper model after a click, and accept it only when its checksum is right.
// Connects to: WhisperModels.swift (folder), SettingsModel.swift, ModelList.swift and tests/test_download.py.
// Phase: 14 — implementation 2026-12-22.
// Decisions: B30; a fixed list and a fixed address, no scripts. The checksums were read from Hugging Face on 2026-12-22,
//            and the one of large-v3 was compared with a file from an earlier download.
import CryptoKit
import Foundation

struct ModelOffer: Equatable, Identifiable {
    static let source = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/")!
    let model: WhisperModel
    let sha256: String
    let summary: String   // English key for L()
    var id: String { model.file }
    static let all = [
        ModelOffer(model: WhisperModel(file: "ggml-large-v3.bin", bytes: 3_095_033_483),
                   sha256: "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2", summary: "Most accurate. This app was made with it."),
        ModelOffer(model: WhisperModel(file: "ggml-large-v3-turbo.bin", bytes: 1_624_555_275),
                   sha256: "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69", summary: "Faster, slightly less accurate."),
        ModelOffer(model: WhisperModel(file: "ggml-large-v3-turbo-q5_0.bin", bytes: 574_041_195),
                   sha256: "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2", summary: "Compressed, for a Mac with little memory."),
        ModelOffer(model: WhisperModel(file: "ggml-small.bin", bytes: 487_601_967),
                   sha256: "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b", summary: "Smallest. Makes clearly more mistakes.")]
}
final class ModelDownload: NSObject, ObservableObject, URLSessionDownloadDelegate {
    enum State: Equatable { case idle, loading(Double), checking, failed(String) }
    @Published private(set) var state = State.idle
    @Published private(set) var offer: ModelOffer?
    var onInstalled: ((String) -> Void)?
    var isBusy: Bool { task != nil || state == .checking }
    private let source: URL
    private let folder: URL
    private var task: URLSessionDownloadTask?
    private lazy var session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: .main)

    init(source: URL = ModelOffer.source, folder: URL = WhisperModel.folder) {
        self.source = source; self.folder = folder
    }
    func start(_ offer: ModelOffer) {
        guard !isBusy else { return }
        self.offer = offer
        let free = (try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? .max
        guard free > Int64(offer.model.bytes) + 1_000_000_000 else {
            state = .failed(L("There is not enough free space on this Mac.")); return
        }
        state = .loading(0)
        task = session.downloadTask(with: source.appendingPathComponent(offer.model.file))
        task?.resume()
    }
    func cancel() { task?.cancel(); task = nil; state = .idle }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytes: Int64,
                    totalBytesWritten written: Int64, totalBytesExpectedToWrite expected: Int64) {
        guard downloadTask === task, let offer = offer else { return }
        state = .loading(min(1, Double(written) / Double(offer.model.bytes)))
    }
    /// The temporary file disappears when this returns, so it is first put aside under a name that Whisper never uses.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard downloadTask === task, let offer = offer else { return }
        task = nil
        guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { fail(); return }
        let aside = folder.appendingPathComponent("." + offer.model.file + ".download")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: aside)   // left by a download that was interrupted
            try FileManager.default.moveItem(at: location, to: aside)
        } catch { fail(); return }
        state = .checking
        DispatchQueue.global(qos: .userInitiated).async { [folder] in
            let right = (try? Self.checksum(of: aside)) == offer.sha256
            // moveItem refuses to replace a model that is already there.
            let installed = right && (try? FileManager.default.moveItem(at: aside, to: folder.appendingPathComponent(offer.model.file))) != nil
            if !installed { try? FileManager.default.removeItem(at: aside) }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if installed { self.state = .idle; self.offer = nil; self.onInstalled?(offer.model.file) }
                else { self.state = .failed(right ? L("The model could not be stored.") : L("The downloaded file is not the official model, so it was removed.")) }
            }
        }
    }
    func urlSession(_ session: URLSession, task finished: URLSessionTask, didCompleteWithError error: Error?) {
        guard error != nil, finished === task else { return }
        task = nil
        fail()
    }
    private func fail() { state = .failed(L("The download failed. Check your internet connection and try again.")) }
    static func checksum(of file: URL) throws -> String {
        let reader = try FileHandle(forReadingFrom: file)
        defer { try? reader.close() }
        var hash = SHA256()
        while let block = try reader.read(upToCount: 4_194_304), !block.isEmpty { hash.update(data: block) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
