// --- Module Summary ---
// What: Run one program for a limited time and return what it printed; read a port number from it, or find a free one.
// Connects to: Tailscale.swift, PhoneService.swift and tests/PhoneServiceChecks.swift.
// Phase: 15 — implementation 2026-12-22.
// Decisions: B31; never on the main thread, at most 64 KB of output, stopped when it takes too long.
import Foundation

struct Command {
    let status: Int32
    let output: String

    /// Returns nil when the program cannot start or does not finish in time.
    static func run(_ program: String, _ arguments: [String], timeout: TimeInterval) -> Command? {
        let child = Process(), pipe = Pipe(), lock = NSLock(), ended = DispatchSemaphore(value: 0)
        var output = Data()
        child.executableURL = URL(fileURLWithPath: program)
        child.arguments = arguments
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = pipe; child.standardError = pipe
        // A handler instead of reading to the end: something left running in the background may keep the pipe open.
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            lock.lock(); if output.count < 65_536 { output += data }; lock.unlock()
        }
        child.terminationHandler = { _ in ended.signal() }
        guard (try? child.run()) != nil else { return nil }
        let inTime = ended.wait(timeout: .now() + timeout) == .success
        if !inTime {
            child.terminate()
            if ended.wait(timeout: .now() + 1) != .success { kill(child.processIdentifier, SIGKILL) }
        }
        Thread.sleep(forTimeInterval: 0.05)   // the last output arrives just after the end
        pipe.fileHandleForReading.readabilityHandler = nil
        lock.lock(); defer { lock.unlock() }
        let text = String(decoding: output, as: UTF8.self)
        return inTime ? Command(status: child.terminationStatus, output: text) : nil
    }
}
enum PortNumber {
    static let allowed = 1024...65535
    /// Takes "PORT=8780" when the output has it, otherwise the last number that can be a port.
    static func read(_ output: String) -> Int? {
        func numbers(_ pattern: String) -> [Int] {
            guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
            return expression.matches(in: output, range: NSRange(output.startIndex..., in: output))
                .compactMap { Range($0.range(at: 1), in: output).flatMap { Int(output[$0]) } }.filter(allowed.contains)
        }
        return numbers("\\bPORT\\s*[=:]\\s*([0-9]{4,5})\\b").last ?? numbers("(?<![0-9.])([0-9]{4,5})(?![0-9.]*[0-9])").last
    }
    /// The first number from here on that no program on this Mac answers to.
    static func free(from first: Int) -> Int? { (first...min(first + 50, allowed.upperBound)).first { !isTaken($0) } }
    private static func isTaken(_ port: Int) -> Bool {
        let handle = socket(AF_INET, SOCK_STREAM, 0)
        guard handle >= 0 else { return false }
        defer { close(handle) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET); address.sin_port = in_port_t(port).bigEndian; address.sin_addr.s_addr = inet_addr("127.0.0.1")
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(handle, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
        }
    }
    /// The command is the user's own and runs with the user's own rights, like in Terminal.
    static func ask(_ command: String, timeout: TimeInterval = 15) throws -> Int {
        guard let result = Command.run("/bin/zsh", ["-lc", command], timeout: timeout) else {
            throw DictationFailure(L("The command for the port did not finish in time."))
        }
        guard result.status == 0 else { throw DictationFailure(L("The command for the port stopped with error %ld.", Int(result.status))) }
        guard let port = read(result.output) else { throw DictationFailure(L("The command for the port did not print a number between 1024 and 65535.")) }
        return port
    }
}
