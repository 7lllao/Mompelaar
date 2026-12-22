// --- Module Summary ---
// What: Show the introduction once, again on request from the settings, or only the help with the phone.
// Connects to: main.swift, IntroPages.swift, IntroPage.swift, SettingsModel.swift, PhoneSettings.swift and SettingsProof.swift.
// Phase: 15 — stays in reach during the questions of macOS 2026-12-22 (phase 14 base 2026-12-22).
// Decisions: B30/B32; closing it early keeps nothing and shows it again at the next start. While it is open the app is an
//            ordinary app with a Dock icon: a menu-bar app loses the focus to another app after every question of macOS.
import SwiftUI

final class IntroWindow: NSObject, NSWindowDelegate {
    private static let size = NSSize(width: 600, height: 580)
    let window: NSWindow
    var onClose: (() -> Void)?
    private let model: SettingsModel
    private let phone: PhoneSettings
    private var page = IntroPage.welcome
    private var guideOnly = false

    init(model: SettingsModel, phone: PhoneSettings) {
        self.model = model; self.phone = phone
        window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.delegate = self
        window.center()
    }
    func fill(from page: IntroPage, guideOnly: Bool = false) {
        self.page = page; self.guideOnly = guideOnly
        let pages = IntroPages(model: model, phone: phone, service: phone.service, page: page, guideOnly: guideOnly,
                               comeBack: { [weak self] in self?.comeBack() }) { [weak self] in
            if !guideOnly { self?.model.finishIntroduction() }
            self?.window.close()
        }
        window.contentView = NSHostingView(rootView: pages.frame(width: Self.size.width, height: Self.size.height).id(Interface.code))
    }
    /// After a change of language.
    func relabel() { fill(from: page, guideOnly: guideOnly) }
    func show(from page: IntroPage = .welcome, guideOnly: Bool = false) {
        fill(from: page, guideOnly: guideOnly)
        NSApp.setActivationPolicy(.regular)
        comeBack()
    }
    private func comeBack() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        onClose?()
    }
}
