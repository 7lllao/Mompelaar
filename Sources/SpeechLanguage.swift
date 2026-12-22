// --- Module Summary ---
// What: The languages that Whisper knows, named and sorted in the language of the app.
// Connects to: Preferences.swift, PanelContent.swift, SettingsTabs.swift, WhisperRunner.swift and ExtensionChecks.swift.
// Phase: 14 — names in the app language 2026-12-22 (phase 2 base 2026-11-10).
// Decisions: B09/B29; an unknown code is refused, never replaced silently.
import Foundation

struct SpeechLanguage: Equatable {
    let code: String
    private static let codes = "en zh de es ru ko fr ja pt tr pl ca nl ar sv it id hi fi vi he uk el ms cs ro da hu ta no th ur hr bg lt la mi ml cy sk te fa lv bn sr az sl kn et mk br eu is hy ne mn bs kk sq sw gl mr pa si km sn yo so af oc ka be tg sd gu am yi lo uz fo ht ps tk nn mt sa lb my bo tl mg as tt haw ln ha ba jw su yue".split(separator: " ").map(String.init)
    static let automatic = SpeechLanguage(known: "auto")
    static let dutch = SpeechLanguage(known: "nl")
    private init(known code: String) { self.code = code }
    init?(code: String) {
        guard code == "auto" || Self.codes.contains(code) else { return nil }
        self.code = code
    }
    var name: String {
        if code == "auto" { return L("Automatic") }
        let locale = Interface.locale
        return (locale.localizedString(forLanguageCode: code) ?? code).capitalized(with: locale)
    }
    var menuTitle: String { code == "auto" ? "Auto" : name }
    static var choices: [SpeechLanguage] {
        let pinned = [automatic, dutch, SpeechLanguage(known: "en")]
        let remaining = codes.filter { $0 != "nl" && $0 != "en" }.map { SpeechLanguage(known: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return pinned + remaining
    }
}
