// --- Module Summary ---
// What: Carry each choice in the settings window to the part of the app it belongs to, and store it at once.
// Connects to: SettingsTabs.swift, HistoryTab.swift, IntroPages.swift, Preferences.swift, History.swift, ModelDownload.swift,
//              ModelAddition.swift, ShortcutRow.swift, WhisperRunner.swift and main.swift.
// Phase: 16 — own shortcut and model 2026-12-22 (phase 14 base 2026-12-22).
// Decisions: B29/B30/B34; a choice that cannot be stored is shown as a problem and not applied.
import AppKit

final class SettingsModel: ObservableObject {
    @Published private(set) var values: Preferences
    @Published private(set) var dictations: [Dictation]
    @Published private(set) var models: [WhisperModel] = []
    @Published private(set) var problem: String?
    @Published private(set) var shortcut = Shortcut.current
    let history: History
    let download = ModelDownload()
    let addition = ModelAddition()
    let capture = ShortcutCapture()
    /// Binary gigabytes, because that is how a Mac with "16 GB" is sold.
    static let macMemory = String(format: "%.0f GB", Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824)
    private let store: PreferenceStore
    /// Asks the controller, which refuses while a dictation is underway.
    var onSpeech: ((SpeechLanguage) -> Void)?
    var onInterface: (() -> Void)?
    /// Takes the shortcut for this app; false when another app holds on to it.
    var onShortcut: ((Shortcut) -> Bool)?
    /// Every place that shows the shortcut.
    var onShortcutShown: (() -> Void)?
    var onPermissions: (() -> Void)?
    var onTrial: (() -> Void)?
    var onIntroduction: (() -> Void)?

    init(store: PreferenceStore, history: History) {
        self.store = store; self.history = history
        values = store.values; dictations = history.entries
        history.changed = { [weak self] in self.map { $0.dictations = $0.history.entries } }
        download.onInstalled = { [weak self] in self?.setModel($0) }
        addition.onInstalled = { [weak self] in self?.setModel($0) }
        capture.onPressed = { [weak self] in self?.setShortcut($0) }
        refresh()
    }
    func refresh() {
        values = store.values; problem = store.failure
        dictations = history.entries; models = WhisperModel.installed()
    }
    func setSpeech(_ code: String) {
        if let language = SpeechLanguage(code: code) { onSpeech?(language) }
        refresh()
        if values.speech != code { problem = L("The language can be changed after this dictation.") }
    }
    func setInterface(_ code: String) {
        change({ $0.interface = code }) { Interface.use(code); onInterface?() }
    }
    func setModel(_ file: String) { change({ $0.model = file }) { WhisperRunner.chosenModel = file } }
    func recordShortcut() {
        problem = capture.start() ? nil : L("The shortcut can be changed after this dictation.")
    }
    func setShortcut(_ chosen: Shortcut) {
        guard chosen.isUsable else { problem = L("Use at least two of ⌃ ⌥ ⇧ ⌘ with another key, or a function key."); return }
        guard !chosen.isUsedByMacOS else { problem = L("macOS already uses %@. Choose other keys.", chosen.label); return }
        guard onShortcut?(chosen) != false else { problem = L("Another app holds on to %@. Choose other keys.", chosen.label); return }
        let before = Shortcut.current
        Shortcut.current = chosen
        change({ $0.shortcut = chosen == .standard ? nil : chosen }) {}
        if store.values.shortcut ?? .standard != chosen { Shortcut.current = before; _ = onShortcut?(before) }   // could not be stored
        shortcut = Shortcut.current
        onShortcutShown?()
    }
    func finishIntroduction() { change({ $0.introduced = true }) { history.keep(days: store.values.keepDays) } }
    func setKeepDays(_ days: Int) { change({ $0.keepDays = days }) { history.keep(days: days) } }
    /// "~/Documents/Dictations" reads better than a full path; the full path is in the tooltip.
    var folderName: String { (history.folder.path as NSString).abbreviatingWithTildeInPath }
    func showFolder() { NSWorkspace.shared.open(history.folder) }
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.canCreateDirectories = true
        panel.prompt = L("Keep here")
        panel.message = L("Choose the folder for your dictations. What you have now moves along.")
        if panel.runModal() == .OK, let folder = panel.url { setFolder(folder) }
    }
    func setFolder(_ folder: URL) {
        let before = store.folder
        do { try history.move(to: folder) } catch { problem = error.localizedDescription; return }
        change({ $0.folder = folder.path }) {}
        if store.folder != folder { try? history.move(to: before) }
    }
    private func change(_ edit: (inout Preferences) -> Void, then apply: () -> Void) {
        do { try store.change(edit); apply(); refresh() } catch { refresh(); problem = error.localizedDescription }
    }
    func copy(_ dictation: Dictation) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(dictation.text, forType: .string)
    }
}
