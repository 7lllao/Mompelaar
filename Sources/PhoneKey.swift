// --- Module Summary ---
// What: Create and read the pairing key that the phone page sends with every request.
// Connects to: PhoneService.swift, PhoneSettings.swift and scripts/telefoon_ontvanger.py (reads the same item).
// Phase: 15 — shown in the settings instead of an alert 2026-12-22 (phase 10 base 2026-12-16).
// Decisions: B23/W52; the key lives only in the login Keychain. All access goes through /usr/bin/security,
//            so the receiver can read the item without a Keychain prompt. Never logged.
import Foundation
import Security

enum PhoneKey {
    /// The new-user build makes its own key, so pairing can be tried from the start.
    static let service = "nl.zhaozhou.mompelaar.telefoon" + (Bundle.main.bundleIdentifier?.hasSuffix(".nieuw") == true ? ".nieuw" : "")
    static let account = "telefoon"
    private static let tool = URL(fileURLWithPath: "/usr/bin/security")
    private static let alphabet = Array("abcdefghjkmnpqrstuvwxyz23456789")

    static func existing() -> String? {
        guard let output = try? run(["find-generic-password", "-s", service, "-a", account, "-w"]) else { return nil }
        let key = output.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }
    /// Five groups of four unambiguous characters (about 99 bits), easy to type on a phone.
    static func generate() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 20)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw DictationFailure(L("No secure key could be made."))
        }
        let characters = bytes.map { alphabet[Int($0) % alphabet.count] }
        return stride(from: 0, to: 20, by: 4).map { String(characters[$0..<$0 + 4]) }.joined(separator: "-")
    }
    static func ensure() throws -> String {
        if let key = existing() { return key }
        let key = try generate()
        _ = try run(["add-generic-password", "-s", service, "-a", account, "-w", key,
                     "-l", "Mompelaar telefoon", "-T", tool.path])
        guard existing() == key else { throw DictationFailure(L("The key could not be stored in the Keychain.")) }
        return key
    }
    private static func run(_ arguments: [String]) throws -> String {
        let child = Process(), output = Pipe()
        child.executableURL = tool
        child.arguments = arguments
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        try child.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        child.waitUntilExit()
        guard child.terminationStatus == 0 else { throw DictationFailure(L("The Keychain refused the action.")) }
        return String(decoding: data, as: UTF8.self)
    }
}
