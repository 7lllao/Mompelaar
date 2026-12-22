// --- Module Summary ---
// What: Render every state of the real strips with synthetic levels and texts, and check size, corner and meter reset.
// Connects to: FloatingPanel.swift, PanelContent.swift, PhoneNotice.swift and tests/test_extensions.py.
// Phase: 13 — small strip 2026-12-22 (phase 7 base 2026-11-11).
// Decisions: B17/B27; no real app documents, microphone samples or transcript screenshots.
import AppKit

enum PanelProof {
    static func save(_ panel: FloatingPanel, to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let picture = { (name: String) in try snapshot(panel.content, to: directory.appendingPathComponent(name + ".png")) }
        let height = { panel.window.frame.height }
        panel.setLanguage(.dutch); panel.setCopyAvailable(true)
        panel.render(message: "Klaar. Zet de cursor in een veld en activeer.", button: "Dicteren", active: false)
        panel.show()
        try picture("klaar")
        try require(height() > StripView.row + StripView.footer - 1, "Een melding toont haar knoppen niet.")

        panel.setEscapeEnabled(true, available: true)
        panel.render(message: "Opname.", button: "Stop en voeg in", active: true, recording: true, destination: "Teksteditor")
        for index in 0..<30 { panel.updateLevel(Float([0.2, 0.8, 0.4, 0.1, 0.6, 0.9][index % 6]), seconds: 12) }
        try picture("opname")
        try require(height() == StripView.row, "De strook is tijdens opnemen niet één regel hoog.")
        panel.content.setPointed(true)
        try picture("opname-aangewezen")
        try require(height() == StripView.row + StripView.footer, "Aanwijzen opent de tweede regel niet.")
        panel.content.setPointed(false)
        panel.setEscapeEnabled(true, available: false)
        try picture("escape-conflict")
        panel.setEscapeEnabled(true, available: true)

        panel.render(message: "Whisper verwerkt de opname lokaal…", button: "Even wachten…", active: true, enabled: false)
        try picture("herkennen")
        try require(height() == StripView.row && !panel.content.action.isEnabled, "Herkennen hoort één rustige regel te zijn.")
        panel.render(message: "Ga terug naar Teksteditor, zet de cursor op de plek en druk ⌃⌥⌘D.",
                     button: "Kies opnieuw een veld", active: true)
        try picture("melding")
        panel.render(message: String(repeating: "Een veel te lange melding blijft binnen de strook. ", count: 8), button: "Dicteren", active: false)
        try picture("melding-lang")
        try require(height() < 140 && panel.window.frame.width == StripView.width, "Een lange melding wordt te groot.")

        try languageMenu(panel)
        try meter(panel, picture: picture)
        try corner(panel)
        try phone(panel, directory: directory)
        panel.hide()
    }
    private static func languageMenu(_ panel: FloatingPanel) throws {
        var chosen: SpeechLanguage?
        panel.onLanguageChange = { chosen = $0 }
        let menu = panel.content.languageMenu
        menu.menu?.performActionForItem(at: menu.indexOfItem(withRepresentedObject: "en"))
        panel.onLanguageChange = nil
        try require(chosen?.code == "en", "Het taalmenu geeft de gekozen taal niet door.")
        panel.setLanguage(.automatic)
        try require(menu.title == "Auto", "Het taalmenu toont de korte naam niet.")
    }
    private static func meter(_ panel: FloatingPanel, picture: (String) throws -> Void) throws {
        let meter = panel.content.meter
        panel.render(message: "Nieuwe opname.", button: "Stop en voeg in", active: true, recording: true)
        try require(meter.isEmpty, "De vorige golf is niet gewist.")
        try picture("opname-leeg-na-herstart")
        for _ in 0..<24 { panel.updateLevel(0.5, seconds: 14) }
        for _ in 0..<8 { panel.updateLevel(0, seconds: 15) }
        try require(!meter.isEmpty, "Stilte wist eerdere golfbalken te vroeg.")
        for _ in 0..<48 { panel.updateLevel(0, seconds: 17) }
        try require(meter.isEmpty, "De golf loopt niet leeg tijdens stilte.")
    }
    private static func phone(_ panel: FloatingPanel, directory: URL) throws {
        let notice = PhoneNotice(below: panel.window)
        let states: [(String, PhoneNotice.State)] = [
            ("herkennen", .recognising), ("kort", .ready("Vergeet de kabels niet.")),
            ("lang", .ready(String(repeating: "Dit is een lange tekst van de telefoon. ", count: 12))),
            ("fout", .failed("Geen spraak herkend. De opname is bewaard."))]
        for (name, state) in states {
            notice.show(state, meta: "14:32 · 1:06", info: "Nederlands · 212 woorden", on: panel.window.screen)
            try snapshot(notice, to: directory.appendingPathComponent("telefoon-\(name).png"))
            try require(!notice.panel.frame.intersects(panel.window.frame), "De telefoonmelding ligt over de strook.")
            try require(notice.scrolls == (name == "lang"), "Alleen een lange tekst hoort een scrollbalk te hebben.")
            try require(notice.panel.frame.width == StripView.width && notice.panel.frame.height < 200, "De telefoonmelding wordt te groot.")
        }
        panel.render(message: String(repeating: "Lange melding. ", count: 12), button: "Dicteren", active: false)
        try require(!notice.panel.frame.intersects(panel.window.frame), "De telefoonmelding schuift niet mee.")
        notice.hide()
    }
    private static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw DictationFailure(message) }
    }
    private static func snapshot(_ view: NSView, to url: URL) throws {
        view.layoutSubtreeIfNeeded(); view.window?.displayIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw DictationFailure("Het native schermbewijs kon niet worden gemaakt.")
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw DictationFailure("Het native schermbewijs kon niet worden opgeslagen.")
        }
        try data.write(to: url)
    }
    private static func corner(_ panel: FloatingPanel) throws {
        guard let screen = panel.window.screen ?? NSScreen.main else { return }
        for pointed in [false, true] {
            panel.content.setPointed(pointed)
            let frame = panel.window.frame, visible = screen.visibleFrame
            try require(visible.maxX - frame.maxX == 12 && visible.maxY - frame.maxY == 12, "De strook blijft niet in haar hoek.")
        }
        panel.content.setPointed(false)
    }
}
