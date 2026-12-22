// --- Module Summary ---
// What: One key combination: how it is written, whether it can be used, and whether macOS already uses it.
// Connects to: HotKey.swift, Preferences.swift, ShortcutRow.swift, the menu and every text that names the shortcut.
// Phase: 16 — implementation 2026-12-22.
// Decisions: B34; stores the place of the key, so the name follows the keyboard layout. At least two of ⌃ ⌥ ⇧ ⌘,
//            because with one of them an ordinary shortcut such as copying would stop working in every other app.
import AppKit
import Carbon

struct Shortcut: Codable, Equatable {
    let key: Int
    /// Carbon flags, the kind that RegisterEventHotKey and the list of macOS use.
    let modifiers: Int

    static let standard = Shortcut(key: AppIdentity.standardKey, modifiers: controlKey | optionKey | cmdKey)
    /// The choice from the settings; set at the start and after every change.
    static var current = standard

    private static let flags: [(carbon: Int, sign: String, cocoa: NSEvent.ModifierFlags)] =
        [(controlKey, "⌃", .control), (optionKey, "⌥", .option), (shiftKey, "⇧", .shift), (cmdKey, "⌘", .command)]
    private static let functionKeys = [kVK_F1: 1, kVK_F2: 2, kVK_F3: 3, kVK_F4: 4, kVK_F5: 5, kVK_F6: 6, kVK_F7: 7, kVK_F8: 8, kVK_F9: 9,
                                       kVK_F10: 10, kVK_F11: 11, kVK_F12: 12, kVK_F13: 13, kVK_F14: 14, kVK_F15: 15, kVK_F16: 16,
                                       kVK_F17: 17, kVK_F18: 18, kVK_F19: 19, kVK_F20: 20]
    private static let arrows = [kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
    private static let signs = [kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
                                kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟"].merging(arrows) { sign, _ in sign }

    init(key: Int, modifiers: Int) { self.key = key; self.modifiers = modifiers }
    init(pressed event: NSEvent) {
        self.init(key: Int(event.keyCode), modifiers: Self.flags.filter { event.modifierFlags.contains($0.cocoa) }.reduce(0) { $0 | $1.carbon })
    }
    /// Also guards the settings file: a shortcut that fails here is never registered.
    var isUsable: Bool {
        let all = Self.flags.reduce(0) { $0 | $1.carbon }
        guard 0...127 ~= key, key != kVK_Escape, modifiers & ~all == 0 else { return false }
        return Self.functionKeys[key] != nil || (modifiers.nonzeroBitCount >= 2 && modifiers & ~shiftKey != 0)
    }
    var label: String { Self.flags.filter { modifiers & $0.carbon != 0 }.map(\.sign).joined() + keyName }
    private var keyName: String {
        if let number = Self.functionKeys[key] { return "F\(number)" }
        if key == kVK_Space { return L("Space") }
        return Self.signs[key] ?? Self.letter(of: key)?.uppercased() ?? "#\(key)"
    }
    /// For the menu, which shows the same combination behind "Dictate / stop"; empty when a menu cannot show the key.
    var menuKey: String {
        if let number = Self.functionKeys[key], let sign = UnicodeScalar(NSF1FunctionKey + number - 1) { return String(sign) }
        return key == kVK_Space ? " " : Self.signs[key] == nil ? Self.letter(of: key) ?? "" : ""
    }
    var menuModifiers: NSEvent.ModifierFlags { NSEvent.ModifierFlags(Self.flags.filter { modifiers & $0.carbon != 0 }.map(\.cocoa)) }

    private static func letter(of key: Int) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(key), UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, characters.count, &length, &characters)
        }
        let text = String(utf16CodeUnits: characters, count: length).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        return status == noErr && !text.isEmpty ? text : nil
    }

    /// macOS handles its own shortcuts first and does not report them as taken.
    var isUsedByMacOS: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return Self.contains(self, in: all)
    }
    static func contains(_ shortcut: Shortcut, in system: [[String: Any]]) -> Bool {
        let fn = 1 << 17, all = flags.reduce(0) { $0 | $1.carbon }
        // Arrows and function keys always carry the fn flag; with a letter it means that fn itself has to be pressed.
        let carriesFn = arrows[shortcut.key] != nil || functionKeys[shortcut.key] != nil
        return system.contains { entry in
            guard entry[kHISymbolicHotKeyEnabled as String] as? Bool == true, entry[kHISymbolicHotKeyCode as String] as? Int == shortcut.key,
                  let modifiers = entry[kHISymbolicHotKeyModifiers as String] as? Int else { return false }
            return modifiers & all == shortcut.modifiers && (carriesFn || modifiers & fn == 0)
        }
    }
}
