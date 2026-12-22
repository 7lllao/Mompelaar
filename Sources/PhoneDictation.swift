// --- Module Summary ---
// What: Twice per second look for a phone recording, recognise it from its first seconds on and show the notice when done;
//       Copy puts the text on the pasteboard and closes, × closes, a failure offers a retry.
// Connects to: PhoneInbox.swift, PhoneRecognition.swift, PhoneNotice.swift, SpeedLog.swift and Controller.swift (busy
//              state, language, latest transcript); created in main.swift.
// Phase: 12 — recognition during speech 2026-12-22 (phase 10 base 2026-12-16).
// Decisions: B23/B26/B45; waits while local dictation is busy; the newest result replaces an unread older one, which
//            stays in klaar/ for a day; the pasteboard is written only on the user's click (B06/B21).
import AppKit

final class PhoneDictation {
    private let inbox: PhoneInbox
    private let recognition: PhoneRecognition
    private let notice: PhoneNotice
    private let isBusy: () -> Bool
    private let language: () -> SpeechLanguage
    /// True once the text is safely on disk.
    private let adopt: (_ text: String, _ model: String?) -> Bool
    private let screen: () -> NSScreen?
    private var working: PhoneRecording?
    private var shown: PhoneRecording?
    private var shownText: String?
    private var parked: [PhoneRecording] = []   // failed or unmovable: not picked up again this session
    private var timer: Timer?
    private var speed = SpeedLog()

    init(inbox: PhoneInbox = PhoneInbox(), isBusy: @escaping () -> Bool, language: @escaping () -> SpeechLanguage,
         adopt: @escaping (_ text: String, _ model: String?) -> Bool, strip: NSWindow) {
        self.inbox = inbox; recognition = PhoneRecognition(inbox: inbox); self.isBusy = isBusy; self.language = language
        self.adopt = adopt; notice = PhoneNotice(below: strip)
        screen = { [weak strip] in strip?.screen ?? NSScreen.main }
        notice.onCopy = { [weak self] in self?.copyShown() }
        notice.onClose = { [weak self] in self?.closeShown() }
        notice.onRetry = { [weak self] in self?.retryShown() }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
        timer?.tolerance = 0.1
    }
    func shutdown() { recognition.shutdown() }

    private func poll() {
        guard !isBusy() else { return }
        recognition.follow(language: language())
        guard working == nil else { return }
        let next: PhoneRecording?
        do { next = try inbox.next(excluding: parked + [shown].compactMap { $0 }) }
        catch { NSLog("Telefooninbox is niet leesbaar; controleer runtime/telefoon."); return }
        guard let recording = next else { return }
        if let text = recording.storedText { present(recording, text: text) }   // recognised before a restart
        else { recognise(recording) }
    }
    private func recognise(_ recording: PhoneRecording) {
        working = recording
        if shown == nil { notice.show(.recognising, meta: meta(recording), info: language().name, on: screen()) }
        speed.stopped(after: recording.seconds)
        recognition.recognise(recording, language: language()) { [weak self] result in
            self?.recognised(recording, result)
        }
    }
    private func recognised(_ recording: PhoneRecording, _ result: Result<String, Error>) {
        working = nil
        switch result {
        case .success(let text):
            speed.transcribed(characters: text.count, live: recognition.startedEarly)
            speed.shownFromPhone()
            present(recording, text: text, model: recognition.usedModel)
        case .failure(let error):
            parked.append(recording)
            replaceShown(with: recording, text: nil)
            notice.show(.failed(error.localizedDescription + " " + L("The recording is kept.")), meta: meta(recording),
                        info: "runtime/telefoon/verwerken", on: screen())
        }
    }
    private func present(_ recording: PhoneRecording, text: String, model: String? = nil) {
        replaceShown(with: recording, text: text)
        let saved = adopt(text, model)
        let words = text.split(whereSeparator: \.isWhitespace).count
        notice.show(.ready(text), meta: meta(recording), info: language().name + " · " + L("%ld words", words), on: screen())
        guard saved else { return }
        do { try inbox.removeAudio(recording) }   // after the notice, which shows its length
        catch { parked.append(recording); NSLog("Telefoonopname kon niet worden gewist; ze blijft in verwerken/.") }
    }
    private func replaceShown(with recording: PhoneRecording, text: String?) {
        if let old = shown, old != recording { archive(old) }
        shown = recording; shownText = text
    }
    private func copyShown() {
        guard let text = shownText else { return }
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setString(text, forType: .string) else { NSLog("Klembord weigerde de telefoontekst."); return }
        dismissShown()
    }
    private func closeShown() { dismissShown() }
    private func dismissShown() {
        if let recording = shown {
            if shownText != nil { try? inbox.removeText(recording) }
            archive(recording)
        }
        shown = nil; shownText = nil
        if let current = working {
            notice.show(.recognising, meta: meta(current), info: language().name, on: screen())
        } else { notice.hide() }
    }
    private func retryShown() {
        guard let recording = shown else { return }
        parked.removeAll { $0 == recording }
        shown = nil; shownText = nil
        if working == nil { recognise(recording) }
        else if let current = working { notice.show(.recognising, meta: meta(current), info: language().name, on: screen()) }
    }
    /// Moves a handled recording to klaar/; if that fails it stays parked so it is not shown again this session.
    private func archive(_ recording: PhoneRecording) {
        parked.removeAll { $0 == recording }
        do { try inbox.finish(recording) }
        catch { parked.append(recording); NSLog("Telefoonopname kon niet naar klaar/; ze blijft in verwerken/.") }
    }
    private func meta(_ recording: PhoneRecording) -> String {
        let total = Int(recording.seconds.rounded())
        let length = String(format: "%d:%02d", total / 60, total % 60)
        return [recording.arrival, length].compactMap { $0 }.joined(separator: " · ")
    }
}
