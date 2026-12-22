// --- Module Summary ---
// What: Hold what someone types about the phone, see whether Tailscale is ready, check it when the phone is switched on, and store it.
// Connects to: PhoneTab.swift, PhoneGuide.swift, PhoneService.swift, Preferences.swift, PhoneKey.swift and main.swift.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B31; the fields are only read when switching on, so half-typed numbers never reach the server.
import AppKit

final class PhoneSettings: ObservableObject {
    @Published var port: String
    @Published var fromCommand: Bool
    @Published var command: String
    @Published var useTailscale: Bool
    @Published var address: String
    @Published private(set) var isOn: Bool
    @Published private(set) var problem: String?
    @Published private(set) var key: String?
    @Published private(set) var readiness = Tailscale.Readiness()
    let service: PhoneService
    /// Opens the help in steps.
    var onGuide: (() -> Void)?
    private var looking = false
    private let store: PreferenceStore
    private let makeKey: () throws -> String

    init(store: PreferenceStore, service: PhoneService, key: @escaping () throws -> String = PhoneKey.ensure) {
        self.store = store; self.service = service; makeKey = key
        let values = store.values
        port = String(values.port); fromCommand = values.portFromCommand; command = values.portCommand
        useTailscale = values.useTailscale; address = values.ownAddress; isOn = values.phoneOn
    }
    var canConnect: Bool { useTailscale ? readiness.isReady : PhoneAddress.tidy(address)?.isEmpty == false }
    func look() {
        guard !looking else { return }
        looking = true
        service.look { [weak self] in
            self?.looking = false
            if self?.readiness != $0 { self?.readiness = $0 }
        }
    }
    /// Our own server also answers on its port, so only look for another number while it is off.
    func suggestPort() {
        if case .on = service.state { return }
        if !fromCommand, let number = Int(port), let free = PortNumber.free(from: number) { port = String(free) }
    }
    func open(_ address: String) { URL(string: address).map { _ = NSWorkspace.shared.open($0) } }
    func openTailscale() {
        let app = URL(fileURLWithPath: "/Applications/Tailscale.app")
        if FileManager.default.fileExists(atPath: app.path) { NSWorkspace.shared.open(app) } else { open(Tailscale.account) }
    }
    func turn(_ on: Bool) {
        problem = nil
        do {
            if on { try save(); service.start() } else { try store.change { $0.phoneOn = false }; service.stop() }
        } catch { problem = error.localizedDescription }
        isOn = store.values.phoneOn
    }
    private func save() throws {
        let number = Int(port.trimmingCharacters(in: .whitespaces)).flatMap { PortNumber.allowed.contains($0) ? $0 : nil }
        guard fromCommand || number != nil else { throw DictationFailure(L("Choose a port number between 1024 and 65535.")) }
        let line = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fromCommand || !line.isEmpty else { throw DictationFailure(L("Paste the command that chooses the port first.")) }
        let own = PhoneAddress.tidy(address)
        guard useTailscale || own?.isEmpty == false else { throw DictationFailure(L("Fill in the address that your phone opens, for example https://dictate.example.com.")) }
        try store.change {
            $0.phoneOn = true
            $0.port = number ?? $0.port; $0.portFromCommand = fromCommand; $0.portCommand = line
            $0.useTailscale = useTailscale; $0.ownAddress = own ?? $0.ownAddress
        }
        port = String(store.values.port); command = line; address = store.values.ownAddress
    }
    func showKey() {
        do { key = try makeKey() } catch { problem = error.localizedDescription }
    }
    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
