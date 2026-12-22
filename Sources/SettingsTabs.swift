// --- Module Summary ---
// What: The General, Model and About pages of the settings window.
// Connects to: SettingsWindow.swift, SettingsModel.swift, ShortcutRow.swift, ModelList.swift, ModelAddition.swift, WhisperModels.swift
//              AppIdentity.swift and Sponsor.swift.
// Phase: 16 — own shortcut and model 2026-12-22 (phase 14 base 2026-12-22).
// Decisions: B29/B34/B44; plain macOS controls, and memory use is shown before someone chooses a model.
import SwiftUI

struct GeneralTab: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        Form {
            Section {
                LanguagePicker(model: model)
                Picker(L("Language you speak"), selection: Binding(get: { model.values.speech }, set: model.setSpeech)) {
                    ForEach(SpeechLanguage.choices, id: \.code) { Text($0.name).tag($0.code) }
                }
            } footer: { Note(L("Automatic listens to the first part of each recording. Choose a fixed language if you mostly dictate short pieces.")) }
            Section {
                ShortcutRow(model: model, capture: model.capture)
                LabeledContent(L("Microphone, accessibility and pasting")) {
                    Button(steady: "Ask for access…") { model.onPermissions?() }
                }
                LabeledContent(L("Try it without the microphone")) { Button(steady: "Insert a test sentence…") { model.onTrial?() } }
                LabeledContent(L("Introduction")) { Button(steady: "Show again…") { model.onIntroduction?() } }
            } footer: { Note(L("Use at least two of ⌃ ⌥ ⇧ ⌘ with another key, or a function key. While this app is open, these keys do nothing in other apps.")) }
            Problem(text: model.problem)
        }.formStyle(.grouped)
    }
}
struct LanguagePicker: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        Picker(L("Language of the app"), selection: Binding(get: { model.values.interface }, set: model.setInterface)) {
            Text(L("Same as this Mac")).tag(Interface.system)
            ForEach(Interface.available, id: \.self) { Text(Interface.ownName(of: $0)).tag($0) }
        }
    }
}
struct ModelTab: View {
    @ObservedObject var model: SettingsModel
    private var macMemory: Double { Double(ProcessInfo.processInfo.physicalMemory) }
    private var chosen: WhisperModel? { model.models.first { $0.file == model.values.model } }
    var body: some View {
        Form {
            Section {
                if chosen == nil { Text(L("The chosen model %@ is not installed.", model.values.model)).foregroundStyle(.red) }
                ModelList(model: model, download: model.download)
            } footer: { Note(L("Models come from the official Whisper page on Hugging Face and are checked after the download.")) }
            OwnModel(addition: model.addition)
            Section {
                LabeledContent(L("Memory of this Mac"), value: SettingsModel.macMemory)
                if let chosen = chosen, chosen.memory > macMemory * 0.4 {
                    Text(L("This model takes a large part of the memory of this Mac. Other apps can become slow while you dictate.")).foregroundStyle(.orange)
                }
                LabeledContent(L("Installed models")) {
                    Button(L("Open folder")) { NSWorkspace.shared.open(WhisperModel.folder) }
                }
            } footer: { MemoryNote() }
            Problem(text: model.problem)
        }.formStyle(.grouped)
    }
}
private struct OwnModel: View {
    @ObservedObject var addition: ModelAddition
    var body: some View {
        Section {
            LabeledContent(L("Your own model")) {
                HStack {
                    ProgressView().controlSize(.small).opacity(addition.state == .busy ? 1 : 0)
                    Button(steady: "Add a file…") { addition.choose() }.disabled(addition.state == .busy)
                }
            }
            if case .failed(let message) = addition.state { Text(message).foregroundStyle(.red) }
        } footer: { Note(L("For Whisper models in the ggml format, for example one trained for your language. The app copies the file and tries it once, which can take a minute.")) }
    }
}
struct AboutTab: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
            Text(AppIdentity.name).font(.title2.bold())
            Text(L("Version %@", AppIdentity.version)).foregroundStyle(.secondary)
            Text(L("Dictate in every app, with Whisper on your own Mac. Your voice and your text never go to a cloud service."))
                .multilineTextAlignment(.center).frame(maxWidth: 340)
            Divider().frame(width: 200).padding(.vertical, 6)
            Text(L("This app is free and open source. If someone made you pay for it, they are not the maker.")).multilineTextAlignment(.center)
            if Sponsor.shown { sponsor }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    @ViewBuilder private var sponsor: some View {
        Text(L("Your support matters"))
        Button(L("Sponsor this app")) { if let page = AppIdentity.sponsorPage { NSWorkspace.shared.open(page) } }
            .controlSize(.large).disabled(AppIdentity.sponsorPage == nil)
        if AppIdentity.sponsorPage == nil { Text(L("The sponsor page is not online yet.")).font(.callout).foregroundStyle(.secondary) }
    }
}
struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct Problem: View {
    let text: String?
    var body: some View { if let text = text { Text(text).foregroundStyle(.red) } }
}
