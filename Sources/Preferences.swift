// --- Module Summary ---
// What: Validate, keep and store the choices from the settings window in one small file.
// Connects to: main.swift, Controller.swift, SettingsModel.swift, AppFolder.swift and tests/SettingsChecks.swift.
// Phase: 14 — implementation 2026-12-22 (replaces SpeechPreferences from phase 2).
// Decisions: B09/B29; unreadable settings are reported and never remove anything.
import Foundation

struct Preferences: Codable, Equatable {
    static let forever = -1
    static let longestTerm = 3650
    var speech = SpeechLanguage.automatic.code
    var interface = Interface.system
    var keepDays = 30
    var model = WhisperRunner.standardModel
    /// Nil is the default shortcut of this app.
    var shortcut: Shortcut?
    /// Folder for the dictations; nil is the app's own folder.
    var folder: String?
    /// Nothing is kept until someone has answered the questions of the introduction.
    var introduced = false
    // The phone page. The default port differs from 8780, which scripts/telefoon_ontvanger.py uses.
    var phoneOn = false
    var port = 17795
    var portFromCommand = false
    var portCommand = ""
    var useTailscale = true
    var ownAddress = ""
    enum CodingKeys: String, CodingKey { case speech = "taal", interface, keepDays = "keep_days", model, shortcut, folder, introduced
        case phoneOn = "phone_on", port, portFromCommand = "port_from_command", portCommand = "port_command"
        case useTailscale = "use_tailscale", ownAddress = "own_address"
    }

    init() {}
    init(from decoder: Decoder) throws {
        let stored = try decoder.container(keyedBy: CodingKeys.self)
        speech = try stored.decode(String.self, forKey: .speech)
        // Versions before 0.12 only spoke Dutch; their settings file has no app language.
        interface = try stored.decodeIfPresent(String.self, forKey: .interface) ?? "nl"
        keepDays = try stored.decodeIfPresent(Int.self, forKey: .keepDays) ?? keepDays
        model = try stored.decodeIfPresent(String.self, forKey: .model) ?? model
        shortcut = try stored.decodeIfPresent(Shortcut.self, forKey: .shortcut)
        folder = try stored.decodeIfPresent(String.self, forKey: .folder)
        introduced = try stored.decodeIfPresent(Bool.self, forKey: .introduced) ?? introduced
        phoneOn = try stored.decodeIfPresent(Bool.self, forKey: .phoneOn) ?? phoneOn
        port = try stored.decodeIfPresent(Int.self, forKey: .port) ?? port
        portFromCommand = try stored.decodeIfPresent(Bool.self, forKey: .portFromCommand) ?? portFromCommand
        portCommand = try stored.decodeIfPresent(String.self, forKey: .portCommand) ?? portCommand
        useTailscale = try stored.decodeIfPresent(Bool.self, forKey: .useTailscale) ?? useTailscale
        ownAddress = try stored.decodeIfPresent(String.self, forKey: .ownAddress) ?? ownAddress
    }
    var isValid: Bool {
        SpeechLanguage(code: speech) != nil && Self.forever...Self.longestTerm ~= keepDays && WhisperModel.isSafe(model) && shortcut?.isUsable != false
            && folder?.hasPrefix("/") != false && 1024...65535 ~= port && portCommand.utf8.count <= 1500 && ownAddress.utf8.count <= 300
    }
}
final class PreferenceStore {
    let url: URL
    private(set) var values = Preferences()
    /// Set while the file on disk is unreadable; the next successful change repairs it.
    private(set) var failure: String?
    var folder: URL? { values.folder.map { URL(fileURLWithPath: $0, isDirectory: true) } }
    var language: SpeechLanguage { SpeechLanguage(code: values.speech) ?? .automatic }

    init(url: URL = AppFolder.settings) {
        self.url = url
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            let stored = try JSONDecoder().decode(Preferences.self, from: size <= 4096 ? Data(contentsOf: url) : Data())
            guard stored.isValid else { throw DictationFailure("invalid") }
            values = stored
        } catch {
            values.keepDays = Preferences.forever   // the real choice is unknown, so no old dictation may disappear
            failure = L("The settings are unreadable. Choose your dictation language again in the strip.")
        }
    }
    func change(_ edit: (inout Preferences) -> Void) throws {
        var next = values
        edit(&next)
        guard next.isValid else { throw DictationFailure(L("This choice is not possible.")) }
        do { try JSONEncoder().encode(next).write(to: url, options: .atomic) }
        catch { throw DictationFailure(L("The settings could not be saved. Check access to the folder of this app.")) }
        values = next
        failure = nil
    }
}
