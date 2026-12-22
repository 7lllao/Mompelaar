// --- Module Summary ---
// What: Show the shortcut in the settings and record a new one from the keyboard.
// Connects to: SettingsTabs.swift (General), SettingsModel.swift (checks and stores the choice) and HotKey.swift.
// Phase: 16 — implementation 2026-12-22.
// Decisions: B32/B34; the dictation shortcut rests while recording, and always returns when the window loses the keyboard.
import AppKit
import SwiftUI

final class ShortcutCapture: ObservableObject {
    @Published private(set) var isActive = false
    /// Asks the controller to let go of the shortcut or take it back; it refuses while a dictation is underway.
    var onRest: ((Bool) -> Bool)?
    var onPressed: ((Shortcut) -> Void)?
    private var monitor: Any?
    private var observer: NSObjectProtocol?

    /// False when a dictation is underway.
    func start() -> Bool {
        guard !isActive else { return true }
        guard onRest?(true) != false else { return false }
        isActive = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            let pressed = Shortcut(pressed: event)
            if !event.isARepeat { self.stop(); if Int(event.keyCode) != Self.escape { self.onPressed?(pressed) } }
            return nil
        }
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in self?.stop() }
        return true
    }
    func stop() {
        guard isActive else { return }
        isActive = false
        if let monitor = monitor { NSEvent.removeMonitor(monitor) }
        if let observer = observer { NotificationCenter.default.removeObserver(observer) }
        monitor = nil; observer = nil
        _ = onRest?(false)
    }
    private static let escape = 53   // kVK_Escape
}
struct ShortcutRow: View {
    private static let keys = ["Change…", "Cancel"]
    @ObservedObject var model: SettingsModel
    @ObservedObject var capture: ShortcutCapture

    var body: some View {
        LabeledContent(L("Start and stop")) {
            HStack {
                ZStack(alignment: .trailing) {
                    Steady("Press the new keys…").opacity(capture.isActive ? 1 : 0).accessibilityHidden(!capture.isActive)
                    Text(model.shortcut.label).opacity(capture.isActive ? 0 : 1).accessibilityHidden(capture.isActive)
                }
                Button(steady: capture.isActive ? Self.keys[1] : Self.keys[0], among: Self.keys) { capture.isActive ? capture.stop() : model.recordShortcut() }
                Button(steady: "Default") { model.setShortcut(.standard) }
                    .disabled(model.shortcut == .standard || capture.isActive)
            }
        }.onDisappear { capture.stop() }
    }
}
