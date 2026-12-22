// --- Module Summary ---
// What: Put the parts that a phone sends together to one WAV in the inbox, in the same way as the Python receiver.
// Connects to: PhoneRoutes.swift (calls it), PhoneInbox.swift (reads the result) and tests/test_phone_server.py.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B23/B26/B31; same folders, names and answers as scripts/telefoon_ontvanger.py. The parts are the source:
//            meelezen.wav only grows along for recognition during speech, a finished recording appears in one step.
import Foundation

final class PhoneStore {
    struct Refusal: Error {
        let status: Int
        let message: String
        var missing: [Int]?
    }
    static let headerBytes = 44
    let maxPartBytes: Int
    private let maxParts: Int
    private let parts: URL
    private let inbox: URL
    private let files = FileManager.default

    init(base: URL, maxPartBytes: Int = 524_288, maxParts: Int = 2880) throws {
        self.maxPartBytes = maxPartBytes; self.maxParts = maxParts
        parts = base.appendingPathComponent("ontvangst"); inbox = base.appendingPathComponent("inbox")
        for folder in [base, parts, inbox] {
            try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
    }
    func storePart(_ recording: String, index: Int, data: Data) throws {
        guard 0..<maxParts ~= index else { throw Refusal(status: 400, message: "Invalid part number.") }
        guard !data.isEmpty, data.count <= maxPartBytes, data.count % 2 == 0 else { throw Refusal(status: 400, message: "Invalid part size.") }
        if try finished(recording) != nil { return }
        let folder = parts.appendingPathComponent(recording)
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: part(folder, index), options: .atomic)
        try extendLive(folder)
    }
    /// Cancelled on the phone: remove what this unfinished recording left here.
    func discard(_ recording: String) throws {
        let folder = parts.appendingPathComponent(recording)
        if files.fileExists(atPath: folder.path) { try files.removeItem(at: folder) }
    }
    /// Returns the length in seconds; repeating it for a finished recording changes nothing.
    func complete(_ recording: String, count: Int) throws -> Double {
        if let done = try finished(recording) { return Double(try size(done) - Self.headerBytes) / 32000 }
        guard 1...maxParts ~= count else { throw Refusal(status: 400, message: "Invalid number of parts.") }
        let folder = parts.appendingPathComponent(recording)
        let missing = (0..<count).filter { !files.fileExists(atPath: part(folder, $0).path) }
        guard missing.isEmpty else { throw Refusal(status: 409, message: "Parts are missing.", missing: missing) }
        let stored = try files.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".pcm") }.count
        guard stored == count else { throw Refusal(status: 409, message: "More parts than announced.") }
        let total = try (0..<count).reduce(0) { $0 + (try size(part(folder, $1))) }
        try writeRecording(recording, from: folder, count: count, total: total)
        try files.removeItem(at: folder)
        return Double(total) / 32000
    }

    private func part(_ folder: URL, _ index: Int) -> URL { folder.appendingPathComponent(String(format: "%05d.pcm", index)) }
    private func size(_ file: URL) throws -> Int { (try files.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.intValue ?? 0 }
    private func finished(_ recording: String) throws -> URL? {
        try files.contentsOfDirectory(atPath: inbox.path).first { $0.hasSuffix("-" + recording + ".wav") && !$0.hasPrefix(".") }
            .map { inbox.appendingPathComponent($0) }
    }
    /// Appends the parts that follow on without a gap; continues correctly after a restart or a partial write.
    private func extendLive(_ folder: URL) throws {
        let live = folder.appendingPathComponent("meelezen.wav")
        if !files.fileExists(atPath: live.path) { try Self.header(dataBytes: 0).write(to: live) }
        let output = try FileHandle(forWritingTo: live)
        defer { try? output.close() }
        var written = Int(try output.seekToEnd()) - Self.headerBytes, start = 0
        for index in 0..<maxParts {
            let file = part(folder, index)
            guard files.fileExists(atPath: file.path) else { return }
            let end = start + (try size(file))
            if end > written {
                try output.write(contentsOf: Data(contentsOf: file).dropFirst(max(0, written - start)))
                written = end
            }
            start = end
        }
    }
    private func writeRecording(_ recording: String, from folder: URL, count: Int, total: Int) throws {
        let clock = DateFormatter(); clock.locale = Locale(identifier: "en_US_POSIX"); clock.dateFormat = "yyyyMMdd-HHmmss"
        let name = clock.string(from: Date()) + "-" + recording + ".wav"
        let temporary = inbox.appendingPathComponent("." + name + ".tmp")
        guard files.createFile(atPath: temporary.path, contents: Self.header(dataBytes: total), attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let output = try FileHandle(forWritingTo: temporary)
        defer { try? output.close() }
        try output.seekToEnd()
        for index in 0..<count { try output.write(contentsOf: Data(contentsOf: part(folder, index))) }
        try output.synchronize()
        try files.moveItem(at: temporary, to: inbox.appendingPathComponent(name))
    }
    /// 16 kHz, mono, 16 bit.
    static func header(dataBytes: Int) -> Data {
        var data = Data("RIFF".utf8)
        func add<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        add(UInt32(36 + dataBytes)); data += Data("WAVEfmt ".utf8)
        add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(UInt32(16000)); add(UInt32(32000)); add(UInt16(2)); add(UInt16(16))
        data += Data("data".utf8); add(UInt32(dataBytes))
        return data
    }
}
