// --- Module Summary ---
// What: Decide what each request of the phone page gets: a page file, or after a key check an action on a recording.
// Connects to: PhoneServer.swift (network), PhoneStore.swift (files), resources/telefoon/ and tests/test_phone_server.py.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B23/B31; same paths, headers and field names as scripts/telefoon_ontvanger.py; every action needs the key.
import Foundation

struct PhoneRequest {
    let method: String
    let path: String
    let key: String
    let body: Data
}
struct PhoneResponse {
    let status: Int
    var headers: [String: String]
    let body: Data
    /// A wrong key is answered slowly, so guessing takes long.
    var delay: TimeInterval = 0
}
final class PhoneRoutes {
    private static let pages = [
        "/": ("index.html", "text/html; charset=utf-8"), "/teksten.js": ("teksten.js", "text/javascript; charset=utf-8"),
        "/app.js": ("app.js", "text/javascript; charset=utf-8"),
        "/opname.js": ("opname.js", "text/javascript; charset=utf-8"), "/sw.js": ("sw.js", "text/javascript; charset=utf-8"),
        "/manifest.webmanifest": ("manifest.webmanifest", "application/manifest+json"),
        "/icoon-192.png": ("icoon-192.png", "image/png"), "/icoon-512.png": ("icoon-512.png", "image/png")]
    private static let policy = "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; "
        + "img-src 'self'; connect-src 'self'; worker-src 'self'; manifest-src 'self'"
    private enum Action { case part(String, Int), complete(String), discard(String) }
    private let store: PhoneStore
    private let page: URL
    private let key: () -> String?
    private let refusalDelay: TimeInterval
    /// Called on the network queue for every request with the right key.
    var onKnownPhone: (() -> Void)?

    init(store: PhoneStore, page: URL, key: @escaping () -> String?, refusalDelay: TimeInterval = 0.5) {
        self.store = store; self.page = page; self.key = key; self.refusalDelay = refusalDelay
    }
    /// The largest body this path accepts, checked before anything is read.
    func limit(for path: String) -> Int {
        if case .part? = Self.action(path) { return store.maxPartBytes }
        return 1024
    }
    func answer(_ request: PhoneRequest) -> PhoneResponse {
        if request.method == "GET" {
            return request.path == "/api/status" ? guarded(request) { ["ok": true] } : file(request.path)
        }
        guard request.method == "POST", let action = Self.action(request.path) else { return Self.json(404, ["fout": "Unknown action."]) }
        return guarded(request) { [store] in
            switch action {
            case .part(let recording, let index):
                try store.storePart(recording, index: index, data: request.body)
                return ["ok": true]
            case .discard(let recording):
                try store.discard(recording)
                return ["ok": true]
            case .complete(let recording):
                guard let answer = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any], let count = answer["delen"] as? Int else {
                    throw PhoneStore.Refusal(status: 400, message: "The number of parts is missing.")
                }
                return ["opgeslagen": true, "seconden": (try store.complete(recording, count: count) * 10).rounded() / 10]
            }
        }
    }
    private static func action(_ path: String) -> Action? {
        let words = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard words.count >= 5, words[0].isEmpty, words[1] == "api", words[2] == "opname",
              words[3].range(of: "^[a-z0-9]{12,40}$", options: .regularExpression) != nil else { return nil }
        if words.count == 5, words[4] == "klaar" { return .complete(words[3]) }
        if words.count == 5, words[4] == "weg" { return .discard(words[3]) }
        guard words.count == 6, words[4] == "deel", words[5].range(of: "^[0-9]{1,5}$", options: .regularExpression) != nil,
              let index = Int(words[5]) else { return nil }
        return .part(words[3], index)
    }
    private func guarded(_ request: PhoneRequest, _ action: () throws -> [String: Any]) -> PhoneResponse {
        guard let expected = key() else { return Self.json(503, ["fout": "Not paired yet."]) }
        guard Self.same(request.key, expected) else {
            var refusal = Self.json(401, ["fout": "Wrong key."])
            refusal.delay = refusalDelay
            return refusal
        }
        onKnownPhone?()
        do { return Self.json(200, try action()) }
        catch let refusal as PhoneStore.Refusal {
            var answer: [String: Any] = ["fout": refusal.message]
            if let missing = refusal.missing { answer["ontbrekend"] = missing }
            return Self.json(refusal.status, answer)
        } catch {
            NSLog("Phone server: storing failed.")
            return Self.json(500, ["fout": "Storing on the Mac failed."])
        }
    }
    /// Takes equally long for every wrong key of the same length.
    private static func same(_ given: String, _ expected: String) -> Bool {
        let a = Array(given.utf8), b = Array(expected.utf8)
        return a.count == b.count && zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }
    private func file(_ path: String) -> PhoneResponse {
        guard let (name, kind) = Self.pages[path] else { return Self.json(404, ["fout": "Unknown page."]) }
        guard let data = try? Data(contentsOf: page.appendingPathComponent(name)) else { return Self.json(500, ["fout": "A page file is missing."]) }
        // sw.js on the phone only keeps answers with X-Dicteren.
        var headers = ["Content-Type": kind, "Cache-Control": "no-cache", "X-Dicteren": "1"]
        if name == "index.html" {
            headers["Content-Security-Policy"] = Self.policy
            headers["Permissions-Policy"] = "microphone=(self)"
        }
        return PhoneResponse(status: 200, headers: headers, body: data)
    }
    static func json(_ status: Int, _ answer: [String: Any]) -> PhoneResponse {
        PhoneResponse(status: status, headers: ["Content-Type": "application/json", "Cache-Control": "no-store"],
                      body: (try? JSONSerialization.data(withJSONObject: answer)) ?? Data())
    }
}
