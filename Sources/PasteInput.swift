// --- Module Summary ---
// What: Offer one text on the pasteboard for a single paste and put the previous contents back afterwards.
// Connects to: BlindTarget.swift (sends ⌘V) and tests/PasteChecks.swift.
// Phase: 11 — implementation 2026-12-22.
// Decisions: B25; only with standing pasteboard permission, so existing contents are never lost silently.
//            The text is supplied on request: no request means that the app did not paste.
import AppKit

final class PasteInput: NSObject, NSPasteboardItemDataProvider {
    enum Outcome { case pasted, ignored }
    /// Clipboard managers that follow nspasteboard.org skip contents with these markers.
    private static let markers = ["org.nspasteboard.TransientType", "org.nspasteboard.ConcealedType"]
    private let board: NSPasteboard
    private let patience: TimeInterval
    private let restoreDelay: TimeInterval
    private var text = ""
    private var saved: [NSPasteboardItem] = []
    private var ownChange = 0
    private var completion: ((Outcome) -> Void)?

    init(board: NSPasteboard = .general, patience: TimeInterval = 1.5, restoreDelay: TimeInterval = 0.5) {
        self.board = board; self.patience = patience; self.restoreDelay = restoreDelay
    }
    /// macOS asks before an app may read existing contents; without "always allow" we would interrupt every dictation.
    static var allowed: Bool {
        guard #available(macOS 15.4, *) else { return true }
        return NSPasteboard.general.accessBehavior == .alwaysAllow
    }
    /// A deliberate read makes macOS show its question and list this app in System Settings.
    static func requestAccess() { _ = NSPasteboard.general.string(forType: .string) }

    /// The caller must not make blocking calls to the receiving app before completion: that app waits for our text.
    func offer(_ text: String, sendPaste: () -> Bool, completion: @escaping (Outcome) -> Void) {
        self.text = text
        self.completion = completion
        saved = Self.copies(of: board.pasteboardItems ?? [])
        let item = NSPasteboardItem()
        item.setDataProvider(self, forTypes: [.string])
        for marker in Self.markers { item.setData(Data(), forType: NSPasteboard.PasteboardType(marker)) }
        board.prepareForNewContents(with: .currentHostOnly)
        let offered = board.writeObjects([item])
        ownChange = board.changeCount
        guard offered, sendPaste() else { restore(); finish(.ignored); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + patience) { [self] in
            if waiting { restore(); finish(.ignored) }
        }
    }
    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        item.setString(text, forType: type)
        guard waiting else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay) { [self] in restore() }
        DispatchQueue.main.async { [self] in finish(.pasted) }
    }
    private var waiting: Bool { completion != nil }
    private func finish(_ outcome: Outcome) {
        let callback = completion
        completion = nil
        callback?(outcome)
    }
    /// Anything copied in the meantime is newer than what we saved and stays.
    private func restore() {
        guard board.changeCount == ownChange else { return }
        board.clearContents()
        if !saved.isEmpty { board.writeObjects(saved) }
        saved = []
    }
    private static func copies(of items: [NSPasteboardItem]) -> [NSPasteboardItem] {
        items.map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
    }
}
