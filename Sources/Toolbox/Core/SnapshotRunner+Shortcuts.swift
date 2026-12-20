import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Keyboard Shortcuts hub.
    @discardableResult
    static func snapshotShortcutsHub(outURL: URL) -> NavigationState {
        let configManager = ConfigManager.shared

        let navShortcuts = NavigationState()
        navShortcuts.selection = .shortcuts
        navShortcuts.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 940, height: 1200),
            to: outURL.appendingPathComponent("shortcuts_hub.png")
        )

        // Changed shortcuts: toolbar "Reset N Changed…" chip and per-feature Reset buttons.
        let prevPortKillerShortcut = configManager.config.portKiller.shortcut
        let prevWindowSnapperForHub = configManager.config.windowSnapper
        configManager.config.portKiller.shortcut = ShortcutSpec(key: "j", modifiers: [.control, .option, .command])
        configManager.config.windowSnapper.hotKeys.leftHalf = ShortcutSpec(key: "h", modifiers: [.control, .option, .command])
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 940, height: 1200),
            to: outURL.appendingPathComponent("shortcuts_hub_changed.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 820, height: 2600),
            to: outURL.appendingPathComponent("shortcuts_hub_changed_minwidth.png")
        )
        configManager.config.portKiller.shortcut = prevPortKillerShortcut
        configManager.config.windowSnapper = prevWindowSnapperForHub

        // Scrolled down a long page: the floating Top button appears bottom-center.
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 940, height: 900),
            to: outURL.appendingPathComponent("shortcuts_hub_scrolled.png"),
            prepare: { scrollMainScrollView(in: $0, by: 1400) }
        )

        // Every state of the Shortcuts page toolbar controls, plus the floating Top button.
        let noop: () -> Void = {}
        saveViewSnapshot(
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    HubToggleChip(title: "Hide Disabled", isOn: .constant(false), help: "")
                    HubToggleChip(title: "Hide Disabled", isOn: .constant(true), help: "")
                    HubToggleChip(title: "Hide Disabled", isOn: .constant(false), isEnabled: false, help: "")
                }
                HStack(spacing: 12) {
                    HubButtonGroup(items: [
                        .init(id: "e", title: "Expand All", systemImage: "rectangle.expand.vertical", isEnabled: true, help: "", action: noop),
                        .init(id: "c", title: "Collapse All", systemImage: "rectangle.compress.vertical", isEnabled: false, help: "", action: noop)
                    ])
                    HubToolbarButton(title: "Reset 2 Changed…", systemImage: "arrow.counterclockwise", help: "", action: noop)
                    HubToolbarButton(title: "Reset to Defaults", systemImage: "arrow.counterclockwise", isEnabled: false, help: "", action: noop)
                }
                ScrollToTopButton(action: noop)
            }
            .padding(24)
            .background(Color(nsColor: .windowBackgroundColor)),
            size: NSSize(width: 620, height: 200),
            to: outURL.appendingPathComponent("shortcuts_hub_controls.png")
        )

        saveViewSnapshot(
            ShortcutPickerPopover(
                shortcut: configManager.config.clipboard.shortcut,
                defaultShortcut: ClipboardConfig().shortcut,
                sourceID: "clipboard",
                registrationKey: "clipboard.toggle",
                accentColor: .teal,
                onChange: { _ in },
                onStartRecording: {},
                onDismiss: {}
            )
            .background(Color(nsColor: .windowBackgroundColor)),
            size: NSSize(width: 352, height: 420),
            to: outURL.appendingPathComponent("shortcut_picker_popover.png")
        )

        return navShortcuts
    }
}
