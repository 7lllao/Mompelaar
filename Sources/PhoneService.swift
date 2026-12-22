// --- Module Summary ---
// What: Switch the phone page on and off: find the port, start the server and give it an address the phone can open.
// Connects to: main.swift, PhoneSettings.swift, Preferences.swift, PhoneServer.swift, Command.swift, Tailscale.swift, PhoneKey.swift.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B31; off until someone switches it on. Any problem here is only shown in the settings: dictating on the Mac
//            never depends on it. Leaving the app also removes the Tailscale address.
import Foundation

final class PhoneService: ObservableObject {
    enum State: Equatable {
        case off, starting
        case on(port: Int, address: String?)
        case problem(String, link: String?)
    }
    @Published private(set) var state: State
    /// True as soon as a phone with the right key has been in contact since the last start.
    @Published private(set) var phoneSeen = false
    private let store: PreferenceStore
    private let base: URL
    private let page: URL
    private let key: () throws -> String
    private let tailscale: () -> Tailscale?
    private let work = DispatchQueue(label: "phone-service", qos: .userInitiated)
    private var server: PhoneServer?
    private var published: (tailscale: Tailscale, port: Int)?
    /// Answers that belong to an earlier start are ignored.
    private var round = 0

    init(store: PreferenceStore, base: URL = AppFolder.phone, page: URL = AppFolder.phonePage,
         key: @escaping () throws -> String = PhoneKey.ensure, tailscale: @escaping () -> Tailscale? = { Tailscale.find() }, state: State = .off) {
        self.store = store; self.base = base; self.page = page; self.key = key; self.tailscale = tailscale; self.state = state
    }
    func start() {
        stop()
        round += 1
        state = .starting; phoneSeen = false
        let run = round, choices = store.values
        work.async { [weak self, key] in
            do {
                let secret = try key()
                let port = choices.portFromCommand ? try PortNumber.ask(choices.portCommand) : choices.port
                self?.back(run) { $0.listen(on: port, key: secret, run: run) }
            } catch { self?.back(run) { $0.state = .problem(error.localizedDescription, link: nil) } }
        }
    }
    func stop() {
        round += 1
        server?.stop(); server = nil
        if let (tailscale, port) = published { published = nil; work.async { tailscale.withdraw(port: port) } }
        state = .off
    }
    func look(_ report: @escaping (Tailscale.Readiness) -> Void) {
        work.async { [tailscale] in
            let readiness = tailscale()?.readiness() ?? .init()
            DispatchQueue.main.async { report(readiness) }
        }
    }
    /// At the end of the app: waits briefly, so the address does not keep pointing to nothing.
    func shutdown() {
        server?.stop(); server = nil
        if let (tailscale, port) = published { published = nil; tailscale.withdraw(port: port, timeout: 2) }
    }
    private func back(_ run: Int, _ action: @escaping (PhoneService) -> Void) {
        DispatchQueue.main.async { [weak self] in
            if let self = self, self.round == run { action(self) }
        }
    }
    private func listen(on port: Int, key secret: String, run: Int) {
        do {
            let routes = PhoneRoutes(store: try PhoneStore(base: base), page: page, key: { secret })
            routes.onKnownPhone = { [weak self] in self?.back(run) { if !$0.phoneSeen { $0.phoneSeen = true } } }
            let server = PhoneServer(routes: routes)
            self.server = server
            server.start(port: port) { [weak self] result in
                guard let self = self, self.round == run else { return }
                switch result {
                case .success(let port): self.publish(port, run: run)
                case .failure:
                    self.server = nil
                    self.state = .problem(L("Port %ld is already used by another program. Choose another number.", port), link: nil)
                }
            }
        } catch { state = .problem(L("The folder for phone recordings cannot be used."), link: nil) }
    }
    private func publish(_ port: Int, run: Int) {
        guard store.values.useTailscale else {
            state = .on(port: port, address: store.values.ownAddress.isEmpty ? nil : store.values.ownAddress); return
        }
        guard let tailscale = tailscale() else {
            fail(L("Tailscale is not installed on this Mac."), link: Tailscale.download); return
        }
        work.async { [weak self] in
            let answer = tailscale.publish(port: port)
            self?.back(run) {
                switch answer {
                case .address(let address): $0.published = (tailscale, port); $0.state = .on(port: port, address: address)
                case .problem(let message, let link): $0.fail(message, link: link)
                }
            }
        }
    }
    private func fail(_ message: String, link: String?) {
        server?.stop(); server = nil
        state = .problem(message, link: link)
    }
}
enum PhoneAddress {
    /// Accepts a domain or an IP address, with or without https:// in front; nil when it cannot be an address.
    static func tidy(_ text: String) -> String? {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty { return "" }
        guard let url = URLComponents(string: typed.contains("://") ? typed : "https://" + typed), let host = url.host, !host.isEmpty,
              ["https", "http"].contains(url.scheme), host.range(of: "^[A-Za-z0-9.:\\[\\]-]+$", options: .regularExpression) != nil else { return nil }
        return url.string.map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
    }
    /// Browsers on phones refuse the microphone on http, also inside a home network.
    static func allowsMicrophone(_ address: String) -> Bool { address.hasPrefix("https://") }
}
