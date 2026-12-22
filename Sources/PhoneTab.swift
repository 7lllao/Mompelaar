// --- Module Summary ---
// What: The Phone page of the settings: switch it on, pair, and choose how the phone reaches this Mac.
// Connects to: SettingsWindow.swift, PhoneGuide.swift (shared parts), PhoneSettings.swift, PhoneService.swift and SettingsTabs.swift (Note, Problem).
// Phase: 15 — implementation 2026-12-22.
// Decisions: B31; address and port are locked while the phone is on.
import SwiftUI

struct PhoneTab: View {
    @ObservedObject var phone: PhoneSettings
    @ObservedObject var service: PhoneService
    private var locked: Bool {
        switch service.state {
        case .on, .starting: return true
        case .off, .problem: return false
        }
    }
    var body: some View {
        Form {
            Section {
                LabeledContent(L("First time?")) { Button(L("Help me step by step…")) { phone.onGuide?() } }
                Toggle(L("Dictate with your phone"), isOn: Binding(get: { phone.isOn }, set: phone.turn))
                status
                Problem(text: phone.problem)
            } footer: { Note(L("Your phone becomes the microphone, this Mac recognises the speech. The sound only goes to your own computer.")) }
            if case .on = service.state { Section(L("Pair your phone")) { PhonePairStep(phone: phone, service: service) } }
            addressChoice.disabled(locked)
            portChoice.disabled(locked)
        }.formStyle(.grouped)
    }
    @ViewBuilder private var status: some View {
        switch service.state {
        case .off: EmptyView()
        case .starting: HStack { ProgressView().controlSize(.small); Text(L("Switching on…")).foregroundStyle(.secondary) }
        case .on(let port, _): LabeledContent(L("On"), value: L("Port %ld on this Mac", port))
        case .problem(let message, let link):
            Text(message).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            HStack {
                if let link = link { Button(L("Open the Tailscale page…")) { phone.open(link) } }
                Button(L("Try again")) { phone.turn(true) }
            }
        }
    }
    private var keyRow: some View {
        LabeledContent(L("Key, to enter once")) {
            if let key = phone.key {
                HStack { Text(key).font(.body.monospaced()).textSelection(.enabled); Button(L("Copy")) { phone.copy(key) } }
            } else { Button(L("Show key")) { phone.showKey() } }
        }
    }
    private var addressChoice: some View {
        Section {
            Picker(L("Your phone reaches this Mac through"), selection: $phone.useTailscale) {
                Text("Tailscale").tag(true)
                Text(L("My own address")).tag(false)
            }
            if phone.useTailscale {
                LabeledContent(L("No Tailscale account yet?")) {
                    Button(L("Create one for free…")) { phone.open(Tailscale.account) }
                }.help(L("Create an account, install Tailscale on this Mac and on your phone, and sign in on both with the same account."))
            } else {
                PhoneAddressField(phone: phone)
                if !locked { keyRow }   // someone with an own server next to the app needs the same key
            }
        } footer: {
            if phone.useTailscale {
                VStack(alignment: .leading, spacing: 6) {
                    Note(L("Only devices in your own Tailscale network can open the page."))
                    PrivateDNSNote()
                }
            }
        }
    }
    private var portChoice: some View {
        Section {
            Picker(L("Port"), selection: $phone.fromCommand) {
                Text(L("Fixed number")).tag(false)
                Text(L("Ask a command")).tag(true)
            }
            PhonePortField(phone: phone)
        }
    }
}
