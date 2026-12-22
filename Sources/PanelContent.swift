// --- Module Summary ---
// What: The dictation strip: stop, sound and time on one row; destination, language, copy and × when pointed at.
// Connects to: StripView.swift, FloatingPanel.swift, PanelStyle.swift, LevelMeter.swift and PanelProof.swift.
// Phase: 13 — small strip 2026-12-22 (phase 9 base 2026-12-07).
// Decisions: B19/B21/B27; a message stays until the user acts, so its footer with copy and × is always visible.
import AppKit

final class PanelContent: StripView, NSMenuDelegate {
    private enum Mode { case recording, busy, message }
    private static let longestText: CGFloat = 86   // six lines; the tooltip holds the full message
    let meter = LevelMeter()
    let languageMenu = NSPopUpButton(frame: .zero, pullsDown: true)
    let cancel = NSButton(title: "×", target: nil, action: nil)
    let copy = NSButton(title: "", target: nil, action: nil)
    private let time = NSTextField(labelWithString: "")
    private let status = NSTextField(wrappingLabelWithString: "")
    private let destination = NSTextField(labelWithString: AppIdentity.name)
    private var message = ""
    private var notice: String?
    private var recording = false
    private var working = false
    private var active = false
    private var escapeEnabled = false
    private var escapeAvailable = true
    private var pointed = false
    private var menuOpen = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        time.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        time.textColor = PanelStyle.cream; time.alignment = .right
        status.font = .systemFont(ofSize: 11); status.textColor = PanelStyle.cream
        status.maximumNumberOfLines = 6; status.cell?.truncatesLastVisibleLine = true
        destination.font = .systemFont(ofSize: 11); destination.textColor = PanelStyle.muted
        destination.lineBreakMode = .byTruncatingTail
        Self.footerButton(cancel); cancel.font = .systemFont(ofSize: 16, weight: .regular)
        Self.footerButton(copy); copy.isEnabled = false
        styleLanguageMenu(); relabel()
        for view in [meter, time, status, destination, languageMenu, copy, cancel] { addSubview(view) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        refresh()
    }
    required init?(coder: NSCoder) { nil }
    private func styleLanguageMenu() {
        languageMenu.isBordered = false; languageMenu.font = .systemFont(ofSize: 11)
        (languageMenu.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        languageMenu.appearance = NSAppearance(named: .darkAqua)
        languageMenu.menu?.delegate = self
    }
    /// Puts the fixed texts in the language of the app; the caller sets the chosen speech language again.
    func relabel() {
        showCopyIcon(confirmed: false)
        languageMenu.setAccessibilityLabel(L("Language for speech recognition"))
        languageMenu.removeAllItems()
        languageMenu.addItem(withTitle: "")   // a pull-down shows its first item: the short code
        for language in SpeechLanguage.choices {
            languageMenu.addItem(withTitle: language.menuTitle)
            languageMenu.lastItem?.representedObject = language.code
        }
    }
    func setLanguage(_ language: SpeechLanguage) {
        languageMenu.item(at: 0)?.title = language == .automatic ? "Auto" : language.code.uppercased()
        for item in languageMenu.itemArray { item.state = item.representedObject as? String == language.code ? .on : .off }
        languageMenu.toolTip = L("%@ · fixed or automatic per recording", language.name)
    }
    func render(message: String, button: String, active: Bool, enabled: Bool, recording: Bool, destination: String?) {
        if self.recording != recording { meter.reset(); notice = nil }
        if recording && !self.recording { time.stringValue = "0:00" }
        self.recording = recording; self.active = active; self.message = message
        working = active && !enabled
        if let destination = destination { self.destination.stringValue = "↳ " + destination }
        else if !active { self.destination.stringValue = AppIdentity.name }
        self.destination.toolTip = self.destination.stringValue
        action.symbol = recording ? .stop : (working ? .busy : .start)
        action.describe(button, hint: (recording ? L("Stop recording and insert the text") : button) + " (\(Shortcut.current.label))")
        cancel.setAccessibilityLabel(active ? L("Cancel") : L("Hide"))
        languageMenu.isEnabled = !active
        refresh()
    }
    func setCancellationState(_ enabled: Bool, available: Bool) {
        escapeEnabled = enabled; escapeAvailable = available
        refresh()
    }
    func setNotice(_ value: String?) { notice = value; refresh() }
    private func refresh() {
        let conflict = escapeEnabled && !escapeAvailable ? L("Escape is taken. Cancel with ×.") : nil
        let urgent = conflict ?? notice
        let mode: Mode = urgent != nil ? .message : recording ? .recording : working ? .busy : .message
        status.stringValue = urgent ?? message
        toolTip = mode == .recording ? nil : status.stringValue
        cancel.toolTip = active ? (escapeEnabled && escapeAvailable ? L("Cancel (Esc)") : L("Cancel")) : L("Hide")
        meter.setBusy(mode == .busy)
        if mode == .busy { time.stringValue = "…" }
        status.isHidden = mode != .message
        meter.isHidden = mode == .message; time.isHidden = mode == .message
        let footer = mode == .message || pointed
        for view in [destination, languageMenu, copy, cancel] { view.isHidden = !footer }
        arrange(body: mode == .message ? max(Self.row, textHeight + 15) : Self.row, footer: footer)
    }
    private var textWidth: CGFloat { Self.width - Self.textLeft - 9 }
    private var textHeight: CGFloat {
        let size = status.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: textWidth, height: 1000)) ?? .zero
        return min(Self.longestText, ceil(size.height))
    }
    override func layout() {
        super.layout()
        let width = bounds.width, row = bodyHeight
        time.frame = NSRect(x: width - 48, y: 10, width: 40, height: 16)
        meter.frame = NSRect(x: Self.stringLeft, y: 7, width: width - Self.stringLeft - 50, height: 21)
        status.frame = NSRect(x: Self.textLeft, y: 7, width: textWidth, height: textHeight)
        destination.frame = NSRect(x: 11, y: row + 6, width: width - 111, height: 15)
        languageMenu.frame = NSRect(x: width - 98, y: row + 2, width: 44, height: 22)
        copy.frame = NSRect(x: width - 54, y: row + 3, width: 22, height: 20)
        cancel.frame = NSRect(x: width - 30, y: row + 2, width: 22, height: 20)
    }
    func showCopyIcon(confirmed: Bool) {
        let label = confirmed ? L("Last transcript copied") : L("Copy the last transcript")
        copy.image = NSImage(systemSymbolName: confirmed ? "checkmark" : "doc.on.doc", accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
        copy.toolTip = label
        copy.setAccessibilityLabel(label)
    }
    func updateLevel(_ level: Float, seconds: TimeInterval) {
        meter.push(level)
        let total = Int(max(0, seconds))
        time.stringValue = String(format: "%d:%02d", total / 60, total % 60)
    }

    // The footer opens when the mouse is over the strip, and stays while its language menu is open.
    override func mouseEntered(with event: NSEvent) { setPointed(true) }
    override func mouseExited(with event: NSEvent) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.closeIfLeft() }
    }
    func menuWillOpen(_ menu: NSMenu) { menuOpen = true }
    func menuDidClose(_ menu: NSMenu) { menuOpen = false; closeIfLeft() }
    private func closeIfLeft() {
        guard !menuOpen, let window = window, !window.frame.contains(NSEvent.mouseLocation) else { return }
        setPointed(false)
    }
    func setPointed(_ value: Bool) {
        guard pointed != value else { return }
        pointed = value
        refresh()
    }
}
