// --- Module Summary ---
// What: The Dictations page of the settings window: search earlier texts, read, copy or delete them.
// Connects to: SettingsWindow.swift, HistoryChoices.swift, SettingsModel.swift and History.swift.
// Phase: 14 — implementation 2026-12-22.
// Decisions: B29/B30; deleting everything asks first and says how many texts it concerns.
import SwiftUI

struct HistoryTab: View {
    @ObservedObject var model: SettingsModel
    @State private var words = ""
    @State private var chosen: UUID?
    @State private var asksDeleteAll = false
    private var found: [Dictation] { words.isEmpty ? model.dictations : model.history.search(words) }
    private var shown: Dictation? { found.first { $0.id == chosen } ?? found.first }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                TextField(L("Search"), text: $words).textFieldStyle(.roundedBorder)
                KeepPicker(model: model)
            }
            if found.isEmpty {
                Spacer()
                Text(words.isEmpty ? L("Your dictations will appear here.") : L("Nothing found.")).foregroundStyle(.secondary)
                Spacer()
            } else {
                List(found, selection: $chosen) { row($0) }.listStyle(.bordered)
                ScrollView {
                    Text(shown?.text ?? "").textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                }.frame(height: 88).background(.background, in: RoundedRectangle(cornerRadius: 6))
                Text(shown.map(origin) ?? "").font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                buttons
            }
            Problem(text: model.problem)
            Divider()
            FolderChoice(model: model)
            Note(L("Only the text is kept, in the folder above."))
        }.padding(20)
        .alert(L("Delete %ld dictations?", model.dictations.count), isPresented: $asksDeleteAll) {
            Button(L("Delete"), role: .destructive) { model.history.removeAll() }
            Button(L("Cancel"), role: .cancel) {}
        } message: { Text(L("You cannot undo this.")) }
    }
    private func row(_ item: Dictation) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.source == .phone ? "iphone" : "waveform").frame(width: 14).foregroundStyle(.secondary)
            Text(item.moment.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Interface.locale)))
                .foregroundStyle(.secondary).monospacedDigit().lineLimit(1).frame(width: 136, alignment: .leading)
            Text(item.text).lineLimit(1).truncationMode(.tail)
        }
    }
    /// Such as "Spoken on this Mac · recognised with large-v3 · 12 words".
    private func origin(_ item: Dictation) -> String {
        let words = L("%ld words", item.text.split(whereSeparator: \.isWhitespace).count)
        let place = item.source == .phone ? L("Spoken on your phone") : L("Spoken on this Mac")
        return [place, item.model.map { L("recognised with %@", WhisperModel.name(of: $0)) }, words].compactMap { $0 }.joined(separator: " · ")
    }
    private var buttons: some View {
        HStack {
            Button(L("Copy")) { if let shown = shown { model.copy(shown) } }.keyboardShortcut(.defaultAction)
            Button(L("Delete")) { if let shown = shown { model.history.remove(shown.id) } }
            Spacer()
            Button(L("Delete all…")) { asksDeleteAll = true }
        }
    }
}
