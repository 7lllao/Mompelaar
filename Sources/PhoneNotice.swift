// --- Module Summary ---
// What: Strip under the dictation strip for phone recordings: recognising, text with a copy block, or failure with retry.
// Connects to: PhoneDictation.swift (states and callbacks), StripView.swift, LevelMeter.swift and FloatingPanel's window.
// Phase: 16 — ten lines and a scroll bar 2026-12-22 (phase 10 base 2026-12-16).
// Decisions: B23/B27/B36; never takes focus, so typing elsewhere continues; moves along when the strip above it grows.
import AppKit

private final class NoticeWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// A thin bar in the colours of the strip, without the light track of macOS.
private final class QuietScroller: NSScroller {
    override func draw(_ dirtyRect: NSRect) { drawKnob() }
    override func drawKnob() {
        let whole = rect(for: .knob), bar = NSRect(x: whole.midX - 2, y: whole.minY + 1, width: 4, height: max(4, whole.height - 2))
        PanelStyle.muted.setFill()
        NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2).fill()
    }
}

final class PhoneNotice: StripView {
    enum State { case recognising, ready(String), failed(String) }
    /// Enough to see which message it was; the rest is for whoever scrolls.
    private static let mostLines: CGFloat = 10
    private static let font = NSFont.systemFont(ofSize: 12)
    private(set) var scrolls = false
    var onCopy: (() -> Void)?
    var onClose: (() -> Void)?
    var onRetry: (() -> Void)?
    let panel: NSPanel
    private let strip: NSWindow
    private let wave = LevelMeter()
    private let icon = NSImageView()
    private let meta = NSTextField(labelWithString: "")
    private let close = NSButton(title: "×", target: nil, action: nil)
    private let scroll = NSScrollView()
    private let text = NSTextView()
    private var state = State.recognising

    init(below strip: NSWindow) {
        self.strip = strip
        let size = NSSize(width: Self.width, height: Self.row + Self.footer)
        panel = NoticeWindow(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init(frame: NSRect(origin: .zero, size: size))
        panel.isFloatingPanel = true; panel.hidesOnDeactivate = false; panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.contentView = self
        style()
        for view in [wave, scroll, icon, meta, close] { addSubview(view) }
        close.target = self; close.action = #selector(closed)
        action.target = self; action.action = #selector(acted)
        NotificationCenter.default.addObserver(self, selector: #selector(stripChanged), name: NSWindow.didResizeNotification, object: strip)
    }
    required init?(coder: NSCoder) { nil }

    private func style() {
        icon.image = NSImage(systemSymbolName: "iphone", accessibilityDescription: nil)
        icon.contentTintColor = PanelStyle.lime
        meta.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular); meta.textColor = PanelStyle.muted
        meta.lineBreakMode = .byTruncatingTail
        Self.footerButton(close); close.font = .systemFont(ofSize: 16, weight: .regular)
        text.isEditable = false; text.isSelectable = true; text.drawsBackground = false
        text.font = Self.font; text.textColor = PanelStyle.cream
        text.textContainerInset = .zero; text.textContainer?.lineFragmentPadding = 0
        scroll.documentView = text; scroll.drawsBackground = false; scroll.scrollerStyle = .legacy   // always in view, so a cut text is never a surprise
        scroll.borderType = .noBorder
        let bar = QuietScroller()
        bar.controlSize = .small; scroll.verticalScroller = bar
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSScrollView.didEndLiveScrollNotification, object: scroll)
    }
    override func layout() {
        super.layout()
        let width = bounds.width
        wave.frame = NSRect(x: Self.stringLeft, y: 7, width: width - Self.stringLeft - 12, height: 21)
        scroll.frame = NSRect(x: Self.textLeft, y: 7, width: textWidth, height: bodyHeight - 14)
        icon.frame = NSRect(x: 9, y: bodyHeight + 6, width: 12, height: 15)
        meta.frame = NSRect(x: 26, y: bodyHeight + 6, width: width - 60, height: 15)
        close.frame = NSRect(x: width - 30, y: bodyHeight + 2, width: 22, height: 20)
    }
    private var textWidth: CGFloat { Self.width - Self.textLeft - 7 }
    /// Returns the height for the text: whole lines, and at most ten. A longer text scrolls, beside its scroll bar.
    private func fill(_ value: String) -> CGFloat {
        text.string = value
        let line = text.layoutManager?.defaultLineHeight(for: Self.font) ?? 15
        let height = lay(textWidth), tallest = line * Self.mostLines
        scrolls = height > tallest
        scroll.hasVerticalScroller = scrolls; scroll.verticalLineScroll = line
        if scrolls { _ = lay(textWidth - NSScroller.scrollerWidth(for: .small, scrollerStyle: .legacy)) }
        text.scrollToBeginningOfDocument(nil)
        return min(tallest, height)
    }
    private func lay(_ textWidth: CGFloat) -> CGFloat {
        guard let manager = text.layoutManager, let container = text.textContainer else { return 0 }
        container.widthTracksTextView = false
        container.containerSize = NSSize(width: textWidth, height: .greatestFiniteMagnitude)
        text.isVerticallyResizable = true
        manager.ensureLayout(for: container)
        let height = ceil(manager.usedRect(for: container).height)
        text.frame = NSRect(x: 0, y: 0, width: textWidth, height: height)
        return height
    }
    func show(_ state: State, meta value: String, info detail: String, on screen: NSScreen?) {
        self.state = state
        meta.stringValue = value; meta.toolTip = detail
        icon.setAccessibilityLabel(L("From your phone"))
        close.toolTip = L("Close without copying"); close.setAccessibilityLabel(L("Close without copying"))
        var body = Self.row
        scrolls = false
        switch state {
        case .recognising:
            action.symbol = .busy; action.describe(L("Whisper is recognising the recording…"))
        case .ready(let words):
            action.symbol = .copy; action.describe(L("Copy and close"))
            body = max(Self.row, fill(words) + 14)
        case .failed(let message):
            action.symbol = .retry; action.describe(L("Try again"))
            body = max(Self.row, fill(message) + 14)
        }
        var recognising = false
        if case .recognising = state { recognising = true }
        wave.isHidden = !recognising; wave.setBusy(recognising); scroll.isHidden = recognising
        arrange(body: body, footer: true)
        place(on: screen)
        panel.orderFrontRegardless()
    }
    func hide() { wave.setBusy(false); panel.orderOut(nil) }
    /// Below the strip's own corner, leaving room for its footer; lower while a message makes the strip taller.
    private func place(on screen: NSScreen?) {
        guard let frame = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let above = max(Self.row + Self.footer, strip.isVisible ? strip.frame.height : 0)
        panel.setContentSize(NSSize(width: Self.width, height: preferredHeight))
        panel.setFrameOrigin(NSPoint(x: frame.maxX - Self.width - 12, y: frame.maxY - 12 - above - 8 - preferredHeight))
    }
    /// Comes to rest on whole lines, never on half a line.
    @objc private func scrolled() {
        let line = scroll.verticalLineScroll, clip = scroll.contentView
        clip.setBoundsOrigin(NSPoint(x: 0, y: (clip.bounds.origin.y / line).rounded() * line))
        scroll.reflectScrolledClipView(clip)
    }
    @objc private func stripChanged() { if panel.isVisible { place(on: panel.screen) } }
    @objc private func closed() { onClose?() }
    @objc private func acted() {
        if case .failed = state { onRetry?() } else { onCopy?() }
    }
}
