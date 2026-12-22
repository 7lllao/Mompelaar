// --- Module Summary ---
// What: Choose an installed Whisper model or download an official one, with its size and memory use in view.
// Connects to: SettingsTabs.swift and IntroPages.swift (both show it), SettingsModel.swift and ModelDownload.swift.
// Phase: 14 — implementation 2026-12-22.
// Decisions: B29/B30; a download starts only after a click and can be stopped.
import SwiftUI

struct ModelList: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var download: ModelDownload
    private var missing: [ModelOffer] { ModelOffer.all.filter { offer in !model.models.contains { $0.file == offer.id } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(model.models) { item in
                row(item, summary: ModelOffer.all.first { $0.id == item.file }.map { L($0.summary) } ?? own(item)) {
                    if item.file == model.values.model { Text(L("In use")).foregroundStyle(.secondary) }
                    else { Button(L("Use")) { model.setModel(item.file) } }
                }
            }
            ForEach(missing) { offer in
                row(offer.model, summary: L(offer.summary)) {
                    if download.offer == offer, download.isBusy { progress }
                    else { Button(L("Download")) { download.start(offer) }.disabled(download.isBusy) }
                }
            }
            if case .failed(let message) = download.state { Text(message).foregroundStyle(.red) }
        }
    }
    private func own(_ item: WhisperModel) -> String {
        item.onlyEnglish ? L("Your own model. It only understands English.") : L("Your own model.")
    }
    @ViewBuilder private var progress: some View {
        if case .loading(let part) = download.state {
            ProgressView(value: part).frame(width: 80)
            Button(L("Stop")) { download.cancel() }
        } else { Text(L("Checking…")).foregroundStyle(.secondary) }
    }
    private func row(_ item: WhisperModel, summary: String?, @ViewBuilder action: () -> some View) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).fontWeight(item.file == model.values.model ? .semibold : .regular)
                Text(L("%@ on disk · about %@ of memory", WhisperModel.gigabytes(Double(item.bytes)), WhisperModel.gigabytes(item.memory)))
                    .font(.callout).foregroundStyle(.secondary)
                if let summary = summary { Text(summary).font(.callout).foregroundStyle(.secondary) }
            }
            Spacer()
            action()
        }
    }
}
