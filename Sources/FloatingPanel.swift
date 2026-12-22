// --- Module Summary ---
// What: Anchor the small nonactivating dictation strip to the top right corner of the chosen screen.
// Connects to: Controller.swift, PanelContent.swift, PanelProof.swift and SpeechLanguage.swift.
// Phase: 13 — small strip 2026-12-22 (phase 9 base 2026-12-07).
// Decisions: B12/B19/B21/B27; hidden startup, passive focus, fixed corner while the height follows the content.
import AppKit

private final class PassivePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
final class FloatingPanel {
    let window: NSPanel
    let content = PanelContent(frame: .zero)
    var onAction: (() -> Void)?
    var onCancel: (() -> Void)?
    var onCopy: (() -> Void)?
    var onLanguageChange: ((SpeechLanguage) -> Void)?
    private var interactionScreen: NSScreen?

    init() {
        window = PassivePanel(contentRect: NSRect(x: 0, y: 0, width: StripView.width, height: StripView.row),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isFloatingPanel = true; window.hidesOnDeactivate = false; window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = true
        window.contentView = content
        content.onResize = { [weak self] in self?.resize() }
        content.action.target = self; content.action.action = #selector(pressed)
        content.cancel.target = self; content.cancel.action = #selector(cancelled)
        content.copy.target = self; content.copy.action = #selector(copied)
        content.languageMenu.target = self; content.languageMenu.action = #selector(languageChanged)
    }
    func setLanguage(_ language: SpeechLanguage) { content.setLanguage(language) }
    func relabel(_ language: SpeechLanguage) { content.relabel(); content.setLanguage(language) }
    func render(message: String, button: String, active: Bool, enabled: Bool = true,
                recording: Bool = false, destination: String? = nil) {
        content.render(message: message, button: button, active: active, enabled: enabled,
                       recording: recording, destination: destination)
        writeStatus(message, recording: recording)
    }
    func setEscapeEnabled(_ enabled: Bool, available: Bool) { content.setCancellationState(enabled, available: available) }
    func setCopyAvailable(_ available: Bool) { content.copy.isEnabled = available }
    func confirmCopy() {
        content.showCopyIcon(confirmed: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.content.showCopyIcon(confirmed: false) }
    }
    func setNotice(_ notice: String?) { content.setNotice(notice) }
    func updateLevel(_ level: Float, seconds: TimeInterval) { content.updateLevel(level, seconds: seconds) }
    private func writeStatus(_ message: String, recording: Bool) {
        let metadata = ["status": message, "opname": recording ? "ja" : "nee"]
        if let data = try? JSONSerialization.data(withJSONObject: metadata) {
            do { try data.write(to: AppFolder.dictations.appendingPathComponent("status.json"), options: .atomic) }
            catch { NSLog("Statusbestand kon niet worden bijgewerkt.") }
        }
    }
    func beginInteraction() {
        let mouse = NSEvent.mouseLocation
        interactionScreen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
    }
    private func resize() {
        window.setContentSize(NSSize(width: StripView.width, height: content.preferredHeight))
        content.needsLayout = true; content.layoutSubtreeIfNeeded()
        position()
    }
    private func position() {
        guard let display = interactionScreen ?? NSScreen.main else { return }
        let frame = display.visibleFrame
        window.setFrameOrigin(NSPoint(x: frame.maxX - window.frame.width - 12, y: frame.maxY - window.frame.height - 12))
    }
    func show(on screen: NSScreen? = nil) {
        if let screen = screen { interactionScreen = screen }
        if interactionScreen == nil { beginInteraction() }
        resize(); window.orderFrontRegardless()
    }
    func hide() { window.orderOut(nil); content.setPointed(false) }
    func saveProof(to directory: URL) throws { try PanelProof.save(self, to: directory) }
    @objc private func pressed() { onAction?() }
    @objc private func cancelled() { onCancel?() }
    @objc private func copied() { onCopy?() }
    @objc private func languageChanged() {
        guard let code = content.languageMenu.selectedItem?.representedObject as? String,
              let language = SpeechLanguage(code: code) else { return }
        onLanguageChange?(language)
    }
}
