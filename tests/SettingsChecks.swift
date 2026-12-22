// --- Module Summary ---
// What: Check stored settings, the history of dictations and the model list with invented files in a temporary folder.
// Connects to: Preferences.swift, History.swift, WhisperModels.swift and tests/test_settings.py.
// Phase: 14 — implementation 2026-12-22.
// Decisions: B29; no real dictations, settings or models.
import AppKit

func check(_ condition: Bool, _ name: String) {
    if !condition { fputs("FAILED: \(name)\n", stderr); exit(1) }
}
@main enum SettingsChecks {
    static let day = 86400.0
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[2])
        switch CommandLine.arguments[1] {
        case "settings": try settings(folder.appendingPathComponent("settings.json"))
        case "history": try history(folder.appendingPathComponent("runtime"))
        case "folder": try chosenFolder(folder)
        case "models": try models(folder)
        default: exit(2)
        }
    }
    static func settings(_ url: URL) throws {
        let fresh = PreferenceStore(url: url)
        check(fresh.values == Preferences() && fresh.values.interface == "system" && fresh.values.keepDays == 30 && !fresh.values.introduced, "new installation")
        check(!FileManager.default.fileExists(atPath: url.path), "opening settings writes nothing")
        try Data("{\"taal\":\"nl\"}".utf8).write(to: url)
        let old = PreferenceStore(url: url)
        check(old.language == .dutch && old.values.interface == "nl" && old.failure == nil, "settings of an older version")
        try old.change { $0.keepDays = 7 }
        try old.change { $0.speech = "en" }
        let again = PreferenceStore(url: url)
        check(again.values.keepDays == 7 && again.values.speech == "en" && again.values.interface == "nl", "one change keeps the others")
        func menu(_ shown: Bool) -> [String] {
            let entries = AppMenu.sponsor(shown: shown, name: "Mompelaar", action: #selector(NSText.copy(_:)))
            return AppMenu.status(entries, target: NSObject()).items.map(\.title)
        }
        check(menu(false).isEmpty && menu(true).count == 2, "the sponsor entry comes with one dividing line")
        var refused = false
        do { try again.change { $0.model = "../../secret.bin" } } catch { refused = true }
        check(refused && PreferenceStore(url: url).values.model == "ggml-large-v3.bin", "model outside the folder")
        for broken in ["{", "{\"taal\":\"nl\",\"model\":\"/tmp/x.bin\"}", "{\"taal\":\"nl\",\"keep_days\":99999}",
                       "{\"taal\":\"nl\",\"folder\":\"elders\"}"] {
            try Data(broken.utf8).write(to: url)
            let store = PreferenceStore(url: url)
            check(store.failure != nil && store.values.keepDays == Preferences.forever, "broken settings remove nothing")
            check(try String(contentsOf: url, encoding: .utf8) == broken, "broken file stays until a choice")
        }
        print("settings passed")
    }
    static func history(_ own: URL) throws {
        let file = own.appendingPathComponent(History.fileName)
        let list = History(ownFolder: own, keepDays: 30, now: now)
        list.add("  Oude tekst  ", from: .mac, at: now.addingTimeInterval(-40 * day))
        list.add("Vorige week", from: .phone, at: now.addingTimeInterval(-8 * day))
        list.add("Vandaag\nmet twee regels", from: .mac, at: now)
        list.add("Vandaag\nmet twee regels", from: .mac, at: now)
        check(list.entries.map(\.text) == ["Vandaag\nmet twee regels", "Vorige week"], "newest first, expired gone, no double")
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        check(mode == 0o600, "readable by this user only")
        list.add("Één café", from: .mac, at: now)
        check(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600, "still private after adding")
        check(list.search("CAFE").count == 1 && list.search(" ").count == 3 && list.search("niets").isEmpty, "search")

        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd(); try handle.write(contentsOf: Data("{half een regel\n".utf8)); try handle.close()
        let reopened = History(ownFolder: own, keepDays: 30, now: now)
        check(reopened.entries.map(\.text) == list.entries.map(\.text), "same list after a restart")
        check(reopened.expired(after: 7, now: now).count == 1 && reopened.expired(after: 0, now: now).isEmpty, "count before shortening")
        reopened.keep(days: 7, now: now)
        check(reopened.entries.count == 2, "shorter period")
        check(try String(contentsOf: file, encoding: .utf8).contains("{half een regel"), "damaged line is kept")

        reopened.keep(days: 0, now: now)
        reopened.add("Niet bewaren", from: .mac, at: now)
        check(reopened.entries.count == 2, "do not keep adds nothing and leaves the list")
        reopened.keep(days: Preferences.forever, now: now)
        check(History(ownFolder: own, keepDays: Preferences.forever, now: now.addingTimeInterval(9999 * day)).entries.count == 2, "forever")
        reopened.remove(reopened.entries[0].id)
        check(History(ownFolder: own, keepDays: 30, now: now).entries.map(\.text) == ["Vandaag\nmet twee regels"], "delete one")
        reopened.removeAll()
        check(try Data(contentsOf: file).isEmpty, "delete all empties the file")
        let old = own.appendingPathComponent("oud"), line = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","moment":"2026-12-20T10:00:00Z","source":"mac","text":"Zonder model"}"#
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data((line + "\n").utf8).write(to: old.appendingPathComponent(History.fileName))
        let mixed = History(ownFolder: old, keepDays: -1)
        mixed.add("Met model", from: .phone, model: "ggml-small.bin")
        check(History(ownFolder: old, keepDays: -1).entries.map(\.model) == ["ggml-small.bin", nil], "model is kept, older dictations stay readable")
        print("history passed")
    }
    static func chosenFolder(_ root: URL) throws {
        let own = root.appendingPathComponent("own"), disk = root.appendingPathComponent("disk"), other = root.appendingPathComponent("other")
        let manager = FileManager.default
        func file(_ folder: URL) -> URL { folder.appendingPathComponent(History.fileName) }
        try manager.createDirectory(at: disk, withIntermediateDirectories: false)
        let list = History(ownFolder: own, keepDays: 30, now: now)
        list.add("Eerste", from: .mac, at: now.addingTimeInterval(-3))
        try list.move(to: disk)
        check(list.entries.count == 1 && list.folder.path == disk.path, "moved")
        check(manager.fileExists(atPath: file(disk).path) && !manager.fileExists(atPath: file(own).path), "old file is gone after moving")

        // The disk is unplugged: nothing is created in its place and nothing is lost.
        try manager.moveItem(at: disk, to: other)
        list.add("Tweede", from: .mac, at: now.addingTimeInterval(-2))
        check(!list.reachable && !manager.fileExists(atPath: disk.path) && manager.fileExists(atPath: file(own).path), "waits in own folder")
        try manager.removeItem(at: file(own))
        let without = History(folder: disk, ownFolder: own, keepDays: 30, now: now)
        without.add("Derde", from: .phone, at: now.addingTimeInterval(-1))
        check(!without.reachable && without.entries.map(\.text) == ["Derde"], "start without the disk")

        try manager.moveItem(at: other, to: disk)
        let back = History(folder: disk, ownFolder: own, keepDays: 30, now: now)
        check(back.reachable && back.entries.map(\.text) == ["Derde", "Eerste"], "disk is back, newest first")
        check(!manager.fileExists(atPath: file(own).path), "waiting file is empty again")

        var refused = false
        do { try back.move(to: root.appendingPathComponent("does-not-exist")) } catch { refused = true }
        check(refused && back.folder.path == disk.path && back.entries.count == 2, "failed move changes nothing")
        check(manager.fileExists(atPath: file(disk).path), "failed move keeps the file")
        let second = History(ownFolder: own, keepDays: 30, now: now)
        second.add("Nieuw", from: .mac, at: now)
        try second.move(to: disk)
        check(second.entries.map(\.text) == ["Nieuw", "Derde", "Eerste"], "a folder with earlier dictations is added to")
        print("folder passed")
    }
    static func models(_ folder: URL) throws {
        for name in ["ggml-small.bin", "ggml-large-v3.bin", "for-tests-ggml-tiny.bin", "ggml-silero-v6.2.0.bin", "ggml-x.txt"] {
            try Data(count: name.contains("large") ? 20 : 10).write(to: folder.appendingPathComponent(name))
        }
        check(WhisperModel.installed(in: folder).map(\.name) == ["large-v3", "small"], "only real models, largest first")
        check(WhisperModel.installed(in: folder.appendingPathComponent("none")).isEmpty, "missing folder")
        check(WhisperModel.gigabytes(WhisperModel(file: "ggml-large-v3.bin", bytes: 3_095_033_483).memory) == "4.3 GB", "measured memory")
        for name in ["../ggml-a.bin", "ggml-/a.bin", "ggml-a.bin/..", "model.bin", ""] { check(!WhisperModel.isSafe(name), "unsafe name") }
        WhisperRunner.chosenModel = "ggml-small.bin"
        check(WhisperRunner().model.lastPathComponent == "ggml-small.bin", "choice reaches Whisper")
        check(WhisperRunner(model: folder).model == folder, "a fixed model wins")
        print("models passed")
    }
}
