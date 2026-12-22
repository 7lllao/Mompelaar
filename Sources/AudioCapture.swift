// --- Module Summary ---
// What: Record one bounded PCM WAV and manage only its own temporary files.
// Connects to: Controller.swift and WhisperRunner.swift; AVFoundation.
// Phase: 6 — implementation 2026-11-11.
// Decisions: B17/B45; only a failed session is retained, and KeptAudio.swift removes it after a day.
import AVFoundation
import Foundation

final class SessionFiles {
    let directory: URL
    var audio: URL { directory.appendingPathComponent("audio.wav") }
    var output: URL { directory.appendingPathComponent("transcript") }
    private var retained = false
    init(project root: URL? = nil) throws {
        let project = root ?? AppFolder.root
        directory = project.appendingPathComponent("runtime/" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }
    func retainForRecovery() { retained = true }
    func discard() { if !clean() { NSLog("Tijdelijke opname niet opgeruimd; controleer runtime.") } }
    func clean() -> Bool {
        if retained { return true }
        do { try FileManager.default.removeItem(at: directory); return true }
        catch { return !FileManager.default.fileExists(atPath: directory.path) }
    }
}
final class AudioCapture: NSObject, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?
    var failed: (() -> Void)?
    func start(at url: URL) throws {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000.0, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false]
        let recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder.delegate = self
        recorder.isMeteringEnabled = true
        guard recorder.prepareToRecord(), recorder.record() else {
            throw DictationFailure(L("The microphone could not record. Check your microphone settings."))
        }
        self.recorder = recorder
    }
    var duration: TimeInterval { recorder?.currentTime ?? 0 }
    var level: Float {
        recorder?.updateMeters()
        return AudioLevel.normalized(decibels: recorder?.averagePower(forChannel: 0) ?? -160)
    }
    func stop() {
        recorder?.stop()
        recorder = nil
    }
    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) { failed?() }
    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        if !flag { failed?() }
    }
}
