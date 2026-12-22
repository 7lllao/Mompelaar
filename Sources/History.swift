// --- Module Summary ---
// What: Keep the text of earlier dictations in the folder the user chose, find them again and remove them on time.
// Connects to: Controller.swift (adds), SettingsModel.swift and HistoryTab.swift (shows), tests/SettingsChecks.swift.
// Phase: 14 — implementation 2026-12-22.
// Decisions: B29/B30; text only, readable by this user only, never audio or app names. One JSON line per dictation, so
//            an interrupted write can only damage the last line; damaged lines are kept, not dropped. While the chosen
//            folder is out of reach, for example on an unplugged disk, texts wait in the app's own folder.
import Foundation

struct Dictation: Codable, Equatable, Identifiable {
    enum Source: String, Codable { case mac, phone }
    let id: UUID
    let moment: Date
    let source: Source
    let text: String
    /// File name of the Whisper model; absent for dictations from before 0.13.1.
    var model: String?
}
final class History {
    static let fileName = "dictaten.jsonl"
    private let ownFolder: URL
    private var file: URL
    private var damaged: [String] = []
    private(set) var keepDays: Int
    /// Newest first.
    private(set) var entries: [Dictation] = []
    /// False while texts wait in the app's own folder because the chosen one cannot be reached.
    private(set) var reachable = true
    var folder: URL { file.deletingLastPathComponent() }
    var changed: (() -> Void)?

    init(folder chosen: URL? = nil, ownFolder: URL = AppFolder.dictations, keepDays: Int, now: Date = Date()) {
        self.ownFolder = ownFolder; self.keepDays = keepDays
        let waiting = ownFolder.appendingPathComponent(Self.fileName)
        reachable = chosen.map(Self.isFolder) ?? true
        file = reachable ? (chosen ?? ownFolder).appendingPathComponent(Self.fileName) : waiting
        merge(Self.read(file))
        if file != waiting, FileManager.default.fileExists(atPath: waiting.path) {
            merge(Self.read(waiting))
            if (try? writeChecked()) != nil { try? FileManager.default.removeItem(at: waiting) }
        }
        if !expired(after: keepDays, now: now).isEmpty { removeExpired(now: now) }
    }
    func add(_ text: String, from source: Dictation.Source, model: String? = nil, at moment: Date = Date()) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A phone text that was still on screen comes by again after a restart.
        guard keepDays != 0, !clean.isEmpty, entries.first?.text != clean else { return }
        let entry = Dictation(id: UUID(), moment: moment, source: source, text: clean, model: model)
        entries.insert(entry, at: 0)
        if expired(after: keepDays, now: moment).isEmpty { append(entry) } else { removeExpired(now: moment) }
        changed?()
    }
    func search(_ words: String) -> [Dictation] {
        let query = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? entries : entries.filter { $0.text.localizedStandardContains(query) }
    }
    /// What a shorter period would remove; choosing "do not keep" leaves the existing list alone.
    func expired(after days: Int, now: Date = Date()) -> [Dictation] {
        guard days > 0 else { return [] }
        let limit = now.addingTimeInterval(-Double(days) * 86400)
        return entries.filter { $0.moment < limit }
    }
    func keep(days: Int, now: Date = Date()) {
        keepDays = days
        if !expired(after: days, now: now).isEmpty { removeExpired(now: now); changed?() }
    }
    func remove(_ id: UUID) { entries.removeAll { $0.id == id }; rewrite(); changed?() }
    func removeAll() { entries = []; damaged = []; rewrite(); changed?() }

    /// Writes everything to the new folder and reads it back before the old file goes. Dictations that are already
    /// in the new folder, for example from an earlier installation, are added to the list.
    func move(to chosen: URL?) throws {
        let target = (chosen ?? ownFolder).appendingPathComponent(Self.fileName)
        guard target.standardizedFileURL != file.standardizedFileURL else { return }
        let old = (file: file, entries: entries, damaged: damaged)
        merge(Self.read(target))
        file = target
        do { try writeChecked() } catch {
            file = old.file; entries = old.entries; damaged = old.damaged
            throw DictationFailure(L("The dictations could not be moved to this folder. Nothing has changed."))
        }
        try? FileManager.default.removeItem(at: old.file)
        reachable = true
        changed?()
    }

    private static func isFolder(_ url: URL) -> Bool {
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &folder) && folder.boolValue
    }
    private static func read(_ file: URL) -> (entries: [Dictation], damaged: [String]) {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        var entries: [Dictation] = [], damaged: [String] = []
        for line in ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n") {
            if let entry = try? decoder.decode(Dictation.self, from: Data(line.utf8)) { entries.append(entry) }
            else { damaged.append(String(line)) }
        }
        return (entries.reversed(), damaged)
    }
    private func merge(_ other: (entries: [Dictation], damaged: [String])) {
        let known = Set(entries.map(\.id))
        let new = other.entries.filter { !known.contains($0.id) }
        entries = entries.isEmpty ? new : (entries + new).sorted { $0.moment > $1.moment }
        damaged += other.damaged.filter { !damaged.contains($0) }
    }
    private func removeExpired(now: Date) {
        let gone = Set(expired(after: keepDays, now: now).map(\.id))
        entries.removeAll { gone.contains($0.id) }
        rewrite()
    }
    private static func line(_ entry: Dictation) throws -> Data {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(entry) + Data([0x0a])
    }
    private func append(_ entry: Dictation) {
        guard FileManager.default.fileExists(atPath: file.path) else { rewrite(); return }
        do {
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Self.line(entry))
        } catch { rewrite() }
    }
    private func rewrite() {
        if (try? write()) != nil { return }
        let waiting = ownFolder.appendingPathComponent(Self.fileName)
        if file != waiting { file = waiting; reachable = false; if (try? write()) != nil { return } }
        NSLog("The history file could not be updated; the texts stay in memory.")
    }
    private func write() throws {
        if folder.path == ownFolder.path {   // a chosen folder is never created: it may be a disk that is not connected
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
        var data = Data(damaged.map { $0 + "\n" }.joined().utf8)
        for entry in entries.reversed() { data += try Self.line(entry) }
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
    private func writeChecked() throws {
        try write()
        guard Self.read(file).entries.count == entries.count else { throw DictationFailure("incomplete") }
    }
}
