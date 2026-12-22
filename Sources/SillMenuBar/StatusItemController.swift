import AppKit
import SwiftUI
import SillHostCore
import StreamProtocol

/// One line of the status menu, as data. `MenuBuilder` makes the list, the status item turns it
/// into NSMenuItems, and the previews hook prints it to menu.txt, so the three cannot disagree.
struct MenuEntry: Equatable {
    enum Kind: Equatable { case item, separator, heading }
    enum Action: Equatable {
        case none
        case allowScreenRecording, allowAccessibility
        /// Every session ends kindly, and its device goes home.
        case disconnect
        /// Absolute, not a toggle: each sets what the item offered when the menu was built. A device can change the
        /// setting while the menu is open, which does not rebuild its submenus.
        case setQuality(Int), setResolution(CGFloat)
        case showSettings, quit
        /// Settings on one tab; the plain `showSettings` stays for ⌘,. (Swift allows no second case named
        /// `showSettings`.)
        case showSettingsTab(SettingsTab)
        /// Pair a Device…: a pairing window, or the open one brought forward.
        case showPairing
        /// "‹device› Wants to Pair": the window that shows its code brought forward, else one
        /// opened on the Mac, asked by that device.
        case showPairingRequest(name: String, showing: Bool)
    }

    var kind: Kind
    var title = ""
    var subtitle: String?
    /// An SF Symbol in front. Every item of the menu itself has one, so the titles line up; a submenu's have none.
    var symbol: String?
    var checked = false
    var enabled = true
    /// Something needs the person: its symbol is the system's yellow sign.
    var attention = false
    /// ⌘ plus this key.
    var key = ""
    var action: Action = .none
    var children: [MenuEntry] = []

    static let separator = MenuEntry(kind: .separator)
}

/// The status menu, top to bottom: what is happening, what needs the person (only when something does), Disconnect
/// (only while a device is connected), Pair a Device…, Quality, Settings… and Quit. Seven items at most with nothing
/// wrong. Everything else is in Settings. Commands are in title case; the first line, which is a sentence about now, is not.
enum MenuBuilder {
    static func entries(presentation p: StatusPresentation, config: HostConfig) -> [MenuEntry] {
        // A click goes to Settings › Devices, where the same thing is told in full. Enabled for that reason and another:
        // a disabled item is drawn dim, and this is the line people open the menu to read.
        var menu = [MenuEntry(kind: .item, title: p.state.title, subtitle: p.state.detail, symbol: p.state.symbol,
                              attention: p.state.needsPerson, action: .showSettingsTab(.devices))]
        for a in p.attention {
            let action: MenuEntry.Action = switch a.action {
            case .allowScreenRecording: .allowScreenRecording
            case .allowAccessibility: .allowAccessibility
            case .showDevices: .showSettingsTab(.devices)
            case .showStreaming: .showSettingsTab(.streaming)
            case .pairingRequest(let name, let showing): .showPairingRequest(name: name, showing: showing)
            }
            menu.append(MenuEntry(kind: .item, title: a.title, subtitle: a.subtitle, attention: true, action: action))
        }
        menu.append(.separator)
        if p.devices > 0 {
            menu.append(MenuEntry(kind: .item, title: p.devices == 1 ? "Disconnect" : "Disconnect All Devices", symbol: "xmark.circle",
                                  action: .disconnect))
        }
        menu.append(MenuEntry(kind: .item, title: "Pair a Device…", symbol: "qrcode", enabled: p.canPair, action: .showPairing))
        menu.append(quality(config))
        menu.append(MenuEntry(kind: .item, title: "Settings…", symbol: "gearshape", key: ",", action: .showSettings))
        menu.append(.separator)
        menu.append(MenuEntry(kind: .item, title: "Quit Ship", symbol: "power", key: "q", action: .quit))
        return menu
    }

    /// Quality ▸: the presets and the two resolutions, checked at what a device's stream runs at (`HostConfig.quality`,
    /// `resolution`), which is what a pick sets.
    private static func quality(_ config: HostConfig) -> MenuEntry {
        var items: [MenuEntry] = QualityPreset.allCases.map { preset in
            MenuEntry(kind: .item, title: preset.title, checked: config.quality == preset.rawValue, action: .setQuality(preset.rawValue))
        }
        if QualityPreset(rawValue: config.quality) == nil {
            items.append(MenuEntry(kind: .item, title: QualityPreset.title(forBitrate: config.quality), checked: true, enabled: false))
        }
        items += [.separator, MenuEntry(kind: .heading, title: "Resolution"),
                  MenuEntry(kind: .item, title: "Retina", checked: config.resolution >= 1.5, action: .setResolution(2)),
                  MenuEntry(kind: .item, title: "Standard", checked: config.resolution < 1.5, action: .setResolution(1))]
        return MenuEntry(kind: .item, title: "Quality", subtitle: QualityPreset.shortTitle(bitrate: config.quality, captureScale: Double(config.resolution)),
                         symbol: "slider.horizontal.3", children: items)
    }

    /// The live menu for `model` as it would open now (the status item's rebuild, and
    /// -SillPrintMenuAfter).
    @MainActor
    static func entries(for model: AppModel) -> [MenuEntry] {
        entries(presentation: model.presentation, config: model.settings.config)
    }

    /// The menu as text, for the previews: "✓" checked, "⚠" attention, "(off)" disabled.
    static func dump(_ entries: [MenuEntry], indent: String = "") -> String {
        var out = ""
        for e in entries {
            switch e.kind {
            case .separator:
                out += indent + "────────\n"
            case .heading:
                out += indent + "  [\(e.title)]\n"
            case .item:
                let mark = e.attention ? "⚠ " : (e.checked ? "✓ " : "  ")
                var line = indent + mark + e.title
                if !e.key.isEmpty { line += "  ⌘" + e.key.uppercased() }
                if !e.enabled { line += "  (off)" }
                if let s = e.subtitle { line += "  — \(s)" }
                out += line + (e.children.isEmpty ? "\n" : " ▸\n")
                if !e.children.isEmpty { out += dump(e.children, indent: indent + "    ") }
            }
        }
        return out
    }
}

/// The menu bar item and its menu, a plain NSMenu: the system draws it, reads it to VoiceOver and
/// drives it from the keyboard. It is rebuilt each time it opens (permissions re-read first), and its
/// lines follow the host while it is open. Every control only sets `model.settings.config`, the one
/// path to the coordinator.
///
/// Its actions are AppKit target/action, the one safe place to start what may run a modal loop
/// (NSApp.terminate): see AppDelegate.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private let menu = NSMenu()
    private let model: AppModel
    private var glyph: GlyphState?
    private var menuOpen = false
    /// What the menu shows now, so an open one changes only where something did.
    private var shown: [MenuEntry] = []

    init(model: AppModel) {
        self.model = model
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        item.autosaveName = "SillStatusItem"
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        show(model.presentation)
    }

    /// The glyph, tooltip and accessibility label for a new presentation, and the menu's lines while it is open.
    func show(_ p: StatusPresentation) {
        guard let button = item.button else { return }
        if glyph != p.glyph {
            glyph = p.glyph
            button.image = StatusGlyph.image(p.glyph)
        }
        button.toolTip = p.tooltip
        button.setAccessibilityLabel(p.accessibilityLabel)
        if menuOpen { follow() }
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        model.permissions.refresh()
        // The macOS firewall asked again (FirewallCheck: read-only, a few ms, off the main thread), so
        // a block that came after launch (a Deny in the firewall's own prompt, Block all incoming
        // connections turned on) is told where the user looks when devices can't connect: the glyph and
        // the menu's line as soon as it answers.
        model.coordinator?.checkFirewall()
        rebuild()
    }

    func menuWillOpen(_ menu: NSMenu) { menuOpen = true }
    func menuDidClose(_ menu: NSMenu) { menuOpen = false }

    private func rebuild() {
        shown = MenuBuilder.entries(for: model)
        Self.fill(menu, with: shown, target: self, action: #selector(menuAction(_:)))
    }

    /// The host changed while the menu is open. The same lines with other words are changed in place, under the
    /// pointer; only a line that came or went (a device joined) builds the menu again.
    private func follow() {
        let next = MenuBuilder.entries(for: model)
        guard next != shown else { return }
        guard next.count == shown.count, zip(next, shown).allSatisfy({ $0.kind == $1.kind && $0.action == $1.action && $0.children == $1.children }) else {
            rebuild()
            return
        }
        for (i, e) in next.enumerated() where e != shown[i] && e.kind == .item { Self.dress(menu.items[i], as: e) }
        shown = next
    }

    /// Builds `menu` from the entries (the previews' menu too, which has no target).
    static func fill(_ menu: NSMenu, with entries: [MenuEntry], target: AnyObject?, action: Selector?) {
        menu.removeAllItems()
        for e in entries {
            switch e.kind {
            case .separator: menu.addItem(.separator())
            case .heading: menu.addItem(.sectionHeader(title: e.title))
            case .item:
                let menuItem = NSMenuItem(title: e.title, action: e.action == .none ? nil : action, keyEquivalent: e.key)
                menuItem.target = target
                menuItem.representedObject = e.action
                dress(menuItem, as: e)
                if !e.children.isEmpty {
                    let submenu = NSMenu(title: e.title)
                    submenu.autoenablesItems = false
                    fill(submenu, with: e.children, target: target, action: action)
                    menuItem.submenu = submenu
                }
                menu.addItem(menuItem)
            }
        }
    }

    private static func dress(_ menuItem: NSMenuItem, as e: MenuEntry) {
        menuItem.title = e.title
        menuItem.state = e.checked ? .on : .off
        menuItem.isEnabled = e.enabled
        if #available(macOS 14.4, *) { menuItem.subtitle = e.subtitle } else { menuItem.toolTip = e.subtitle }
        if e.attention {
            let image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Needs attention")?
                .withSymbolConfiguration(.preferringMulticolor())
            image?.isTemplate = false
            menuItem.image = image
        } else {
            menuItem.image = e.symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        }
    }

    @objc private func menuAction(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? MenuEntry.Action else { return }
        switch action {
        case .none: break
        case .allowScreenRecording: model.permissions.requestScreenRecording()
        case .allowAccessibility: model.permissions.requestAccessibility()
        case .disconnect: model.coordinator?.disconnectDevices()
        case .setQuality(let bitrate): model.settings.config.quality = bitrate
        case .setResolution(let scale): model.settings.config.resolution = scale
        case .showSettings: model.showSettings?(nil)
        case .showSettingsTab(let tab): model.showSettings?(tab)
        case .showPairing: model.pairDevice()
        case .showPairingRequest(let name, let showing): model.showPairingRequest(name: name, showing: showing)
        case .quit: NSApp.terminate(nil)
        }
    }
}
