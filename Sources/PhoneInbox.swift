// --- Module Summary ---
// What: File queue for phone recordings: see one coming in, take the oldest WAV from runtime/telefoon/inbox, keep it in
//       verwerken/ until it is recognised, and move what failed or was not read to klaar/.
// Connects to: scripts/telefoon_ontvanger.py (writes ontvangst/ and inbox/), PhoneDictation.swift, PhoneRecognition.swift
//              and tests/PhoneChecks.swift.
// Phase: 12 — recordings that are coming in 2026-12-22 (phase 10 base 2026-12-16).
// Decisions: B23/B26/B45; the sound goes once the text is safe, klaar/ is emptied after a day (KeptAudio.swift); file names start with the arrival time, so name order is age order.
import Foundation

/// A recording that the phone is still sending; the receiver lets `audio` grow and removes it when complete or cancelled.
struct PhoneIncoming: Equatable {
    let id: String
    let audio: URL
}
struct PhoneRecording: Equatable {
    let audio: URL
    /// The part of 20261216-143205-<id>.wav that the phone chose.
    var id: String { audio.deletingPathExtension().lastPathComponent.components(separatedBy: "-").last ?? "" }
    var text: URL { audio.deletingPathExtension().appendingPathExtension("txt") }
    var outputBase: URL { audio.deletingPathExtension() }
    /// Seconds of 16 kHz mono 16-bit audio after the 44-byte WAV header.
    var seconds: Double {
        let size = (try? audio.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 44
        return Double(max(0, size - 44)) / 32000
    }
    /// "14:32" from a name such as 20261216-143205-<id>.wav; nil when the name has another form.
    var arrival: String? {
        let name = audio.lastPathComponent
        guard name.count > 15, name[name.index(name.startIndex, offsetBy: 8)] == "-" else { return nil }
        let clock = name.dropFirst(9).prefix(4)
        guard clock.allSatisfy(\.isNumber) else { return nil }
        return String(clock.prefix(2)) + ":" + String(clock.suffix(2))
    }
    var storedText: String? {
        guard let text = try? String(contentsOf: text, encoding: .utf8) else { return nil }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }
}

final class PhoneInbox {
    let receiving: URL
    let inbox: URL
    let working: URL
    let done: URL

    init(project root: URL? = nil) {
        let project = root ?? AppFolder.root
        let base = project.appendingPathComponent("runtime/telefoon")
        receiving = base.appendingPathComponent("ontvangst")
        inbox = base.appendingPathComponent("inbox")
        working = base.appendingPathComponent("verwerken")
        done = base.appendingPathComponent("klaar")
    }
    /// The recording that is coming in right now; leftovers of an interrupted recording are not.
    func incoming() -> PhoneIncoming? {
        let folders = (try? FileManager.default.contentsOfDirectory(at: receiving, includingPropertiesForKeys: nil)) ?? []
        return folders.map { PhoneIncoming(id: $0.lastPathComponent, audio: $0.appendingPathComponent("meelezen.wav")) }
            .first { silence(of: $0).map { $0 < 10 } ?? false }
    }
    /// Seconds since the last audio of this recording came in; nil when it is no longer coming in.
    func silence(of incoming: PhoneIncoming) -> TimeInterval? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: incoming.audio.path)
        return (attributes?[.modificationDate] as? Date).map { Date().timeIntervalSince($0) }
    }
    func hasArrived(_ id: String) -> Bool {
        [inbox, working].contains { folder in
            ((try? recordings(in: folder)) ?? []).contains { PhoneRecording(audio: $0).id == id }
        }
    }
    /// Text recognised before the recording has its final name; hidden, so it is never taken for a recording.
    func earlyOutput(for incoming: PhoneIncoming) throws -> URL {
        try prepare(working)
        return working.appendingPathComponent(".meelezen-" + incoming.id)
    }
    /// Recordings left in verwerken/ by an earlier run come first, then the oldest new arrival.
    func next(excluding busy: [PhoneRecording]) throws -> PhoneRecording? {
        let taken = Set(busy.map { $0.audio.lastPathComponent })
        if let left = try recordings(in: working).first(where: { !taken.contains($0.lastPathComponent) }) {
            return PhoneRecording(audio: left)
        }
        guard let arrived = try recordings(in: inbox).first else { return nil }
        try prepare(working)
        let target = working.appendingPathComponent(arrived.lastPathComponent)
        try FileManager.default.moveItem(at: arrived, to: target)
        return PhoneRecording(audio: target)
    }
    /// The text is safe, so the sound can go; the text file stays until the notice has been handled.
    func removeAudio(_ recording: PhoneRecording) throws { try FileManager.default.removeItem(at: recording.audio) }
    /// The user has seen the text; what the app keeps of it is in the list of dictations.
    func removeText(_ recording: PhoneRecording) throws {
        if FileManager.default.fileExists(atPath: recording.text.path) { try FileManager.default.removeItem(at: recording.text) }
    }
    /// Moves what is left of a recording to klaar/: the sound when it failed, or a text that nobody has read.
    func finish(_ recording: PhoneRecording) throws {
        try prepare(done)
        for source in [recording.audio, recording.text] where FileManager.default.fileExists(atPath: source.path) {
            try FileManager.default.moveItem(at: source, to: done.appendingPathComponent(source.lastPathComponent))
        }
    }
    private func recordings(in folder: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "wav" && !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    private func prepare(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }
}
