// --- Module Summary ---
// What: List the installed Whisper models with their size on disk and the memory they need while dictating.
// Connects to: Preferences.swift, SettingsTabs.swift, WhisperRunner.swift and tests/SettingsChecks.swift.
// Phase: 16 — own models 2026-12-22 (phase 14 base 2026-12-22).
// Decisions: B29/B34; only looks at what is installed, downloads nothing.
import Foundation

/// The first numbers in a ggml file. Other models, such as the speech detector, start with the same word but other numbers.
struct WhisperHeader {
    let onlyEnglish: Bool
    init?(of file: URL) {
        guard let reader = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? reader.close() }
        guard let data = try? reader.read(upToCount: 48), data.count == 48 else { return nil }
        let numbers = stride(from: 0, to: 48, by: 4).map { start in (0..<4).reduce(0) { $0 | Int(data[data.startIndex + start + $1]) << ($1 * 8) } }
        guard numbers[0] == 0x67676d6c, 51_864...52_000 ~= numbers[1], numbers[2] == 1500, [80, 128].contains(numbers[10]) else { return nil }
        onlyEnglish = numbers[1] == 51_864
    }
}
struct WhisperModel: Equatable, Identifiable {
    static let folder = WhisperRunner.models
    let file: String
    let bytes: Int
    var onlyEnglish = false
    var id: String { file }
    var name: String { Self.name(of: file) }
    static func name(of file: String) -> String { String(file.dropFirst("ggml-".count).dropLast(".bin".count)) }
    /// Measured 4.3 GB for large-v3 (2026-12-22); the same rule fits the table in the whisper.cpp README for smaller ones.
    var memory: Double { Double(bytes) * 1.3 + 250_000_000 }

    /// The name comes from a settings file, so it may never point outside the models folder.
    static func isSafe(_ file: String) -> Bool {
        file.range(of: "^ggml-[A-Za-z0-9._-]+\\.bin$", options: .regularExpression) != nil
    }
    static func installed(in folder: URL = folder) -> [WhisperModel] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.filter { isSafe($0.lastPathComponent) && !$0.lastPathComponent.contains("silero") }   // speech detector
            .map { WhisperModel(file: $0.lastPathComponent, bytes: (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0,
                                onlyEnglish: WhisperHeader(of: $0)?.onlyEnglish == true) }
            .sorted { $0.bytes > $1.bytes }
    }
    static func gigabytes(_ bytes: Double) -> String {
        String(format: "%.1f GB", locale: Interface.locale, bytes / 1_000_000_000)
    }
}
