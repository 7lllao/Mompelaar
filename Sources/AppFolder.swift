// --- Module Summary ---
// What: The one place that says where this app keeps its own files.
// Connects to: every module that stores something; scripts/verhuis.py and scripts/telefoon_ontvanger.py use the same folder.
// Phase: 16 — folder in the user's Library 2026-12-22 (phase 14 base 2026-12-22).
// Decisions: B29/B33; the app itself holds no data, so it can live in Applications and be replaced by a newer version.
import Foundation

enum AppFolder {
    static let root = choose()
    static let settings = root.appendingPathComponent("settings.json")
    /// Used until someone chooses another folder for dictations, and while that folder cannot be reached.
    static let dictations = root.appendingPathComponent("runtime")
    /// Where PhoneInbox.swift looks for recordings.
    static let phone = root.appendingPathComponent("runtime/telefoon")
    static let phonePage = (Bundle.main.resourceURL ?? root).appendingPathComponent("telefoon")

    private static func choose() -> URL {
        // Test programs have no bundle id, and a proof run only draws pictures: neither may touch someone's real files.
        if Bundle.main.bundleIdentifier == nil || CommandLine.arguments.contains("--ui-proof") {
            return FileManager.default.temporaryDirectory.appendingPathComponent("mompelaar-proef", isDirectory: true)
        }
        // Every new-user build starts empty, in the folder that scripts/build.py --nieuw made for it.
        if AppIdentity.variant == "Nieuw" { return Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent() }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/" + AppIdentity.name, isDirectory: true)
    }
    /// Only this user may look inside. A failure shows up at the first thing that is stored, with its own message.
    static func prepare() {
        do {
            try FileManager.default.createDirectory(at: dictations, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch { NSLog("De map van de app kon niet worden gemaakt.") }
    }
}
