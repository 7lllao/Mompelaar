// --- Module Summary ---
// What: Check port numbers, addresses, the imitation Tailscale and switching the phone page on and off.
// Connects to: Command.swift, Tailscale.swift, PhoneService.swift and tests/test_phone_service.py.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B31; never calls the real Tailscale and never opens the Keychain.
import Foundation

func check(_ condition: Bool, _ name: String) {
    if !condition { fputs("FAILED: \(name)\n", stderr); exit(1) }
}
@main enum PhoneServiceChecks {
    static func main() throws {
        let args = CommandLine.arguments
        switch args[1] {
        case "ports": ports()
        case "addresses": addresses()
        case "order": order()
        case "readiness":
            let now = Tailscale.find(in: [args[2]])?.readiness() ?? .init()
            print(now.installed, now.connected, now.secure)
        case "typed": try typed(URL(fileURLWithPath: args[2]))
        case "tailscale": tailscale(args[2])
        case "service": try service(URL(fileURLWithPath: args[2]), fake: args[3], page: URL(fileURLWithPath: args[4]))
        default: exit(2)
        }
    }
    static func ports() {
        let examples: [(String, Int?)] = [
            ("OK — dicteren heeft al gereserveerd: poort 8780 (doel van 2026); HOST=127.0.0.1 PORT=8780\nIndex: /x/9999.html", 8780),
            ("8795\n", 8795), ("port: 4000", 4000), ("listening on 127.0.0.1:5000", 5000), ("version 1.10.2024", nil),
            ("80", nil), ("70000", nil), ("", nil), ("PORT=22", nil), ("1234567", nil)]
        for (text, port) in examples { check(PortNumber.read(text) == port, "read \(text)") }
        check((try? PortNumber.ask("echo PORT=8123")) == 8123, "command")
        let other = Process(); other.executableURL = URL(fileURLWithPath: "/usr/bin/nc"); other.arguments = ["-lk", "127.0.0.1", "47811"]
        try? other.run(); Thread.sleep(forTimeInterval: 0.3)
        check(PortNumber.free(from: 47811) == 47812 && PortNumber.free(from: 47812) == 47812, "skips a number in use")
        other.terminate()
        check((try? PortNumber.ask("echo PORT=8123; exit 3")) == nil, "failing command")
        check((try? PortNumber.ask("no-such-program-here")) == nil, "unknown command")
        let start = Date()
        check((try? PortNumber.ask("sleep 30; echo 8123", timeout: 0.5)) == nil && Date().timeIntervalSince(start) < 4, "slow command is stopped")
        check((try? PortNumber.ask("sleep 5 & echo 8124")) == 8124 && Date().timeIntervalSince(start) < 6, "background work does not block")
        print("ports passed")
    }
    static func typed(_ root: URL) throws {
        let store = PreferenceStore(url: root.appendingPathComponent("settings.json"))
        let service = PhoneService(store: store, base: root, page: root, key: { throw DictationFailure("no key") }, tailscale: { nil })
        let page = PhoneSettings(store: store, service: service, key: { "key" })
        func refused(_ name: String) {
            page.turn(true)
            check(page.problem != nil && !page.isOn && !store.values.phoneOn && service.state == .off, name)
        }
        for number in ["80", "", "abc", "99999", "-1"] { page.port = number; refused("port \(number)") }
        page.port = " 8800 "; page.fromCommand = true; page.command = "  "; refused("empty command")
        page.fromCommand = false; page.useTailscale = false; refused("no address")
        page.address = "file:///etc"; refused("wrong address")
        page.address = "dictate.example.com"
        page.turn(true)
        check(page.problem == nil && page.isOn && store.values.port == 8800 && store.values.ownAddress == "https://dictate.example.com", "accepted")
        page.turn(false)
        check(!page.isOn && !store.values.phoneOn && service.state == .off && store.values.port == 8800, "off keeps the choices")
        print("typed passed")
    }
    static func order() {
        func walk(_ first: IntroPage, guideOnly: Bool) -> [IntroPage] {
            var pages = [first]
            while let next = pages.last!.next(guideOnly: guideOnly) { pages.append(next) }
            return pages
        }
        check(walk(.welcome, guideOnly: false) == IntroPage.allCases, "every page in order")
        check(walk(.link, guideOnly: true) == [.link, .port, .pair], "from the settings only the phone")
        check(IntroPage.ready.previous(guideOnly: false, phoneOn: false) == .phone && IntroPage.ready.previous(guideOnly: false, phoneOn: true) == .pair, "back from ready")
        check(IntroPage.welcome.previous(guideOnly: false, phoneOn: false) == nil && IntroPage.link.previous(guideOnly: true, phoneOn: false) == nil, "no page before the first")
        for page in IntroPage.allCases { check(IntroPage.dots(guideOnly: false).contains(page.dot(guideOnly: false)), "a dot for \(page)") }
        print("order passed")
    }
    static func addresses() {
        check(PhoneAddress.tidy(" dictate.example.com/ ") == "https://dictate.example.com", "domain")
        check(PhoneAddress.tidy("192.168.1.20:8443") == "https://192.168.1.20:8443", "ip address")
        check(PhoneAddress.tidy("http://192.168.1.20") == "http://192.168.1.20", "http is kept, so it can be explained")
        check(!PhoneAddress.allowsMicrophone("http://192.168.1.20") && PhoneAddress.allowsMicrophone("https://a.b"), "microphone")
        for wrong in ["file:///etc", "javascript://x", "a b c", "https://"] { check(PhoneAddress.tidy(wrong) == nil, "refuse \(wrong)") }
        check(PhoneAddress.tidy("") == "", "empty")
        print("addresses passed")
    }
    static func tailscale(_ fake: String) {
        check(Tailscale.find(in: ["/nowhere/tailscale"]) == nil, "not installed")
        guard let program = Tailscale.find(in: ["/nowhere", fake]) else { check(false, "find"); return }
        switch program.publish(port: 8795) {
        case .address(let address): print(address); program.withdraw(port: 8795)
        case .problem(_, let link): print("problem", link ?? "-")
        }
    }
    static func service(_ root: URL, fake: String, page: URL) throws {
        let store = PreferenceStore(url: root.appendingPathComponent("settings.json"))
        let service = PhoneService(store: store, base: root.appendingPathComponent("telefoon"), page: page, key: { "key" },
                                   tailscale: { Tailscale.find(in: [fake]) })
        func settled(_ name: String) -> PhoneService.State {
            let deadline = Date().addingTimeInterval(8)
            while service.state == .starting, Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
            check(service.state != .starting, name)
            return service.state
        }
        check(service.state == .off && !store.values.phoneOn, "off until switched on")
        let port = Int(CommandLine.arguments[5])!
        try store.change { $0.portFromCommand = true; $0.portCommand = "echo PORT=\(port)" }
        service.start()
        check(settled("tailscale") == .on(port: port, address: "https://mac.example.ts.net:10443"), "on through tailscale")
        func visit(_ key: String) {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/api/status")!); request.setValue(key, forHTTPHeaderField: "X-Sleutel")
            var answered = false
            URLSession.shared.dataTask(with: request) { _, _, _ in DispatchQueue.main.async { answered = true } }.resume()
            let deadline = Date().addingTimeInterval(5)
            while !answered, Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        }
        visit("wrong"); check(!service.phoneSeen, "a wrong key is not a paired phone")
        visit("key"); check(service.phoneSeen, "a phone with the key is noticed")
        try store.change { $0.useTailscale = false; $0.ownAddress = "https://dictate.example.com" }
        service.start()   // on the same port again: a restart must not find its own port busy
        check(settled("own address") == .on(port: port, address: "https://dictate.example.com"), "on through own address")
        let second = PhoneService(store: store, base: root.appendingPathComponent("telefoon"), page: page, key: { "key" }, tailscale: { nil })
        second.start()
        let deadline = Date().addingTimeInterval(8)
        while second.state == .starting, Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        if case .problem = second.state {} else { check(false, "busy port is a problem, not a crash") }
        try store.change { $0.portCommand = "exit 1" }
        service.start()
        if case .problem = settled("bad command") {} else { check(false, "bad command is a problem") }
        service.stop()
        check(service.state == .off, "off")
        service.shutdown()
        print("service passed")
    }
}
