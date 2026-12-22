// --- Module Summary ---
// What: The order of the introduction, including which steps are skipped without a phone.
// Connects to: IntroPages.swift (shows them), IntroWindow.swift and tests/PhoneServiceChecks.swift.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B32; the phone is optional and its three steps share one dot, so the row of dots never changes.
enum IntroPage: Int, CaseIterable {
    case welcome, access, keeping, whisper, phone, link, port, pair, ready
    static let phoneSteps: [IntroPage] = [.link, .port, .pair]
    var phoneStep: Int? { Self.phoneSteps.firstIndex(of: self).map { $0 + 1 } }

    /// guideOnly: opened from the settings, for the phone alone.
    static func dots(guideOnly: Bool) -> [IntroPage] { guideOnly ? phoneSteps : allCases.filter { $0.phoneStep == nil } }
    func dot(guideOnly: Bool) -> IntroPage { guideOnly || phoneStep == nil ? self : .phone }
    /// nil means: this was the last page.
    func next(guideOnly: Bool) -> IntroPage? { guideOnly && self == .pair ? nil : IntroPage(rawValue: rawValue + 1) }
    func previous(guideOnly: Bool, phoneOn: Bool) -> IntroPage? {
        if guideOnly && self == .link { return nil }
        if self == .ready { return phoneOn ? .pair : .phone }
        return IntroPage(rawValue: rawValue - 1)
    }
}
