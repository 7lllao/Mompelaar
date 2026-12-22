// --- Module Summary ---
// What: Keep the most recent transcript privately on disk so it can always be copied from the panel.
// Connects to: Controller.swift and PanelContent.swift (copy button); tests/DeliveryChecks.swift.
// Phase: 9 — implementation 2026-12-07.
// Decisions: B21; one file, owner-only, pasteboard only on an explicit click, never logged.
import AppKit

final class LatestTranscript {
    private let file: URL
    private(set) var text: String?

    init(project root: URL? = nil) {
        let project = root ?? AppFolder.root
        file = project.appendingPathComponent("runtime/laatste-transcriptie.txt")
        let stored = try? String(contentsOf: file, encoding: .utf8)
        text = stored?.isEmpty == false ? stored : nil
    }
    /// Memory is updated even when the disk write fails, so the copy button still works this session.
    @discardableResult
    func save(_ transcript: String) -> Bool {
        let clean = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        text = clean
        do {
            let folder = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try Data(clean.utf8).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return true
        } catch {
            NSLog("Laatste transcriptie kon niet op schijf worden bewaard; alleen in geheugen.")
            return false
        }
    }
    func copyToPasteboard() -> Bool {
        guard let text = text else { return false }
        let board = NSPasteboard.general
        board.clearContents()
        return board.setString(text, forType: .string)
    }
}
