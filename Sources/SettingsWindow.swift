// --- Module Summary ---
// What: One ordinary macOS settings window with the pages General, Dictations, Model, Phone and About.
// Connects to: main.swift (opens and relabels), SettingsModel.swift, SettingsTabs.swift, HistoryTab.swift, PhoneTab.swift and SettingsProof.swift.
// Phase: 15 — phone page 2026-12-22 (phase 14 base 2026-12-22).
// Decisions: B29; unlike the strip this window takes focus, because someone types and chooses in it.
import SwiftUI

/// Gives each button in the toolbar the room of its longest name, so the row stays put when the language changes (B32).
private final class SteadyTabs: NSTabViewController {
    override func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                          willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = super.toolbar(toolbar, itemForItemIdentifier: identifier, willBeInsertedIntoToolbar: flag)
        if let index = tabViewItems.firstIndex(where: { ($0.identifier as? String) == identifier.rawValue }),
           let page = SettingsWindow.Page(rawValue: index) {
            item?.possibleLabels = Set(Interface.available.map { Interface.text(page.key, in: $0) })
        }
        return item
    }
}
final class SettingsWindow {
    enum Page: Int, CaseIterable {
        case general, history, model, phone, about
        static let keys = ["General", "Dictations", "Model", "Phone", "About"]
        var key: String { Self.keys[rawValue] }
        var title: String { L(key) }
        var symbol: String { ["gearshape", "text.bubble", "waveform", "iphone", "heart"][rawValue] }
    }
    private static let size = NSSize(width: 560, height: 500)
    let window: NSWindow
    private let model: SettingsModel
    private let phone: PhoneSettings
    private let pages = SteadyTabs()

    init(model: SettingsModel, phone: PhoneSettings) {
        self.model = model; self.phone = phone
        pages.tabStyle = .toolbar
        for page in Page.allCases {
            let item = NSTabViewItem(viewController: NSHostingController(rootView: AnyView(EmptyView())))
            item.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil)
            item.identifier = "\(page)"
            pages.addTabViewItem(item)
        }
        window = NSWindow(contentViewController: pages)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        relabel()
        window.setContentSize(Self.size)
        window.center()
    }
    /// Builds the pages again, so every text is in the language chosen now.
    func relabel() {
        for (page, item) in zip(Page.allCases, pages.tabViewItems) {
            item.label = page.title
            item.viewController?.title = page.title
            (item.viewController as? NSHostingController<AnyView>)?.rootView = view(page)
        }
        window.title = Page(rawValue: pages.selectedTabViewItemIndex)?.title ?? ""
    }
    private func view(_ page: Page) -> AnyView {
        let content: AnyView
        switch page {
        case .general: content = AnyView(GeneralTab(model: model))
        case .history: content = AnyView(HistoryTab(model: model))
        case .model: content = AnyView(ModelTab(model: model))
        case .phone: content = AnyView(PhoneTab(phone: phone, service: phone.service))
        case .about: content = AnyView(AboutTab())
        }
        return AnyView(content.frame(width: Self.size.width, height: Self.size.height).id(Interface.code))
    }
    func select(_ page: Page) { pages.selectedTabViewItemIndex = page.rawValue }
    func show(_ page: Page) {
        model.refresh()
        select(page)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
