// --- Module Summary ---
// What: Build the menu under the menu-bar icon, and the hidden menu that makes ⌘C, ⌘V and ⌘W work in windows.
// Connects to: main.swift, which owns the actions.
// Phase: 14 — implementation 2026-12-22 (menu moved from main.swift).
// Decisions: B01/B29/B30/B44; the order follows AeroSpace: version, actions, sponsor, settings, quit.
import AppKit

enum AppMenu {
    struct Entry {
        var title = ""
        var action: Selector?
        var key = ""
        var modifiers: NSEvent.ModifierFlags = .command
        var notes: [String] = []
        /// A dividing line.
        static let line = Entry()
    }
    /// The sponsor entry with its own dividing line.
    static func sponsor(shown: Bool, name: String, action: Selector) -> [Entry] {
        guard shown else { return [] }
        return [.init(title: L("Sponsor %@ on GitHub", name), action: action,
                      notes: [L("%@ is free and open source", name), L("Your support matters")]), .line]
    }
    /// Entries without an action, such as the version, are shown in grey.
    static func status(_ entries: [Entry], target: AnyObject) -> NSMenu {
        let menu = NSMenu()
        for entry in entries {
            if entry.title.isEmpty { menu.addItem(.separator()); continue }
            let item = NSMenuItem(title: entry.title, action: entry.action, keyEquivalent: entry.key)
            item.keyEquivalentModifierMask = entry.modifiers
            item.target = target
            if !entry.notes.isEmpty { item.attributedTitle = titled(entry) }
            menu.addItem(item)
        }
        return menu
    }
    private static func titled(_ entry: Entry) -> NSAttributedString {
        let text = NSMutableAttributedString(string: entry.title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
        text.append(NSAttributedString(string: "\n" + entry.notes.joined(separator: "\n"),
                                       attributes: [.font: NSFont.menuFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]))
        return text
    }
    static func windowShortcuts() -> NSMenu {
        let menu = NSMenu(), edit = NSMenuItem(), commands = NSMenu()
        let entries: [(String, Selector, String)] = [
            (L("Cut"), #selector(NSText.cut(_:)), "x"), (L("Copy"), #selector(NSText.copy(_:)), "c"),
            (L("Paste"), #selector(NSText.paste(_:)), "v"), (L("Select all"), #selector(NSText.selectAll(_:)), "a"),
            (L("Close"), #selector(NSWindow.performClose(_:)), "w")]
        for (title, action, key) in entries { commands.addItem(withTitle: title, action: action, keyEquivalent: key) }
        edit.submenu = commands
        menu.addItem(NSMenuItem()); menu.addItem(edit)   // macOS reserves the first entry for the app itself
        return menu
    }
}
