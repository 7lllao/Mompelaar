// --- Module Summary ---
// What: Exercise target return sequencing, cancellation and changed-content protection.
// Connects to: TargetReturn.swift, Domain.swift and test_return.py.
// Phase: 4 — implementation 2026-11-10.
// Decisions: B13; synthetic destinations replace macOS activation in isolated tests.
import Foundation

func require(_ condition: Bool, _ label: String) {
    if !condition { fputs("FAILED: \(label)\n", stderr); exit(1) }
}
final class SyntheticTarget: ReturnDestination {
    var valid = true
    var focused = false
    var caret = 7
    var readyAfter = 2
    var refuse = false
    var changeLater = false
    var requests = 0
    var polls = 0
    func isUnchanged() -> Bool { valid && focused && caret == 7 }
    func isContentUnchanged() -> Bool { valid }
    func requestReturn() throws {
        requests += 1
        if refuse { throw DictationFailure("synthetic refusal") }
    }
    func restoreCaretIfFocused() throws -> Bool {
        polls += 1
        if changeLater { valid = false; return false }
        guard polls >= readyAfter else { return false }
        focused = true
        caret = 7
        return isUnchanged()
    }
}
@main struct ReturnChecks {
    static func main() {
        let mode = CommandLine.arguments[1]
        let first = SyntheticTarget()
        let second = SyntheticTarget()
        var selected = first
        let returning = TargetReturn(target: selected, attempts: 3, interval: 0.01)
        selected = second
        switch mode {
        case "active": first.focused = true
        case "changed": first.valid = false
        case "changed-later": first.changeLater = true
        case "refused": first.refuse = true
        case "timeout": first.readyAfter = 100
        case "caret": first.focused = true; first.caret = 2
        default: break
        }
        var callbacks = 0
        var success = false
        returning.restore { result in
            callbacks += 1
            if case .success = result { success = true }
        }
        if mode == "cancel" { returning.cancel() }
        let deadline = Date().addingTimeInterval(1)
        while callbacks == 0 && Date() < deadline { pump() }
        let settling = Date().addingTimeInterval(0.08)
        while Date() < settling { pump() }
        require(callbacks == 1, "one bounded result")
        require(success == ["active", "original", "caret"].contains(mode), "matching outcome")
        require(second.requests == 0 && second.polls == 0 && selected === second, "later target ignored")
        switch mode {
        case "active", "changed": require(first.requests == 0 && first.polls == 0, "no unnecessary return")
        case "changed-later", "cancel": require(first.requests == 1 && first.polls == 1, "no action after invalidation")
        case "refused": require(first.requests == 1 && first.polls == 0, "refusal is terminal")
        case "timeout": require(first.requests == 1 && first.polls == 3, "bounded focus attempts")
        case "caret": require(first.caret == 7 && first.requests == 1, "original caret restored")
        default: require(first.requests == 1 && first.polls == 2, "original target awaited")
        }
    }
    static func pump() {
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.005))
    }
}
