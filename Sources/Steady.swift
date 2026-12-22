// --- Module Summary ---
// What: Text and buttons that always take the room of the longest language, so nothing moves when the language changes.
// Connects to: IntroPages.swift, AccessPage.swift, PhoneGuide.swift, the settings pages and Interface.swift.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B32; the longest version is laid out invisibly behind the visible one, so a new language needs no numbers.
import SwiftUI

struct Steady: View {
    private let key: String
    private let values: [CVarArg]
    private let others: [String]
    private let alignment: Alignment

    /// With among, the room also fits those other texts: for one button that says something else on each page.
    init(_ key: String, _ values: CVarArg..., among others: [String] = [], alignment: Alignment = .topLeading) {
        self.key = key; self.values = values; self.others = others; self.alignment = alignment
    }
    var body: some View {
        ZStack(alignment: alignment) {
            ForEach(Interface.available, id: \.self) { language in
                ForEach(others + [key], id: \.self) { Text(text($0, language)).hidden().accessibilityHidden(true) }
            }
            Text(text(key, Interface.code))
        }.fixedSize(horizontal: false, vertical: true)
    }
    private func text(_ key: String, _ language: String) -> String {
        let text = Interface.text(key, in: language)
        return values.isEmpty || !text.contains("%") ? text : String(format: text, arguments: values)
    }
}
extension Button where Label == Steady {
    init(steady key: String, among others: [String] = [], role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { Steady(key, among: others, alignment: .center) }
    }
}
/// One thing that has to be in order, with a button as long as it is not. The button keeps its room. Takes English keys.
struct CheckRow: View {
    let name: String, reason: String
    let done: Bool
    let button: String
    let action: () -> Void
    var body: some View {
        HStack {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? Color.green : Color.secondary)
            VStack(alignment: .leading) { Steady(name).fontWeight(.semibold); Steady(reason).foregroundStyle(.secondary) }
            Spacer()
            Button(steady: button, action: action).opacity(done ? 0 : 1).disabled(done)
        }
    }
}
