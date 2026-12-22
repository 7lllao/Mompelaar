// --- Module Summary ---
// What: Plan one insertion while preserving existing text and a UTF-16 caret.
// Connects to: TargetField.swift; tests/Checks.swift.
// Phase: 1 — implementation 2026-11-10.
// Decisions: B03, reject changed content, selections and invalid boundaries.
import Foundation

struct DictationFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}
struct TextSnapshot: Equatable {
    let text: String
    let caret: NSRange
}
struct InsertionPlan {
    let insertion: String
    let expected: String
    static func make(saved: TextSnapshot, current: TextSnapshot, transcript: String) throws -> InsertionPlan {
        guard saved == current else {
            throw DictationFailure(L("The field or the cursor has changed. Choose a field again."))
        }
        let units = Array(saved.text.utf16)
        let offset = saved.caret.location
        let insidePair = offset > 0 && offset < units.count &&
            (0xD800...0xDBFF).contains(units[offset - 1]) && (0xDC00...0xDFFF).contains(units[offset])
        guard offset >= 0, offset <= units.count, !insidePair, saved.caret.length == 0,
              let range = Range(saved.caret, in: saved.text) else {
            throw DictationFailure(L("Put the cursor in the field without selecting text."))
        }
        var insertion = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !insertion.isEmpty, insertion.utf16.count <= 256_000 else {
            throw DictationFailure(L("Whisper did not recognise any usable text."))
        }
        let left = saved.text[..<range.lowerBound].last
        let right = saved.text[range.upperBound...].first
        let punctuation = ".,;:!?)]}"
        if let left = left, !left.isWhitespace, let first = insertion.first,
           !punctuation.contains(first) { insertion = " " + insertion }
        if let right = right, !right.isWhitespace, !punctuation.contains(right) { insertion += " " }
        return InsertionPlan(insertion: insertion,
                             expected: saved.text.replacingCharacters(in: range, with: insertion))
    }
}


enum AudioLevel {
    static func normalized(decibels: Float) -> Float {
        guard decibels.isFinite else { return 0 }
        return min(1, max(0, (decibels + 60) / 55))
    }
}

enum TypingText {
    static func normalized(_ text: String) throws -> String {
        guard !text.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0) && !CharacterSet.whitespacesAndNewlines.contains($0)
        }) else { throw DictationFailure(L("The transcript contains invalid control characters.")) }
        let result = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !result.isEmpty, result.utf16.count <= 256_000 else {
            throw DictationFailure(L("The transcript contains no usable text."))
        }
        return result
    }
    /// For fields whose text cannot be read back reliably: a closing space keeps the next dictation from sticking to this one.
    static func spaced(_ text: String) -> String { text.hasSuffix(" ") ? text : text + " " }
    static func parts(_ text: String) throws -> [String] {
        var parts: [String] = []
        var part = ""
        for character in text {
            let next = String(character)
            guard next.utf16.count <= 16 else { throw DictationFailure(L("A character is too long for safe text input.")) }
            if part.utf16.count + next.utf16.count > 16 { parts.append(part); part = "" }
            part += next
        }
        if !part.isEmpty { parts.append(part) }
        return parts
    }
    static func acknowledges(before: TextSnapshot, after: TextSnapshot, part: String, placeholder: String? = nil) -> Bool {
        let visible = after.text.replacingOccurrences(of: "\u{00a0}", with: " ")
        if let placeholder = placeholder, !placeholder.isEmpty, before.text == placeholder,
           visible == part, after.caret == NSRange(location: part.utf16.count, length: 0) {
            return true
        }
        let end = before.caret.location + part.utf16.count
        guard after.caret == NSRange(location: end, length: 0),
              let range = Range(NSRange(location: before.caret.location, length: part.utf16.count), in: after.text) else {
            return false
        }
        return String(after.text[range]).replacingOccurrences(of: "\u{00a0}", with: " ") == part
    }
}
