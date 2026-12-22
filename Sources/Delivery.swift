// --- Module Summary ---
// What: Deliver one transcript to its remembered destination: background write, else return and paste, or blind input.
// Connects to: Controller.swift, TargetField.swift, BackgroundWrite.swift, BlindTarget.swift and PasteInput.swift.
// Phase: 11 — paste first 2026-12-22 (phase 9 base 2026-12-07).
// Decisions: B21/B25 refine B06/B13; typing remains for terminals, apps that ignore a paste and missing permission.
import Foundation

enum Destination {
    case field(TargetField)
    case blind(BlindTarget)

    var applicationName: String {
        switch self {
        case .field(let field): return field.applicationName
        case .blind(let blind): return blind.applicationName
        }
    }
    var isBlind: Bool { if case .blind = self { return true }; return false }
    /// A verifiable field always wins; blind is only offered when the app hides its field.
    static func focused() throws -> Destination {
        do { return .field(try TargetField.focused()) }
        catch {
            if let blind = BlindTarget.focused() { return .blind(blind) }
            throw error
        }
    }
    func isReady() -> Bool {
        switch self {
        case .field(let field): return field.isUnchanged()
        case .blind(let blind): return blind.isInFront()
        }
    }
}
enum DeliveryResult {
    case delivered(String)
    case held(String)
    case uncertain(String)
}
final class Delivery {
    private var destination: Destination?
    private var generation = 0
    private(set) var route = "typen"

    var attemptedWrite: Bool {
        switch destination {
        case .field(let field)?: return field.attemptedWrite
        case .blind(let blind)?: return blind.attemptedWrite
        case nil: return false
        }
    }
    func deliver(_ text: String, to destination: Destination, progress: @escaping (String) -> Void,
                 completion: @escaping (DeliveryResult) -> Void) {
        generation += 1
        self.destination = destination
        route = "typen"
        let run = generation
        let finish: (DeliveryResult) -> Void = { [weak self] result in
            guard let self = self, self.generation == run else { return }
            self.destination = nil
            completion(result)
        }
        switch destination {
        case .field(let field): writeField(text, field, progress: progress, finish: finish)
        case .blind(let blind): enterBlind(text, blind, progress: progress, finish: finish)
        }
    }
    func cancel() {
        generation += 1
        switch destination {
        case .field(let field)?: field.cancelInsertion()
        case .blind(let blind)?: blind.cancel()
        case nil: break
        }
    }
    private func writeField(_ text: String, _ field: TargetField, progress: @escaping (String) -> Void,
                            finish: @escaping (DeliveryResult) -> Void) {
        progress(L("Inserting text in %@…", field.applicationName))
        // Web editors report background writes unreliably; when the field is still active, a paste is immediate.
        if field.webRenderer, field.isUnchanged() { enter(text, field, finish: finish); return }
        field.writeInBackground(text) { [weak self] result in
            switch result {
            case .success(.delivered):
                self?.route = "achtergrond"
                finish(Self.inserted(field))
            case .success(.uncertain): finish(Self.unconfirmed(field))
            case .success(.unsupported): self?.returnAndEnter(text, field, progress: progress, finish: finish)
            case .failure(let error): finish(.held(error.localizedDescription))
            }
        }
    }
    private func returnAndEnter(_ text: String, _ field: TargetField, progress: @escaping (String) -> Void,
                                finish: @escaping (DeliveryResult) -> Void) {
        progress(L("Back to the first field in %@…", field.applicationName))
        field.restoreFocus { [weak self] result in
            switch result {
            case .failure(let error): finish(.held(error.localizedDescription))
            case .success: self?.enter(text, field, finish: finish)
            }
        }
    }
    /// The field, its text and caret were confirmed just before; from here on app and window are guarded.
    private func enter(_ text: String, _ field: TargetField, finish: @escaping (DeliveryResult) -> Void) {
        do {
            let insertion = try field.plannedInsertion(text)
            guard let guarded = BlindTarget.guarding(field) else {
                throw DictationFailure(L("The window of %@ cannot be recognised. Your text is ready.", field.applicationName))
            }
            if field.webRenderer { enterGuarded(field.endsAtCaret ? TypingText.spaced(insertion) : insertion, guarded, finish: finish) }
            else if PasteInput.allowed { pasteVerified(text, insertion, field, guarded, finish: finish) }
            else { typeVerified(text, field, finish: finish) }
        } catch { finish(.held(error.localizedDescription)) }
    }
    private func pasteVerified(_ text: String, _ insertion: String, _ field: TargetField, _ guarded: BlindTarget,
                               finish: @escaping (DeliveryResult) -> Void) {
        destination = .blind(guarded)
        guarded.paste(insertion) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(.pasted):
                self.route = guarded.route
                field.confirmPaste(of: text) { finish($0 ? Self.inserted(field) : Self.unconfirmed(field)) }
            case .success(.ignored):
                self.destination = .field(field)
                self.typeVerified(text, field, finish: finish)
            case .failure(let error): finish(.held(error.localizedDescription))
            }
        }
    }
    private func typeVerified(_ text: String, _ field: TargetField, finish: @escaping (DeliveryResult) -> Void) {
        field.insert(text) { typed in
            switch typed {
            case .success: finish(Self.inserted(field))
            case .failure(let error):
                finish(field.attemptedWrite ? .uncertain(error.localizedDescription) : .held(error.localizedDescription))
            }
        }
    }
    private func enterGuarded(_ insertion: String, _ guarded: BlindTarget, finish: @escaping (DeliveryResult) -> Void) {
        destination = .blind(guarded)
        guarded.enter(insertion) { [weak self] result in
            self?.route = guarded.route
            switch result {
            case .success: finish(.delivered(L("Text inserted in %@. Check the result.", guarded.applicationName)))
            case .failure(let error):
                finish(guarded.attemptedWrite ? .uncertain(error.localizedDescription) : .held(error.localizedDescription))
            }
        }
    }
    private static func inserted(_ field: TargetField) -> DeliveryResult {
        .delivered(L("Text inserted in %@. Sending it is up to you.", field.applicationName))
    }
    private static func unconfirmed(_ field: TargetField) -> DeliveryResult {
        .uncertain(L("The input in %@ was not confirmed. Check the field.", field.applicationName))
    }
    private func enterBlind(_ text: String, _ blind: BlindTarget, progress: @escaping (String) -> Void,
                           finish: @escaping (DeliveryResult) -> Void) {
        guard blind.isInFront() else {
            finish(.held(L("Go back to %@, put the cursor in place and press %@.", blind.applicationName, Shortcut.current.label)))
            return
        }
        progress(L("Blind input in %@…", blind.applicationName))
        let normalized: String
        do { normalized = try TypingText.normalized(text) } catch { finish(.held(error.localizedDescription)); return }
        blind.enter(TypingText.spaced(normalized)) { [weak self] result in
            self?.route = blind.route
            switch result {
            case .success: finish(.delivered(L("Text inserted blindly in %@. Check the result.", blind.applicationName)))
            case .failure(let error):
                finish(blind.attemptedWrite ? .uncertain(error.localizedDescription) : .held(error.localizedDescription))
            }
        }
    }
}
