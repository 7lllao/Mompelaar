// --- Module Summary ---
// What: Verify that one paste is offered, detected and followed by the previous pasteboard contents.
// Connects to: PasteInput.swift and test_paste.py.
// Phase: 11 — implementation 2026-12-22.
// Decisions: B25; a private pasteboard with synthetic text, never the real clipboard.
import AppKit

func require(_ condition: Bool, _ name: String) {
    if !condition { fputs("FAILED: \(name)\n", stderr); exit(1) }
}
func pump(_ seconds: TimeInterval) {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
}
/// The receiving app is another process; this reader plays that role.
func read(_ board: NSPasteboard) -> Process {
    let reader = Process()
    reader.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    reader.arguments = ["read", board.name.rawValue]
    reader.standardOutput = Pipe()
    do { try reader.run() } catch { require(false, "reader started") }
    return reader
}
func output(of reader: Process) -> String {
    String(decoding: (reader.standardOutput as! Pipe).fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
}
let mode = CommandLine.arguments[1]
if mode == "read" {
    print(NSPasteboard(name: .init(CommandLine.arguments[2])).string(forType: .string) ?? "", terminator: "")
    exit(0)
}
let board = NSPasteboard.withUniqueName()
defer { board.releaseGlobally() }
let previous = NSPasteboardItem()
let custom = NSPasteboard.PasteboardType("nl.zhaozhou.proef")
previous.setString("eerder gekopieerd", forType: .string)
previous.setData(Data([1, 2, 3]), forType: custom)
board.clearContents(); board.writeObjects([previous])
var outcomes: [PasteInput.Outcome] = []
var reader: Process?
PasteInput(board: board, patience: 1, restoreDelay: 0.2).offer("gedicteerde tekst", sendPaste: {
    if mode != "ignored" { reader = read(board) }
    return mode != "refused"
}, completion: { outcomes.append($0) })
if mode == "newer" {
    pump(0.15)
    board.clearContents(); board.setString("net gekopieerd", forType: .string)
}
pump(1.4)
require(outcomes.count == 1, "one outcome")
if mode == "ignored" || mode == "refused" { require(outcomes == [.ignored], "missing paste noticed") }
if mode == "pasted" { require(outcomes == [.pasted], "paste noticed"); require(output(of: reader!) == "gedicteerde tekst", "receiver got the text") }
require(board.string(forType: .string) == (mode == "newer" ? "net gekopieerd" : "eerder gekopieerd"), "clipboard afterwards")
if mode != "newer" { require(board.data(forType: custom) == Data([1, 2, 3]), "other formats restored") }
