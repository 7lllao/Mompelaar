// --- Module Summary ---
// What: The two questions about earlier dictations: how long to keep them, and in which folder.
// Connects to: HistoryTab.swift and IntroPages.swift (both show them), SettingsModel.swift and History.swift.
// Phase: 14 — implementation 2026-12-22.
// Decisions: B30; the introduction and the settings window ask exactly the same; a shorter term asks before deleting.
import SwiftUI

struct KeepPicker: View {
    private static let custom = -2
    private static let terms = [7, 30, 365, custom, Preferences.forever, 0]
    @ObservedObject var model: SettingsModel
    @State private var ownTerm = false
    @State private var shorten: Int?
    private var days: Int { model.values.keepDays }
    private var isCustom: Bool { ownTerm || !Self.terms.contains(days) }

    var body: some View {
        HStack(spacing: 6) {
            Picker(L("Keep"), selection: Binding(get: { isCustom ? Self.custom : days }, set: pick)) {
                ForEach(Self.terms, id: \.self) { Text(Self.name($0)).tag($0) }
            }.fixedSize()
            if isCustom {
                TextField("", value: Binding(get: { days > 0 ? days : 90 }, set: choose), format: .number)
                    .textFieldStyle(.roundedBorder).frame(width: 52).multilineTextAlignment(.trailing)
                Text(L("days"))
            }
        }
        .alert(L("Delete %ld dictations?", shorten.map { model.history.expired(after: $0).count } ?? 0),
               isPresented: Binding(get: { shorten != nil }, set: { if !$0 { shorten = nil } })) {
            Button(L("Delete"), role: .destructive) { if let days = shorten { model.setKeepDays(days) } }
            Button(L("Cancel"), role: .cancel) {}
        } message: { Text(L("They are older than the term you chose. You cannot undo this.")) }
    }
    private static func name(_ days: Int) -> String {
        switch days {
        case Preferences.forever: return L("Forever")
        case custom: return L("Own term")
        case 0: return L("Do not keep")
        case 365: return L("1 year")
        default: return L("%ld days", days)
        }
    }
    private func pick(_ days: Int) {
        ownTerm = days == Self.custom
        if !ownTerm { choose(days) }
    }
    private func choose(_ days: Int) {
        let term = days > 0 ? min(days, Preferences.longestTerm) : days
        if model.history.expired(after: term).isEmpty { model.setKeepDays(term) } else { shorten = term }
    }
}
struct FolderChoice: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder").foregroundStyle(.secondary)
            Text(model.folderName).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(model.history.folder.path)
            Spacer()
            Button(L("Choose…")) { model.chooseFolder() }
            Button(L("Show")) { model.showFolder() }
        }
        if !model.history.reachable {
            Text(L("Your folder cannot be reached now. New dictations wait here and move there later.")).font(.callout).foregroundStyle(.orange)
        }
    }
}
