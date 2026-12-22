// --- Module Summary ---
// What: Drive ModelDownload against a local test server and report the final state.
// Connects to: ModelDownload.swift and tests/test_download.py.
// Phase: 14 — implementation 2026-12-22.
// Decisions: B30; a few invented bytes instead of a real model, no internet.
import Foundation

@main enum DownloadChecks {
    static func main() throws {
        let args = CommandLine.arguments   // server, folder, sha256, bytes
        let download = ModelDownload(source: URL(string: args[1])!, folder: URL(fileURLWithPath: args[2]))
        let model = WhisperModel(file: "ggml-test.bin", bytes: Int(args[4])!)
        var installed: String?
        download.onInstalled = { installed = $0 }
        download.start(ModelOffer(model: model, sha256: args[3], summary: ""))
        if args.count > 5 { download.cancel() }
        let deadline = Date().addingTimeInterval(8)
        while download.isBusy, Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
        if case .failed = download.state { print("failed") } else { print(installed ?? "idle") }
    }
}
