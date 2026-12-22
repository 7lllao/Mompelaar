// --- Module Summary ---
// What: Tell the normal app, the trial build and the new-user build apart, so they can run side by side.
// Connects to: main.swift, Controller.swift, PanelContent.swift, Delivery.swift, target modules and scripts/build.py --proef and --nieuw.
// Phase: 16 — new name 2026-12-22 (phase 11 base 2026-12-22).
// Decisions: B25/B32/B33; these builds only differ in name, bundle id, folder, shortcut and menu-bar icon.
import Carbon
import Foundation

enum AppIdentity {
    /// Empty for the normal app, otherwise "Proef" or "Nieuw".
    static let variant = Bundle.main.object(forInfoDictionaryKey: "DICVariant") as? String ?? ""
    static let trial = !variant.isEmpty
    static let bundleID = Bundle.main.bundleIdentifier ?? "nl.zhaozhou.mompelaar"
    static let name = trial ? "Mompelaar " + variant : "Mompelaar"
    /// The key of the default shortcut, together with ⌃⌥⌘ (Shortcut.swift).
    static let standardKey = ["Proef": kVK_ANSI_F, "Nieuw": kVK_ANSI_N][variant] ?? kVK_ANSI_D
    /// Empty until there is a sponsor page; the button stays off until then (B29).
    static let sponsorPage: URL? = nil
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
}
