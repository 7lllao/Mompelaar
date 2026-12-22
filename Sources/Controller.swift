// --- Module Summary ---
// What: Coordinate target selection, audio, local transcription and guarded insertion.
// Connects to: Delivery, AudioCapture, Recognition, LatestTranscript, History, Preferences, FloatingPanel, HotKey, PhoneDictation and SpeedLog.
// Phase: 14 — settings and history 2026-12-22 (phase 11 base 2026-12-22).
// Decisions: B06–B13, B21, B23, B25; cancelled targets never receive a late result; every transcript stays copyable.
import AppKit
import AVFoundation
import ApplicationServices

final class Controller {
    let panel = FloatingPanel()
    private let audio = AudioCapture()
    private let whisper = Recognition()
    let hotkey = HotKey()
    private let preferences: PreferenceStore
    private let history: History
    private var selectedLanguage = SpeechLanguage.automatic
    private var recordingLanguage = SpeechLanguage.automatic
    private var languageError: String?
    private var phase: DictationPhase = .idle {
        didSet {
            let enabled = phase.canCancelWithEscape
            panel.setEscapeEnabled(enabled, available: hotkey.setCancellationEnabled(enabled))
            onRecording?(phase == .recording)
        }
    }
    var onRecording: ((Bool) -> Void)?
    var canCopy: Bool { latest.text != nil }
    private var target: Destination?
    private let delivery = Delivery()
    private let latest = LatestTranscript()
    private var files: SessionFiles?
    private let recovery = RecoveryFiles()
    private var pendingText: String?
    private var generation = 0
    private var speed = SpeedLog()
    private var heardLevel = false
    private var armedAt = Date()
    private var timer: Timer?
    private var clickMonitor: Any?

    init(preferences: PreferenceStore, history: History) {
        self.preferences = preferences; self.history = history
        selectedLanguage = preferences.language; languageError = preferences.failure
        panel.setLanguage(selectedLanguage)
        panel.onLanguageChange = { [weak self] language in self?.changeLanguage(language) }
        panel.onAction = { [weak self] in self?.toggle() }
        panel.onCancel = { [weak self] in self?.cancel() }
        panel.onCopy = { [weak self] in self?.copyLatest() }
        panel.setCopyAvailable(latest.text != nil)
        hotkey.action = { [weak self] in self?.toggle() }
        hotkey.cancel = { [weak self] in self?.cancel() }
        audio.failed = { [weak self] in self?.captureFailed(L("The microphone recording was interrupted.") + " " + L("The recording is kept in the folder of this app.")) }
        let registered = hotkey.use(Shortcut.current)
        idle(languageError ?? (registered ? L("Ready. Put the cursor in a field and activate.") :
             L("%@ is already taken. Choose other keys under Settings → General.", Shortcut.current.label)), reveal: languageError != nil || !registered)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            guard let self = self, self.phase == .armed else { return }
            let run = self.generation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                if self.generation == run, self.phase == .armed { self.chooseTarget() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
    }
    func toggle() {
        switch phase {
        case .idle, .pending: arm()
        case .armed:
            if let field = try? Destination.focused() { chooseTarget(field) }
            else { cancel() }
        case .recording: stop()
        case .processing, .inserting: panel.show()
        }
    }
    /// Phone recordings wait while local dictation is underway (B23).
    var isBusy: Bool { phase != .idle && phase != .pending }
    var language: SpeechLanguage { selectedLanguage }
    func adoptPhoneTranscript(_ text: String, model: String?) { remember(text, from: .phone, model: model) }
    func relabel() { panel.relabel(selectedLanguage) }
    private func remember(_ text: String, from source: Dictation.Source, model: String?) {
        latest.save(text); history.add(text, from: source, model: model)
        panel.setCopyAvailable(true)
    }
    func permissions() {
        guard phase == .idle || phase == .pending else { panel.show(); return }
        TargetField.promptForAccess()
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
        PasteInput.requestAccess()
        panel.render(message: L("Allow microphone, accessibility and pasting in System Settings. Then activate again."),
                     button: L("Dictate"), active: false)
        panel.show()
    }
    func changeLanguage(_ language: SpeechLanguage, reveal: Bool = true) {
        guard phase == .idle || phase == .pending else { return }
        do {
            try preferences.change { $0.speech = language.code }
            selectedLanguage = language
            languageError = nil
            panel.setLanguage(language)
            idle(L("Language: %@. Activate and choose a text field.", language.name), reveal: reveal)
        } catch {
            languageError = error.localizedDescription
            panel.setLanguage(selectedLanguage)
            idle(error.localizedDescription)
        }
    }
    private func arm() {
        panel.beginInteraction()
        panel.show()
        if let languageError = languageError { idle(languageError); return }
        guard AXIsProcessTrusted() else {
            TargetField.promptForAccess()
            idle(L("Allow %@ under Privacy & Security → Accessibility.", AppIdentity.name))
            panel.show(); return
        }
        if pendingText == nil {
            guard !whisper.isRunning else { idle(L("Whisper is finishing the previous recording. Try again in a moment.")); return }
            do { try whisper.validate() } catch { idle(error.localizedDescription); panel.show(); return }
        }
        let candidate = try? Destination.focused()
        generation += 1
        phase = .armed; armedAt = Date()
        let run = generation
        if pendingText != nil { activateTarget(candidate); return }
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
            DispatchQueue.main.async {
                guard let self = self, self.generation == run else { return }
                guard allowed else {
                    self.idle(L("Allow the microphone under Privacy & Security → Microphone."))
                    self.panel.show(); return
                }
                self.activateTarget(candidate)
            }
        }
    }
    private func activateTarget(_ candidate: Destination?) {
        if let candidate = candidate, candidate.isReady() { chooseTarget(candidate) }
        else { waitForTarget() }
    }
    private func waitForTarget() {
        phase = .armed
        armedAt = Date()
        panel.render(message: L("Choose a text field. The microphone is still off."),
                     button: L("Waiting for a field…"), active: true)
        panel.show()
    }
    private func chooseTarget(_ preferred: Destination? = nil) {
        phase = .armed
        armedAt = Date()
        do {
            let field = try preferred ?? Destination.focused()
            guard field.isReady() else { throw DictationFailure(L("The chosen field changed. Click in a text field again.")) }
            target = field
            if let text = pendingText { place(text); return }
            let session = try SessionFiles()
            files = session
            recordingLanguage = selectedLanguage
            try audio.start(at: session.audio)
            try prepareWhisper(session)
            heardLevel = false
            phase = .recording
            panel.render(message: L(field.isBlind ? "Blind input: %@" : "Recording for %@", field.applicationName),
                         button: L("Stop and insert"), active: true, recording: true, destination: field.applicationName)
            panel.show()
        } catch {
            audio.stop()
            files?.discard(); files = nil
            panel.render(message: error.localizedDescription, button: L("Waiting for a field…"), active: true)
        }
    }
    private func stop() {
        guard phase == .recording, files != nil else { return }
        let duration = audio.duration
        audio.stop()
        guard duration >= 0.3, heardLevel else {
            cancel(message: L("No clear speech heard. Try again closer to the microphone."), reveal: true)
            return
        }
        speed.stopped(after: duration)
        phase = .processing
        panel.render(message: L("Whisper is processing the recording on this Mac…"),
                     button: L("One moment…"), active: true, enabled: false)
        do {
            try whisper.finish()
        } catch { captureFailed(error.localizedDescription + " " + L("The recording is kept in the folder of this app.")) }
    }
    private func prepareWhisper(_ session: SessionFiles) throws {
        let run = generation
        try whisper.start(audio: session.audio, output: session.output, language: recordingLanguage) { [weak self] result in
            guard let self = self else { _ = session.clean(); return }
            self.transcribed(result, session: session, run: run)
        }
    }
    private func captureFailed(_ message: String) {
        generation += 1; audio.stop(); files?.retainForRecovery(); whisper.cancel()
        files = nil; pendingText = nil; target = nil
        idle(message)
    }
    private func transcribed(_ result: Result<String, Error>, session: SessionFiles, run: Int) {
        guard generation == run else { session.discard(); return }
        audio.stop()
        if case .failure = result { session.retainForRecovery() }
        files = nil
        switch result {
        case .success(let text):
            guard phase == .processing else {
                target = nil
                idle(L("Whisper stopped before the recording was done. Activate again."))
                return
            }
            panel.setNotice(nil)
            speed.transcribed(characters: text.count, live: whisper.live)
            remember(text, from: .mac, model: whisper.usedModel)
            recovery.hold(session)
            pendingText = text
            place(text)
        case .failure(let error):
            target = nil
            idle(error.localizedDescription + " " + L("The recording is kept in the folder of this app."))
        }
    }
    private func place(_ text: String) {
        guard let destination = target else { hold(L("Choose a field again.")); return }
        phase = .inserting
        delivery.deliver(text, to: destination, progress: { [weak self] message in
            self?.panel.render(message: message, button: L("One moment…"), active: true, enabled: false)
        }, completion: { [weak self] result in self?.finishDelivery(result) })
    }
    private func finishDelivery(_ result: DeliveryResult) {
        speed.delivered(result, route: delivery.route)
        switch result {
        case .delivered(let message):
            let cleaned = recovery.delivered()
            pendingText = nil; target = nil
            idle(cleaned ? message : message + " " + L("Temporary files are still in the folder of this app."), reveal: !cleaned)
        case .held(let message): hold(message)
        case .uncertain(let message):
            recovery.keep()
            pendingText = nil; target = nil
            idle(message + " " + L("You can copy the full text with the copy button."))
        }
    }
    func copyLatest() { if latest.copyToPasteboard() { panel.confirmCopy() } }
    private func hold(_ message: String) {
        phase = .pending
        target = nil
        panel.render(message: message, button: L("Choose a field again"), active: true)
        panel.show()
    }
    func cancel(message: String = L("Cancelled. Nothing was inserted."), reveal: Bool = false) {
        let mayHaveTyped = phase == .inserting && delivery.attemptedWrite
        generation += 1
        delivery.cancel()
        audio.stop()
        if whisper.isRunning { whisper.cancel() }
        else { files?.discard() }
        files = nil
        if mayHaveTyped { recovery.keep() } else { recovery.cancel() }
        pendingText = nil; target = nil
        idle(mayHaveTyped ? L("Input stopped. Check any text that was already typed.") : message,
             reveal: reveal || mayHaveTyped)
    }
    func insertionTrial() {
        guard phase == .idle else { panel.show(); return }
        pendingText = L("This is a local insertion test.")
        arm()
    }
    func show() {
        if phase == .idle || phase == .pending { panel.beginInteraction() }
        panel.show()
    }
    func shutdown(_ completion: @escaping () -> Void) {
        recovery.keep()
        cancel()
        guard whisper.isRunning else { DispatchQueue.main.async(execute: completion); return }
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [self] timer in
            if !whisper.isRunning { timer.invalidate(); completion() }
        }
    }
    private func idle(_ message: String, reveal: Bool = true) {
        phase = pendingText == nil ? .idle : .pending
        if pendingText == nil { panel.setNotice(nil) }
        panel.render(message: message, button: pendingText == nil ? L("Dictate") : L("Choose a field again"),
                     active: pendingText != nil)
        if reveal { panel.show() } else { panel.hide() }
    }
    private func tick() {
        if phase == .recording {
            let level = audio.level
            heardLevel = heardLevel || level > 0.15
            panel.updateLevel(level, seconds: audio.duration)
        }
        if phase == .armed, Date().timeIntervalSince(armedAt) > 45 {
            cancel(message: L("No field chosen. Activate again when you want to dictate."))
        }
    }
}
