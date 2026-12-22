// --- Module Summary ---
// What: Draw the menu-bar icon: a paper cup on a string, orange with a trembling string while the app records.
// Connects to: main.swift, SettingsProof.swift and AppIdentity.swift.
// Phase: 16 — cup instead of strip 2026-12-22 (phase 14 base 2026-12-22).
// Decisions: B30/B33; no microphone, because macOS shows its own microphone in the menu bar during a recording.
import AppKit

enum StatusIcon {
    static func image(recording: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 23, height: 16), flipped: false) { _ in
            let line = NSColor.labelColor   // follows a light or dark menu bar
            let cup = cupShape()
            if AppIdentity.trial, !recording {
                // An open cup, so the trial build and the normal app can be told apart.
                line.setStroke(); cup.lineWidth = 1.2; cup.stroke()
            } else { (recording ? PanelStyle.coral : line).setFill(); cup.fill() }
            line.setStroke()
            let string = stringShape(trembling: recording)
            string.lineWidth = 1.4; string.lineCapStyle = .round; string.lineJoinStyle = .round
            string.stroke()
            return true
        }
        image.isTemplate = !recording
        image.accessibilityDescription = AppIdentity.name
        return image
    }
    /// Lies on its side with the opening to the left.
    private static func cupShape() -> NSBezierPath {
        let cup = NSBezierPath()
        cup.move(to: NSPoint(x: 1.6, y: 14))
        cup.line(to: NSPoint(x: 11, y: 12))
        cup.curve(to: NSPoint(x: 12.3, y: 10.5), controlPoint1: NSPoint(x: 11.9, y: 11.8), controlPoint2: NSPoint(x: 12.3, y: 11.3))
        cup.line(to: NSPoint(x: 12.3, y: 5.5))
        cup.curve(to: NSPoint(x: 11, y: 4), controlPoint1: NSPoint(x: 12.3, y: 4.7), controlPoint2: NSPoint(x: 11.9, y: 4.2))
        cup.line(to: NSPoint(x: 1.6, y: 2)); cup.close()
        return cup
    }
    private static func stringShape(trembling: Bool) -> NSBezierPath {
        let string = NSBezierPath(), steps = 40
        for step in 0...steps {
            let part = Double(step) / Double(steps)
            let offset = trembling ? 3.4 * sin(.pi * part) * sin(4 * .pi * part) : 0.4 - 10 * part * (1 - part)
            let next = NSPoint(x: 12.6 + 9.4 * part, y: 8 + offset)
            if step == 0 { string.move(to: next) } else { string.line(to: next) }
        }
        return string
    }
}
