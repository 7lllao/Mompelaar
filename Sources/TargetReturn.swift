// --- Module Summary ---
// What: Restore one immutable destination with bounded confirmation and cancellation.
// Connects to: TargetField.swift, Controller.swift, Domain.swift and ReturnChecks.swift.
// Phase: 4 — implementation 2026-11-10.
// Decisions: B13; validate content before every step and never substitute a later target.
import Foundation

protocol ReturnDestination: AnyObject {
    func isUnchanged() -> Bool
    func isContentUnchanged() -> Bool
    func requestReturn() throws
    func restoreCaretIfFocused() throws -> Bool
}
final class TargetReturn {
    private let target: ReturnDestination
    private let attempts: Int
    private let interval: TimeInterval
    private var completion: ((Result<Void, Error>) -> Void)?
    private var started = false
    private var cancelled = false

    init(target: ReturnDestination, attempts: Int = 30, interval: TimeInterval = 0.05) {
        self.target = target
        self.attempts = attempts
        self.interval = interval
    }
    func restore(completion: @escaping (Result<Void, Error>) -> Void) {
        guard !started else { completion(.failure(DictationFailure(L("Returning to the field has already started.")))); return }
        started = true
        self.completion = completion
        guard validate() else { return }
        if target.isUnchanged() { finish(.success(())); return }
        do { try target.requestReturn(); poll(remaining: attempts) }
        catch { finish(.failure(error)) }
    }
    func cancel() {
        cancelled = true
        finish(.failure(DictationFailure(L("Cancelled. Nothing was inserted."))))
    }
    private func validate() -> Bool {
        guard completion != nil else { return false }
        guard !cancelled, target.isContentUnchanged() else {
            finish(.failure(DictationFailure(L("The first field has changed or is no longer available. Your text is ready."))))
            return false
        }
        return true
    }
    private func poll(remaining: Int) {
        guard validate() else { return }
        do {
            if try target.restoreCaretIfFocused(), target.isUnchanged(), target.isContentUnchanged() {
                finish(.success(())); return
            }
            guard remaining > 1 else {
                throw DictationFailure(L("Returning to the first field was not confirmed. Your text is ready."))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + interval) { [self] in poll(remaining: remaining - 1) }
        } catch { finish(.failure(error)) }
    }
    private func finish(_ result: Result<Void, Error>) {
        let callback = completion
        completion = nil
        callback?(result)
    }
}
