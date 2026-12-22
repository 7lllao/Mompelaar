// --- Module Summary ---
// What: Check which shortcuts are accepted, how they are written and stored, and that one app at a time owns them.
// Connects to: Shortcut.swift, HotKey.swift, Preferences.swift and tests/test_shortcut.py.
// Phase: 16 — implementation 2026-12-22.
// Decisions: B34; "hold" registers ⌃⌥⇧⌘F20 for a moment, which no keyboard sends by accident. Nothing is typed.
import Carbon
import Foundation

func check(_ condition: Bool, _ name: String) {
    if !condition { fputs("FAILED: \(name)\n", stderr); exit(1) }
}
@main enum ShortcutChecks {
    static let three = controlKey | optionKey | cmdKey

    static func main() throws {
        switch CommandLine.arguments[1] {
        case "rules": rules()
        case "system": system()
        case "stored": try stored(URL(fileURLWithPath: CommandLine.arguments[2]))
        case "hold": hold(seconds: Double(CommandLine.arguments[2])!)
        default: exit(2)
        }
    }
    static func rules() {
        check(Shortcut.standard == Shortcut(key: kVK_ANSI_D, modifiers: three) && Shortcut.standard.isUsable, "default")
        check(Shortcut.standard.label.hasPrefix("⌃⌥⌘") && Shortcut.standard.label.count == 4 && Shortcut.standard.menuKey.count == 1, "written like in a menu")
        check(Shortcut(key: kVK_F5, modifiers: 0).label == "F5" && Shortcut(key: kVK_F5, modifiers: 0).isUsable, "function key alone")
        check(Shortcut(key: kVK_Space, modifiers: optionKey | shiftKey).label == "⌥⇧Space", "space")
        check(Shortcut(key: kVK_LeftArrow, modifiers: three).label == "⌃⌥⌘←", "arrow")
        for (key, modifiers) in [(kVK_ANSI_C, cmdKey), (kVK_ANSI_D, 0), (kVK_ANSI_D, shiftKey), (kVK_Escape, three), (kVK_ANSI_D, alphaLock | cmdKey), (900, three), (-1, three)] {
            check(!Shortcut(key: key, modifiers: modifiers).isUsable, "refused: \(key) \(modifiers)")
        }
    }
    static func system() {
        let entry = { (key: Int, modifiers: Int, on: Bool) -> [String: Any] in
            [kHISymbolicHotKeyCode as String: key, kHISymbolicHotKeyModifiers as String: modifiers, kHISymbolicHotKeyEnabled as String: on]
        }
        let fn = 1 << 17, chosen = Shortcut(key: kVK_ANSI_4, modifiers: cmdKey | shiftKey)
        check(Shortcut.contains(chosen, in: [entry(kVK_ANSI_4, cmdKey | shiftKey, true)]), "in use")
        check(!Shortcut.contains(chosen, in: [entry(kVK_ANSI_4, cmdKey | shiftKey, false), entry(kVK_ANSI_4, cmdKey, true)]), "switched off or other keys")
        check(!Shortcut.contains(chosen, in: [entry(kVK_ANSI_4, cmdKey | shiftKey | fn, true)]), "fn with a letter is something else")
        check(Shortcut.contains(Shortcut(key: kVK_LeftArrow, modifiers: controlKey | shiftKey), in: [entry(kVK_LeftArrow, controlKey | shiftKey | fn, true)]), "arrows carry fn")
        check(!Shortcut.standard.isUsedByMacOS, "the default is free on this Mac")
    }
    static func stored(_ url: URL) throws {
        try Data("{\"taal\":\"nl\"}".utf8).write(to: url)
        let store = PreferenceStore(url: url)
        check(store.failure == nil && store.values.shortcut == nil, "older settings use the default")
        let chosen = Shortcut(key: kVK_Space, modifiers: controlKey | optionKey)
        try store.change { $0.shortcut = chosen }
        check(PreferenceStore(url: url).values.shortcut == chosen, "stored")
        var refused = false
        do { try store.change { $0.shortcut = Shortcut(key: kVK_ANSI_C, modifiers: cmdKey) } } catch { refused = true }
        check(refused && PreferenceStore(url: url).values.shortcut == chosen, "copying stays free")
        try Data("{\"taal\":\"nl\",\"shortcut\":{\"key\":8,\"modifiers\":256}}".utf8).write(to: url)
        check(PreferenceStore(url: url).failure != nil, "a damaged file cannot take copying either")
    }
    static func hold(seconds: Double) {
        let hotkey = HotKey(), all = controlKey | optionKey | shiftKey | cmdKey
        let taken = hotkey.use(Shortcut(key: kVK_F20, modifiers: all))
        print(taken ? "taken" : "refused"); fflush(stdout)
        Thread.sleep(forTimeInterval: seconds)
        if taken {
            check(!hotkey.use(Shortcut(key: kVK_ANSI_C, modifiers: cmdKey)) && hotkey.use(Shortcut(key: kVK_F20, modifiers: all)), "refusal keeps the old one")
            check(hotkey.use(Shortcut(key: kVK_F19, modifiers: all)), "change")
            hotkey.release()
        }
    }
}
