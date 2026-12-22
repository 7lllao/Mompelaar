// --- Module Summary ---
// What: Ask for the microphone, accessibility and pasting, one at a time, with the steps for System Settings.
// Connects to: IntroPages.swift, TargetField.swift, PasteInput.swift and Steady.swift.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B32; macOS gives no message when someone answers, so look every second. After an answer our window comes back,
//            because macOS then gives the focus to another app, and a tiling window manager follows that.
import AVFoundation
import SwiftUI

struct AccessPage: View {
    private struct Allowed: Equatable {
        var microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        var accessibility = AXIsProcessTrusted()
        var pasting = PasteInput.allowed
    }
    let comeBack: () -> Void
    @State private var allowed = Allowed()
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CheckRow(name: "Microphone", reason: "To hear you, only while you record.", done: allowed.microphone, button: "Allow…", action: askMicrophone)
            Divider()
            CheckRow(name: "Accessibility", reason: "To put the text in the field where your cursor is.", done: allowed.accessibility,
                     button: "Allow…") { TargetField.promptForAccess() }
            VStack(alignment: .leading, spacing: 5) {
                Steady("1. Click Allow… and then Open System Settings.")
                Steady("2. Switch on %@ in the list. macOS can ask for your password.", AppIdentity.name)
                Steady("3. Not in the list? Click + below it and choose the app. Already on, but no check mark here? Remove it with − and add it again.")
                HStack {
                    Button(steady: "Open System Settings") { Self.open("Privacy_Accessibility") }
                    Button(steady: "Show the app in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                }.controlSize(.small).padding(.top, 2)
            }.font(.callout).foregroundStyle(.secondary).padding(.leading, 24)
            Divider()
            CheckRow(name: "Pasting (optional)", reason: "Puts long texts in place at once. Without this the app types them. Choose Always allow in System Settings.",
                     done: allowed.pasting, button: "Allow…") { PasteInput.requestAccess(); Self.open("Privacy_Pasteboard") }
        }.onReceive(clock) { _ in
            let now = Allowed()
            if now != allowed { allowed = now; comeBack() }
        }
    }
    private func askMicrophone() {
        // macOS asks only once; after a refusal the switch in System Settings is the only way.
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else { Self.open("Privacy_Microphone"); return }
        AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { allowed = Allowed(); comeBack() } }
    }
    private static func open(_ page: String) {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?" + page).map { _ = NSWorkspace.shared.open($0) }
    }
}
