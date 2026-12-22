// --- Module Summary ---
// What: Give the phone page a private https address through Tailscale Serve, next to whatever is already served.
// Connects to: PhoneService.swift, Command.swift and tests/PhoneServiceChecks.swift (with an imitation of the program).
// Phase: 15 — implementation 2026-12-22.
// Decisions: B31; only adds and removes its own entry. A port that Tailscale already uses is never touched, and the page
//            is never put on the public internet (no Funnel).
import Foundation

struct Tailscale {
    enum Answer: Equatable { case address(String), problem(String, link: String?) }
    /// What still has to be done before the phone page can get an address.
    struct Readiness: Equatable {
        var installed = false, connected = false, secure = false
        var isReady: Bool { installed && connected && secure }
    }
    static let download = "https://tailscale.com/download"
    static let account = "https://login.tailscale.com/start"
    static let secureSetting = "https://login.tailscale.com/admin/dns"
    private static let places = ["/usr/local/bin/tailscale", "/opt/homebrew/bin/tailscale", "/Applications/Tailscale.app/Contents/MacOS/Tailscale"]
    private static let webPorts = [443, 10443, 10444]
    let program: String

    static func find(in places: [String] = places) -> Tailscale? {
        places.first { FileManager.default.isExecutableFile(atPath: $0) }.map(Tailscale.init)
    }
    /// Only looks; changes nothing in Tailscale.
    func readiness() -> Readiness {
        let status = json(["status", "--json"], timeout: 5)
        let connected = status?["BackendState"] as? String == "Running"
        return Readiness(installed: true, connected: connected, secure: connected && (status?["CertDomains"] as? [String])?.isEmpty == false)
    }
    /// Takes seconds; call it away from the main thread.
    func publish(port: Int) -> Answer {
        guard let status = json(["status", "--json"]), status["BackendState"] as? String == "Running",
              let own = status["Self"] as? [String: Any], let name = (own["DNSName"] as? String)?.trimmingCharacters(in: ["."]), !name.isEmpty else {
            return .problem(L("Tailscale is not connected. Open Tailscale and sign in."), link: nil)
        }
        guard let served = json(["serve", "status", "--json"]) else { return .problem(L("Tailscale does not answer. Is it up to date?"), link: Self.download) }
        let ready = Self.webPorts.first { Self.target(served, name, $0) == Self.address(port) }
        guard let web = ready ?? Self.webPorts.first(where: { Self.isFree(served, $0) }) else {
            return .problem(L("Tailscale already uses its web addresses for other things."), link: nil)
        }
        if ready == nil {
            let result = Command.run(program, ["serve", "--bg", "--yes", "--https=\(web)", Self.address(port)], timeout: 25)
            guard let now = json(["serve", "status", "--json"]), Self.target(now, name, web) == Self.address(port) else {
                let link = result?.output.range(of: "https://login\\.tailscale\\.com/[A-Za-z0-9/?=&._-]+", options: .regularExpression).map { String(result!.output[$0]) }
                return .problem(L("Tailscale has to allow secure web addresses once. Open its settings, switch on HTTPS and try again."),
                                link: link ?? Self.secureSetting)
            }
        }
        return .address("https://" + name + (web == 443 ? "" : ":\(web)"))
    }
    /// Removes only the entry that points to our own port.
    func withdraw(port: Int, timeout: TimeInterval = 10) {
        guard let served = json(["serve", "status", "--json"], timeout: timeout), let web = served["Web"] as? [String: Any] else { return }
        for host in web.keys {
            guard let number = host.split(separator: ":").last.flatMap({ Int($0) }), Self.webPorts.contains(number),
                  Self.target(served, String(host.dropLast("\(number)".count + 1)), number) == Self.address(port) else { continue }
            _ = Command.run(program, ["serve", "--https=\(number)", "off"], timeout: timeout)
        }
    }

    private static func address(_ port: Int) -> String { "http://127.0.0.1:\(port)" }
    private static func isFree(_ served: [String: Any], _ web: Int) -> Bool { (served["TCP"] as? [String: Any])?["\(web)"] == nil }
    private static func target(_ served: [String: Any], _ name: String, _ web: Int) -> String? {
        let host = (served["Web"] as? [String: Any])?["\(name):\(web)"] as? [String: Any]
        let handlers = host?["Handlers"] as? [String: Any]
        return (handlers?["/"] as? [String: Any])?["Proxy"] as? String
    }
    private func json(_ arguments: [String], timeout: TimeInterval = 10) -> [String: Any]? {
        guard let result = Command.run(program, arguments, timeout: timeout), result.status == 0 else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(result.output.utf8))) as? [String: Any]
    }
}
