// --- Module Summary ---
// What: A small web server for the phone page that only listens on this Mac itself (127.0.0.1).
// Connects to: PhoneRoutes.swift (answers), PhoneService.swift (starts and stops) and tests/test_phone_server.py.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B31; Apple's Network framework, one request per connection, fixed limits on size, time and number.
//            Tailscale or another web server in front adds https, which phones need for the microphone.
import Foundation
import Network

final class PhoneServer {
    private static let headerLimit = 16_384, maxConnections = 32, patience: TimeInterval = 30
    private static let reasons = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 404: "Not Found", 409: "Conflict", 411: "Length Required",
                                  413: "Payload Too Large", 500: "Internal Server Error", 503: "Service Unavailable"]
    private let routes: PhoneRoutes
    private let queue = DispatchQueue(label: "phone-server", qos: .userInitiated)
    private var listener: NWListener?
    private var open: [ObjectIdentifier: NWConnection] = [:]

    init(routes: PhoneRoutes) { self.routes = routes }

    /// Reports once on the main queue: the port it listens on, or why it does not. Port 0 takes a free one.
    func start(port: Int, ready: @escaping (Result<Int, Error>) -> Void) {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? .any)
        var report: ((Result<Int, Error>) -> Void)? = ready
        func tell(_ result: Result<Int, Error>) {
            let once = report; report = nil
            DispatchQueue.main.async { once?(result) }
        }
        do {
            let listener = try NWListener(using: parameters)
            self.listener = listener
            listener.newConnectionHandler = { [weak self] in self?.accept($0) }
            listener.stateUpdateHandler = { [weak listener] state in
                switch state {
                case .ready: tell(.success(Int(listener?.port?.rawValue ?? 0)))
                case .failed(let error), .waiting(let error): listener?.cancel(); tell(.failure(error))
                default: break
                }
            }
            listener.start(queue: queue)
        } catch { tell(.failure(error)) }
    }
    func stop() {
        listener?.cancel(); listener = nil
        queue.async { [self] in open.values.forEach { $0.cancel() }; open = [:] }
    }

    private func accept(_ connection: NWConnection) {
        guard open.count < Self.maxConnections else { connection.cancel(); return }
        let id = ObjectIdentifier(connection)
        open[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.open[id] = nil
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + Self.patience) { [weak connection] in connection?.cancel() }
        receive(connection, Data())
    }
    private func receive(_ connection: NWConnection, _ received: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, ended, error in
            guard let self = self else { return }
            let all = received + (data ?? Data())
            if self.handle(connection, all) { return }
            if ended || error != nil { connection.cancel() } else { self.receive(connection, all) }
        }
    }
    /// Returns false while more of the request has to come in.
    private func handle(_ connection: NWConnection, _ received: Data) -> Bool {
        guard let end = received.range(of: Data("\r\n\r\n".utf8)) else {
            guard received.count > Self.headerLimit else { return false }
            send(connection, PhoneRoutes.json(400, ["fout": "Headers too large."])); return true
        }
        let lines = String(decoding: received[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let words = lines[0].split(separator: " ").map(String.init)
        guard words.count == 3, words[2].hasPrefix("HTTP/1.") else { send(connection, PhoneRoutes.json(400, ["fout": "Unreadable request."])); return true }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let path = String(words[1].prefix { $0 != "?" })
        var size = 0
        if words[0] == "POST" {
            guard let length = headers["content-length"], let announced = Int(length), announced >= 0 else {
                send(connection, PhoneRoutes.json(411, ["fout": "Length missing."])); return true
            }
            guard announced <= routes.limit(for: path) else { send(connection, PhoneRoutes.json(413, ["fout": "Request too large."])); return true }
            size = announced
        }
        let body = received[end.upperBound...]
        guard body.count >= size else { return false }
        send(connection, routes.answer(PhoneRequest(method: words[0], path: path, key: headers["x-sleutel"] ?? "", body: Data(body.prefix(size)))))
        return true
    }
    private func send(_ connection: NWConnection, _ response: PhoneResponse) {
        var head = "HTTP/1.1 \(response.status) \(Self.reasons[response.status] ?? "Error")\r\n"
        for (name, value) in response.headers { head += "\(name): \(value)\r\n" }
        head += "Content-Length: \(response.body.count)\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n"
        let message = Data(head.utf8) + response.body
        queue.asyncAfter(deadline: .now() + response.delay) {
            connection.send(content: message, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
