// --- Module Summary ---
// What: Render the introduction, the settings window and the menu-bar icon in each app language, with invented texts.
// Connects to: main.swift (--ui-proof), IntroWindow.swift, SettingsWindow.swift, StatusIcon.swift and tests/test_extensions.py.
// Phase: 15 — phone pages and steady sizes 2026-12-22 (phase 14 base 2026-12-22).
// Decisions: B29/B30/B32; uses its own temporary files, never the real settings or dictations.
import AppKit
import SwiftUI

enum SettingsProof {
    static func save(to directory: URL) throws {
        let store = PreferenceStore(url: directory.appendingPathComponent("proof-settings.json"))
        let history = History(ownFolder: directory.appendingPathComponent("proof"), keepDays: 30)
        let examples = ["Bel morgen de drukkerij over de proefdruk.", "Neem de lange kabel en twee statieven mee.",
                        "De opening is om acht uur, de opbouw begint om drie uur. Vraag of de zaal eerder open kan."]
        for (index, text) in examples.enumerated() {
            history.add(text, from: index == 1 ? .phone : .mac, model: "ggml-large-v3.bin", at: Date(timeIntervalSinceNow: Double(index - 3) * 5000))
        }
        let model = SettingsModel(store: store, history: history)
        let paired = PhoneService.State.on(port: 17795, address: "https://mijn-mac.voorbeeld.ts.net")
        let settings = SettingsWindow(model: model, phone: phone(store, .off)), intro = IntroWindow(model: model, phone: phone(store, .off))
        let guide = IntroWindow(model: model, phone: phone(store, paired))
        var sizes: Set<[String]> = []
        for code in Interface.available {
            Interface.use(code)
            settings.relabel()
            sizes.insert(steadySizes())
            for page in SettingsWindow.Page.allCases {
                settings.select(page)
                try snapshot(settings.window, to: directory.appendingPathComponent("instellingen-\(page)-\(code).png"))
            }
            for page in IntroPage.allCases {
                let window = page == .pair ? guide : intro
                window.fill(from: page)
                try snapshot(window.window, to: directory.appendingPathComponent("welkom-\(page)-\(code).png"))
            }
            let help = NSWindow(contentViewController: NSHostingController(rootView: PhoneHelp().frame(width: 380).padding(18)))
            help.isReleasedWhenClosed = false
            try snapshot(help, to: directory.appendingPathComponent("hulp-telefoon-\(code).png"))
            help.orderOut(nil)
        }
        guard sizes.count == 1 else { throw DictationFailure("Buttons or texts change size with the language.") }
        settings.window.orderOut(nil); intro.window.orderOut(nil); guide.window.orderOut(nil)
        Interface.use("nl")
        try store.change { $0.phoneOn = true }
        let states: [(String, PhoneService.State)] = [("aan", paired),
                                                      ("probleem", .problem(L("Tailscale is not installed on this Mac."), link: Tailscale.download))]
        for (name, state) in states {
            let window = SettingsWindow(model: model, phone: phone(store, state))
            window.select(.phone)
            try snapshot(window.window, to: directory.appendingPathComponent("instellingen-phone-\(name)-nl.png"))
            window.window.orderOut(nil)
        }
        for recording in [false, true] { try icon(recording, to: directory) }
    }
    /// The room of buttons and texts in the current language; it has to be the same in every language (B32).
    private static func steadySizes() -> [String] {
        let buttons = IntroPages.primary.map { NSHostingView(rootView: Button(steady: $0, among: IntroPages.primary) {}).fittingSize }
            + [NSHostingView(rootView: Button(steady: "Back") {}).fittingSize, NSHostingView(rootView: Button(steady: "Skip") {}).fittingSize]
        let text = Steady("Dictate in every app, with Whisper on your own Mac. Your voice and your text never go to a cloud service.")
        return (buttons + [NSHostingView(rootView: text.frame(width: 300)).fittingSize]).map(NSStringFromSize)
    }
    /// Shows a state without starting a server; the key is invented.
    private static func phone(_ store: PreferenceStore, _ state: PhoneService.State) -> PhoneSettings {
        let key = { "abcd-efgh-jkmn-pqrs-tuvw" }
        let settings = PhoneSettings(store: store, service: PhoneService(store: store, key: key, tailscale: { nil }, state: state), key: key)
        if case .on = state { settings.showKey() }
        return settings
    }
    private static func snapshot(_ window: NSWindow, to file: URL) throws {
        window.orderFront(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))   // SwiftUI lays out in the run loop
        guard let view = window.contentView?.superview, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw DictationFailure("No image of the window.")
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: file)
    }
    private static func icon(_ recording: Bool, to directory: URL) throws {
        let icon = StatusIcon.image(recording: recording), scale = 8
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(icon.size.width) * scale, pixelsHigh: Int(icon.size.height) * scale,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: NSRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh))
        NSGraphicsContext.restoreGraphicsState()
        try bitmap.representation(using: .png, properties: [:])?
            .write(to: directory.appendingPathComponent(recording ? "icoon-opname.png" : "icoon.png"))
    }
}
