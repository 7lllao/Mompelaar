// --- Module Summary ---
// What: Start the menu-bar app: settings first, then the dictation strip, the phone inbox watcher and the menu.
// Connects to: Controller.swift, PhoneDictation.swift, PhoneService.swift, SettingsWindow.swift, AppMenu.swift and Interface.swift.
// Phase: 15 — own phone server 2026-12-22 (phase 10 base 2026-12-16).
// Decisions: B01/B02/B23/B29/B30/B31; no autostart or telemetry; no network port until someone switches the phone on.
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var controller: Controller?
    private var phone: PhoneDictation?
    private var phoneService: PhoneService?
    private var item: NSStatusItem?
    private var settings: SettingsWindow?
    private var intro: IntroWindow?
    private var cleaning: Timer?
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppFolder.prepare()
        KeptAudio.removeOld()
        cleaning = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in KeptAudio.removeOld() }
        let preferences = PreferenceStore()
        Interface.use(preferences.values.interface)
        Shortcut.current = preferences.values.shortcut ?? .standard
        WhisperRunner.chosenModel = preferences.values.model
        // Nothing is kept before the introduction has asked for it (B30).
        let history = History(folder: preferences.folder, keepDays: preferences.values.introduced ? preferences.values.keepDays : 0)
        let controller = Controller(preferences: preferences, history: history)
        self.controller = controller
        phone = PhoneDictation(isBusy: { controller.isBusy }, language: { controller.language },
                               adopt: { controller.adoptPhoneTranscript($0, model: $1) },
                               strip: controller.panel.window)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item?.button?.image = StatusIcon.image(recording: false)
        controller.onRecording = { [weak self] in self?.item?.button?.image = StatusIcon.image(recording: $0) }
        let service = PhoneService(store: preferences)
        phoneService = service
        buildSettings(SettingsModel(store: preferences, history: history), phone: PhoneSettings(store: preferences, service: service), controller: controller)
        buildMenus()
        if preferences.values.phoneOn { service.start() }
        if !preferences.values.introduced { intro?.show() }
    }
    private func buildSettings(_ model: SettingsModel, phone: PhoneSettings, controller: Controller) {
        let window = SettingsWindow(model: model, phone: phone)
        settings = window
        let introduction = IntroWindow(model: model, phone: phone)
        intro = introduction
        model.onIntroduction = { introduction.show() }
        phone.onGuide = { introduction.show(from: .link, guideOnly: true) }
        introduction.onClose = { [weak window] in if let open = window?.window, open.isVisible { NSApp.activate(ignoringOtherApps: true); open.makeKeyAndOrderFront(nil) } }
        model.onTrial = { controller.insertionTrial() }
        model.onSpeech = { controller.changeLanguage($0, reveal: false) }
        model.onPermissions = { controller.permissions() }
        model.onShortcut = { controller.hotkey.use($0) }
        model.onShortcutShown = { [weak self] in self?.buildMenus(); controller.relabel() }
        model.capture.onRest = { rest in
            guard rest else { return controller.hotkey.use(Shortcut.current) }
            guard !controller.isBusy else { return false }
            controller.hotkey.release()
            return true
        }
        model.onInterface = { [weak self] in
            self?.buildMenus(); controller.relabel()
            // The choice comes from a menu inside this window; replace its pages after that menu has closed.
            DispatchQueue.main.async { window.relabel(); introduction.relabel() }
        }
    }
    private func buildMenus() {
        let name = AppIdentity.name
        item?.menu = AppMenu.status([
            .init(title: name + " v" + AppIdentity.version),
            .init(title: L("Dictate / stop"), action: #selector(toggle), key: Shortcut.current.menuKey, modifiers: Shortcut.current.menuModifiers),
            .init(title: L("Copy last dictation"), action: #selector(copyLast), key: "c"),
            .init(title: L("Earlier dictations…"), action: #selector(openHistory), key: "y"),
            .line
        ] + AppMenu.sponsor(shown: Sponsor.shown, name: name, action: #selector(openAbout)) + [
            .init(title: L("Show dictation strip"), action: #selector(show)),
            .init(title: L("Pair phone…"), action: #selector(pairPhone)),
            .init(title: L("Settings…"), action: #selector(openSettings), key: ","),
            .init(title: L("Quit %@", name), action: #selector(quit), key: "q")
        ], target: self)
        NSApp.mainMenu = AppMenu.windowShortcuts()
    }
    func validateMenuItem(_ entry: NSMenuItem) -> Bool { entry.action != #selector(copyLast) || controller?.canCopy == true }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if intro?.window.isVisible == true { intro?.show() } else { controller?.show() }
        return true
    }
    @objc private func show() { controller?.show() }
    @objc private func toggle() { controller?.toggle() }
    @objc private func copyLast() { controller?.copyLatest() }
    @objc private func pairPhone() { settings?.show(.phone) }
    @objc private func openHistory() { settings?.show(.history) }
    @objc private func openSettings() { settings?.show(.general) }
    @objc private func openAbout() { settings?.show(.about) }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        phone?.shutdown()
        phoneService?.shutdown()
        guard let controller = controller else { return .terminateNow }
        controller.shutdown { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
let app = NSApplication.shared
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--ui-proof" {
    do {
        let folder = URL(fileURLWithPath: CommandLine.arguments[2])
        AppFolder.prepare()
        Interface.use("nl")
        try FloatingPanel().saveProof(to: folder)
        try SettingsProof.save(to: folder)
        print("Native schermbewijs en meterreset gecontroleerd.")
        exit(0)
    } catch { fputs("Native schermbewijs mislukt.\n", stderr); exit(1) }
}
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
