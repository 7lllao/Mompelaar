// --- Module Summary ---
// What: Show every visible text in the chosen app language; the English text in the code is also the key.
// Connects to: every file with visible text, Steady.swift, Preferences.swift and resources/<code>.lproj/Localizable.strings.
// Use: L("Text inserted in %@.", name). A new language is one new folder in resources; see tests/test_settings.py.
// Phase: 14 — implementation 2026-12-22.
// Decisions: B29; a missing translation shows English, never an empty text.
import Foundation

enum Interface {
    static let system = "system"
    /// Languages inside the app itself, such as ["en", "nl"].
    static let available = Bundle.main.localizations.filter { $0 != "Base" }.sorted()
    private(set) static var code = "en"
    private static let translations = Dictionary(uniqueKeysWithValues: available.compactMap { code in
        Bundle.main.url(forResource: code, withExtension: "lproj").flatMap { Bundle(url: $0) }.map { (code, $0) }
    })
    static var locale: Locale { Locale(identifier: code) }

    /// Accepts a language code; "system" or an unknown code follows the language order of this Mac.
    static func use(_ choice: String) {
        code = available.contains(choice) ? choice
            : Bundle.preferredLocalizations(from: available, forPreferences: Locale.preferredLanguages).first ?? "en"
    }
    static func text(_ key: String, in language: String = code) -> String {
        translations[language]?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
    /// Each language in its own words, so it can be found by someone who cannot read the current one.
    static func ownName(of code: String) -> String {
        let locale = Locale(identifier: code)
        return (locale.localizedString(forLanguageCode: code) ?? code).capitalized(with: locale)
    }
}
func L(_ key: String, _ values: CVarArg...) -> String {
    let text = Interface.text(key)
    return values.isEmpty ? text : String(format: text, arguments: values)
}
