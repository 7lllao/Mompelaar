// --- Module Summary ---
// What: Write a transcript into the remembered field through Accessibility, or confirm a paste, by reading it back.
// Connects to: TargetField.swift, DeliveryPolicy.swift, Domain.swift and Delivery.swift.
// Phase: 11 — paste confirmation 2026-12-22 (phase 9 base 2026-12-07).
// Decisions: B21/B25; one write at the saved caret, bounded read-back, an untouched field falls back to typing.
import AppKit
import ApplicationServices

extension TargetField {
    /// Completes with .failure only when nothing was written and the field itself changed or vanished.
    func writeInBackground(_ transcript: String, completion: @escaping (Result<BackgroundOutcome, Error>) -> Void) {
        do {
            guard !insertionCancelled else { throw DictationFailure(L("Cancelled. Nothing was inserted.")) }
            guard isContentUnchanged() else {
                throw DictationFailure(L("The first field has changed or is no longer available. Your text is ready."))
            }
            let normalized = try TypingText.normalized(transcript)
            let plan = try InsertionPlan.make(saved: saved, current: saved, transcript: normalized)
            // A placeholder reported as field text hides the real content; the typed route handles that case.
            guard placeholder.isEmpty || saved.text != placeholder,
                  Self.settable(element, kAXSelectedTextAttribute),
                  Self.settable(element, kAXSelectedTextRangeAttribute) else {
                completion(.success(.unsupported)); return
            }
            var range = CFRange(location: saved.caret.location, length: 0)
            guard let caret = AXValueCreate(.cfRange, &range),
                  AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, caret) == .success else {
                completion(.success(.unsupported)); return
            }
            let written = AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, plan.insertion as CFString)
            confirmBackground(expected: plan.expected, acceptedByApp: written == .success, remaining: 20, completion: completion)
        } catch { completion(.failure(error)) }
    }
    /// True when the field now holds exactly the old text plus the transcript.
    func confirmPaste(of transcript: String, completion: @escaping (Bool) -> Void) {
        guard let normalized = try? TypingText.normalized(transcript),
              let plan = try? InsertionPlan.make(saved: saved, current: saved, transcript: normalized) else {
            completion(false); return
        }
        let expected = !placeholder.isEmpty && saved.text == placeholder ? normalized : plan.expected
        confirmBackground(expected: expected, acceptedByApp: true, remaining: 20) { result in
            if case .success(.delivered) = result { completion(true) } else { completion(false) }
        }
    }
    private func confirmBackground(expected: String, acceptedByApp: Bool, remaining: Int,
                                   completion: @escaping (Result<BackgroundOutcome, Error>) -> Void) {
        let outcome = DeliveryPolicy.backgroundOutcome(saved: saved.text, expected: expected,
                                                       readBack: try? FieldAccess.text(element))
        // A refused write that left the field untouched needs no settling time.
        let settled = outcome == .delivered || remaining <= 0 || (!acceptedByApp && outcome == .unsupported)
        guard settled else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
                confirmBackground(expected: expected, acceptedByApp: acceptedByApp, remaining: remaining - 1, completion: completion)
            }
            return
        }
        if outcome != .unsupported { attemptedWrite = true }
        completion(.success(outcome))
    }
    private static func settable(_ element: AXUIElement, _ attribute: String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success && settable.boolValue
    }
}
