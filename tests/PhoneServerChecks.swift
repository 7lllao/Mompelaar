// --- Module Summary ---
// What: Run the app's phone server on a free port for the contract tests, with small limits and a key from a file.
// Connects to: PhoneServer.swift, PhoneRoutes.swift, PhoneStore.swift and tests/test_phone_server.py.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B31; invented key and sound, never the Keychain.
import Foundation

@main enum PhoneServerChecks {
    static func main() throws {
        let args = CommandLine.arguments   // runtime, page, key file, port
        let store = try PhoneStore(base: URL(fileURLWithPath: args[1]), maxPartBytes: 64, maxParts: 4)
        let routes = PhoneRoutes(store: store, page: URL(fileURLWithPath: args[2]),
                                 key: { try? String(contentsOfFile: args[3], encoding: .utf8) }, refusalDelay: 0)
        let server = PhoneServer(routes: routes)
        server.start(port: Int(args[4])!) { result in
            if case .success(let port) = result { print(port) } else { print("busy") }
            fflush(stdout)
        }
        RunLoop.main.run()
    }
}
