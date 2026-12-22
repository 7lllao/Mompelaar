// --- Module Summary ---
// What: Draw the string between the cups: it swings with the voice, hangs straight in silence and carries a pulse while Whisper works.
// Connects to: PanelContent.swift, PhoneNotice.swift, LevelHistory.swift and WaveformDisplay.swift.
// Phase: 16 — string instead of bars 2026-12-22 (phase 5 base 2026-11-11).
// Decisions: B16/B27/B33; silence enters at the right while earlier sound keeps its own swing.
import AppKit

final class LevelMeter: NSView {
    private var history = LevelHistory()
    private var display = WaveformDisplay()
    private var previous = LevelHistory().levels
    private var sampledAt = Date()
    private var pushes = 0
    private var frameTimer: Timer?
    private var busy = false
    var isEmpty: Bool { history.levels.allSatisfy { $0 == 0 } && previous.allSatisfy { $0 == 0 } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.levelIndicator)
    }
    override func accessibilityLabel() -> String? { L("Microphone level") }
    required init?(coder: NSCoder) { nil }
    deinit { frameTimer?.invalidate() }
    func push(_ level: Float) {
        previous = history.levels
        history.push(display.push(level))
        sampledAt = Date(); pushes += 1
        animate()
        setAccessibilityValue("\(Int((history.levels.last ?? 0) * 100)) procent")
        needsDisplay = true
    }
    /// The wave says only that work continues; it never pretends to be sound.
    func setBusy(_ value: Bool) {
        guard busy != value else { return }
        reset()
        busy = value
        if busy, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { animate() }
    }
    private func animate() {
        guard frameTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.needsDisplay = true }
        frameTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    func reset() {
        busy = false
        frameTimer?.invalidate(); frameTimer = nil
        history.reset(); display.reset(); previous = history.levels; pushes = 0
        setAccessibilityValue("0 procent")
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        NSBezierPath(rect: bounds).addClip()
        let string = NSBezierPath()
        string.lineWidth = 1.8; string.lineCapStyle = .round; string.lineJoinStyle = .round
        let progress = frameTimer == nil ? 1 : min(1, max(0, Date().timeIntervalSince(sampledAt) / 0.05))
        let swing = Double(bounds.height) / 2 - 1.5
        let length = max(1, Int(bounds.width) - 1)   // leaves room for the round end on the right
        for point in 0...length {
            let place = Double(point) / Double(length)
            let offset = busy ? pulse(at: place) : vibration(at: place, progress: progress)
            // Both ends are tied down, like a real string between two cups.
            let tied = min(1, min(place, 1 - place) * 14)
            let next = NSPoint(x: bounds.minX + CGFloat(point), y: bounds.midY + CGFloat(offset * tied * swing))
            if point == 0 { string.move(to: next) } else { string.line(to: next) }
        }
        PanelStyle.lime.withAlphaComponent(0.88).setStroke()
        string.stroke()
    }
    /// The measured levels decide how far the string swings; the swing itself travels along with the sound.
    private func vibration(at place: Double, progress: Double) -> Double {
        let levels = [previous[0]] + history.levels
        let position = min(Double(levels.count - 1), place * Double(history.levels.count - 1) + progress)
        let index = min(levels.count - 2, Int(position)), part = position - Double(index)
        let level = Double(levels[index]) * (1 - part) + Double(levels[index + 1]) * part
        return level * sin((Double(pushes) + position) / 2.6 * 2 * .pi)
    }
    private func pulse(at place: Double) -> Double {
        let centre = frameTimer == nil ? 0.5
            : (Date().timeIntervalSinceReferenceDate * 0.7).truncatingRemainder(dividingBy: 1.4) - 0.2
        let distance = place - centre
        return 0.6 * exp(-distance * distance / 0.008) * sin(distance * 13 * 2 * .pi)
    }
}
