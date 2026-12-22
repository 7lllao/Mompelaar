// --- Module Summary ---
// What: The shared shape of the small strip: a coral action block, a body beside it and an optional footer row.
// Connects to: PanelContent.swift (dictation), PhoneNotice.swift (phone text) and PanelStyle.swift.
// Phase: 13 — implementation 2026-12-22.
// Decisions: B27 and docs/ontwerp/klein-paneel-ontwerp.html, direction 1; fixed width, height follows the content.
import AppKit

class StripView: NSView {
    static let width: CGFloat = 216
    static let row: CGFloat = 36
    static let footer: CGFloat = 26
    static let block: CGFloat = 38
    static let textLeft: CGFloat = block + 9
    /// The string of the level meter is tied to the coral block.
    static let stringLeft: CGFloat = block + 1.5
    let action = PanelAction()
    var onResize: (() -> Void)?
    private(set) var bodyHeight = StripView.row
    private(set) var showsFooter = false
    var preferredHeight: CGFloat { bodyHeight + (showsFooter ? Self.footer : 0) }
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; layer?.cornerRadius = 9; layer?.masksToBounds = true
        layer?.borderWidth = 1.5; layer?.borderColor = PanelStyle.rim.cgColor
        layer?.backgroundColor = PanelStyle.forest.cgColor
        addSubview(action)
    }
    required init?(coder: NSCoder) { nil }
    func arrange(body: CGFloat, footer: Bool) {
        let changed = body != bodyHeight || footer != showsFooter
        bodyHeight = body; showsFooter = footer
        needsLayout = true; needsDisplay = true
        if changed { onResize?() }
    }
    override func layout() {
        super.layout()
        action.frame = NSRect(x: 0, y: 0, width: Self.block, height: bodyHeight)
    }
    override func draw(_ dirtyRect: NSRect) {
        PanelStyle.rim.setFill()
        NSRect(x: Self.block, y: 0, width: 1.5, height: bodyHeight).fill()
        if showsFooter { NSRect(x: 0, y: bodyHeight, width: bounds.width, height: 1).fill() }
    }
    static func footerButton(_ button: NSButton) {
        button.isBordered = false; button.contentTintColor = PanelStyle.muted
    }
}
