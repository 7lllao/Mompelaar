// --- Module Summary ---
// What: Colours of the approved forest look, and the coral block that starts, stops, copies or retries.
// Connects to: StripView.swift, PanelContent.swift, PhoneNotice.swift and LevelMeter.swift.
// Phase: 13 — small strip 2026-12-22 (phase 6 base 2026-11-11).
// Decisions: B14/B27; native controls remain accessible and never activate the destination window.
import AppKit

enum PanelStyle {
    static let forest = NSColor(srgbRed: 0.125, green: 0.235, blue: 0.192, alpha: 1)
    static let rim = NSColor(srgbRed: 0.2, green: 0.33, blue: 0.26, alpha: 1)
    static let coral = NSColor(srgbRed: 1, green: 0.53, blue: 0.34, alpha: 1)
    static let lime = NSColor(srgbRed: 0.86, green: 0.94, blue: 0.58, alpha: 1)
    static let cream = NSColor(srgbRed: 0.94, green: 0.97, blue: 0.9, alpha: 1)
    static let muted = NSColor(srgbRed: 0.71, green: 0.8, blue: 0.73, alpha: 1)
    static let ink = NSColor(srgbRed: 0.17, green: 0.13, blue: 0.08, alpha: 1)
}
final class PanelAction: NSButton {
    enum Symbol { case start, stop, busy, copy, retry }
    var symbol = Symbol.start { didSet { isEnabled = symbol != .busy; needsDisplay = true } }

    init() {
        super.init(frame: .zero)
        title = ""; isBordered = false
    }
    required init?(coder: NSCoder) { nil }
    func describe(_ label: String, hint: String? = nil) {
        setAccessibilityLabel(label)
        toolTip = hint ?? label
    }
    override func draw(_ dirtyRect: NSRect) {
        PanelStyle.coral.setFill()
        bounds.fill()
        if isHighlighted { PanelStyle.ink.withAlphaComponent(0.18).setFill(); bounds.fill(using: .sourceOver) }
        PanelStyle.ink.setFill()
        let icon = NSRect(x: bounds.midX - 6, y: bounds.midY - 6, width: 12, height: 12)
        switch symbol {
        case .stop: NSBezierPath(roundedRect: icon, xRadius: 3, yRadius: 3).fill()
        case .start:
            let play = NSBezierPath()
            play.move(to: NSPoint(x: icon.minX + 1.5, y: icon.minY))
            play.line(to: NSPoint(x: icon.maxX, y: icon.midY))
            play.line(to: NSPoint(x: icon.minX + 1.5, y: icon.maxY)); play.close(); play.fill()
        case .busy:
            for x in [-6.0, 0, 6] { NSBezierPath(ovalIn: NSRect(x: bounds.midX + x - 2, y: bounds.midY - 2, width: 4, height: 4)).fill() }
        case .copy: drawSystemSymbol("doc.on.doc")
        case .retry: drawSystemSymbol("arrow.clockwise")
        }
    }
    private func drawSystemSymbol(_ name: String) {
        let style = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold).applying(.init(paletteColors: [PanelStyle.ink]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(style) else { return }
        image.draw(in: NSRect(x: bounds.midX - image.size.width / 2, y: bounds.midY - image.size.height / 2,
                              width: image.size.width, height: image.size.height))
    }
}
