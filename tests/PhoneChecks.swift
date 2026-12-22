// --- Module Summary ---
// What: Verify the phone inbox queue (age order, recovery, nothing deleted) and the pairing-key format.
// Connects to: PhoneInbox.swift, PhoneKey.swift, Domain.swift and test_phone.py.
// Phase: 10 — implementation 2026-12-16.
// Decisions: B23; synthetic files in a temporary project folder, no Keychain writes, no Whisper.
import Foundation

func require(_ condition: Bool, _ label: String) {
    if !condition { fputs("FAILED: \(label)\n", stderr); exit(1) }
}
@main struct PhoneChecks {
    static func main() {
        switch CommandLine.arguments[1] {
        case "queue": queue(URL(fileURLWithPath: CommandLine.arguments[2]))
        case "key": key()
        default: require(false, "unknown mode")
        }
    }
    static func write(_ url: URL, bytes: Int) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: Data(count: bytes))
    }
    static func names(_ folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }
    static func queue(_ project: URL) {
        let inbox = PhoneInbox(project: project)
        require((try? inbox.next(excluding: [])) == .some(nil), "empty inbox gives nothing")
        write(inbox.inbox.appendingPathComponent("20261216-143205-bbbbbbbbbbbb.wav"), bytes: 44 + 64000)
        write(inbox.inbox.appendingPathComponent("20261216-090000-aaaaaaaaaaaa.wav"), bytes: 44)
        write(inbox.inbox.appendingPathComponent(".20261216-080000-cccccccccccc.wav.tmp"), bytes: 44)
        guard let first = try? inbox.next(excluding: []) else { return require(false, "oldest arrival taken") }
        require(first.audio.lastPathComponent.hasPrefix("20261216-090000"), "oldest first")
        require(first.audio.deletingLastPathComponent().lastPathComponent == "verwerken", "moved to verwerken")
        require(first.arrival == "09:00", "arrival clock")
        let again = try? inbox.next(excluding: [])
        require(again == .some(first), "an unfinished recording is offered again (restart recovery)")
        guard let second = try? inbox.next(excluding: [first]) else { return require(false, "next arrival taken") }
        require(second.audio.lastPathComponent.hasPrefix("20261216-143205"), "second in age order")
        require(abs(second.seconds - 2.0) < 0.001, "duration from 16 kHz mono size")
        try? "Hallo".write(to: first.text, atomically: true, encoding: .utf8)
        require(first.storedText == "Hallo", "stored text readable")
        require((try? inbox.finish(first)) != nil, "finish succeeds")
        require(names(inbox.done) == ["20261216-090000-aaaaaaaaaaaa.txt", "20261216-090000-aaaaaaaaaaaa.wav"],
                "audio and text kept in klaar")
        require((try? inbox.removeAudio(second)) != nil && names(inbox.working).isEmpty, "sound removed once the text is safe")
        try? "Nog een".write(to: second.text, atomically: true, encoding: .utf8)
        require((try? inbox.finish(second)) != nil && names(inbox.done).contains(second.text.lastPathComponent), "unread text waits in klaar")
        try? "Gelezen".write(to: second.text, atomically: true, encoding: .utf8)
        require((try? inbox.removeText(second)) != nil && (try? inbox.removeText(second)) != nil && names(inbox.working).isEmpty, "text that was read is gone")
        require(names(inbox.inbox) == [".20261216-080000-cccccccccccc.wav.tmp"], "partial upload left untouched")
        require(PhoneRecording(audio: URL(fileURLWithPath: "/x/opname.wav")).arrival == nil, "foreign name has no clock")
        print("phone queue checks passed")
    }
    static func key() {
        guard let one = try? PhoneKey.generate(), let two = try? PhoneKey.generate() else { return require(false, "key generated") }
        let groups = one.split(separator: "-")
        require(groups.count == 5 && groups.allSatisfy { $0.count == 4 }, "five groups of four")
        require(one.allSatisfy { $0 == "-" || "abcdefghjkmnpqrstuvwxyz23456789".contains($0) }, "unambiguous characters only")
        require(one != two, "keys differ")
        print("phone key checks passed")
    }
}
