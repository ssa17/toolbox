import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// JSON config, support, Settings, menu bar and update dialog.
    static func snapshotAppPages(outURL: URL) {
        let navJSON = NavigationState()
        navJSON.selection = .jsonConfig
        navJSON.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navJSON),
            size: NSSize(width: 940, height: 660),
            to: outURL.appendingPathComponent("json_config.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navJSON),
            size: NSSize(width: 820, height: 680),
            to: outURL.appendingPathComponent("json_config_minwidth.png")
        )

        let navSupport = NavigationState()
        navSupport.selection = .support
        navSupport.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSupport),
            size: NSSize(width: 940, height: 840),
            to: outURL.appendingPathComponent("support.png")
        )
        saveViewSnapshot(
            ToolboxDialogSnapshotFrame { SupporterUnlockSheet(onCustomize: {}, onDismiss: {}) },
            size: NSSize(width: 520, height: 520),
            to: outURL.appendingPathComponent("supporter_unlock_sheet.png")
        )

        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let baseIcon = NSImage(contentsOf: icnsURL) {
            let supporterIcon = SupportState.makeSupporterDockIcon(from: baseIcon)
            saveViewSnapshot(
                Image(nsImage: supporterIcon)
                    .resizable()
                    .frame(width: 256, height: 256)
                    .padding(16),
                size: NSSize(width: 288, height: 288),
                to: outURL.appendingPathComponent("supporter_dock_icon.png")
            )
        }

        let navSettings = NavigationState()
        navSettings.selection = .settings
        navSettings.isSidebarVisible = true
        UpdateManager.shared.configureStateForTesting(
            isSparkleAvailable: true,
            isChecking: false,
            checkProgress: 0,
            pendingUpdateVersion: nil,
            lastCheckedAt: Date()
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSettings),
            size: NSSize(width: 940, height: 1800),
            to: outURL.appendingPathComponent("settings_up_to_date.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSettings),
            size: NSSize(width: 940, height: 900),
            to: outURL.appendingPathComponent("settings_scrolled.png"),
            prepare: { scrollMainScrollView(in: $0, by: 5000) }
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSettings),
            size: NSSize(width: 820, height: 1920),
            to: outURL.appendingPathComponent("settings_minwidth.png")
        )
        saveViewSnapshot(
            SettingsView(iconPickerInitiallyExpanded: true),
            size: NSSize(width: 940, height: 1000),
            to: outURL.appendingPathComponent("settings_icon_picker.png")
        )
        saveViewSnapshot(
            SettingsView(menuFeaturesInitiallyExpanded: true),
            size: NSSize(width: 940, height: 2600),
            to: outURL.appendingPathComponent("settings_menu_features.png")
        )

        UpdateManager.shared.configureStateForTesting(
            isSparkleAvailable: true,
            isChecking: true,
            checkProgress: 0.62,
            pendingUpdateVersion: nil,
            lastCheckedAt: Date().addingTimeInterval(-3600)
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSettings),
            size: NSSize(width: 940, height: 1720),
            to: outURL.appendingPathComponent("settings_checking.png")
        )

        UpdateManager.shared.configureStateForTesting(
            isSparkleAvailable: true,
            isChecking: false,
            checkProgress: 0,
            pendingUpdateVersion: "1.1",
            pendingUpdateSizeBytes: 3_420_000,
            lastCheckedAt: Date()
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSettings),
            size: NSSize(width: 940, height: 1720),
            to: outURL.appendingPathComponent("settings_update_available.png")
        )

        saveViewSnapshot(
            MenuBarPopoverView(onOpenDashboard: { _ in }, onClosePopover: { _ in }),
            size: NSSize(width: 340, height: 470),
            to: outURL.appendingPathComponent("menubar_update_available.png")
        )

        saveUpdateDialogSnapshot(to: outURL.appendingPathComponent("update_dialog.png"))

        UpdateManager.shared.configureStateForTesting(
            isSparkleAvailable: true,
            isChecking: false,
            checkProgress: 0,
            pendingUpdateVersion: nil,
            lastCheckedAt: nil
        )

        saveViewSnapshot(
            MenuBarPopoverView(onOpenDashboard: { _ in }, onClosePopover: { _ in }),
            size: NSSize(width: 340, height: 470),
            to: outURL.appendingPathComponent("menubar_active.png")
        )
    }

    /// Status bar icons and the Text Size pass.
    static func snapshotStatusBarAndTextSize(outURL: URL, navDashboard: NavigationState) {
        let configManager = ConfigManager.shared

        renderStatusBarPreview(to: outURL.appendingPathComponent("statusbar_icons.png"))

        // Text Size snapshot pass (.large & .extraLarge)
        let prevTextSize = configManager.config.general.textSize
        let navScaledSettings = NavigationState()
        navScaledSettings.selection = .settings
        navScaledSettings.isSidebarVisible = true

        configManager.config.general.textSize = .large
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("text_size_large_dashboard.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navScaledSettings),
            size: NSSize(width: 940, height: 760),
            to: outURL.appendingPathComponent("text_size_large_settings.png")
        )
        saveViewSnapshot(
            MenuBarPopoverView(onOpenDashboard: { _ in }, onClosePopover: { _ in }),
            size: NSSize(width: 340, height: 540),
            to: outURL.appendingPathComponent("text_size_large_menubar.png")
        )
        saveViewSnapshot(
            HUDToast.makeToastView(title: "Copied to clipboard", symbol: "doc.on.clipboard", tone: .success),
            size: NSSize(width: 340, height: 88),
            to: outURL.appendingPathComponent("text_size_large_hud_toast.png")
        )

        configManager.config.general.textSize = .extraLarge
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navScaledSettings),
            size: NSSize(width: 940, height: 760),
            to: outURL.appendingPathComponent("text_size_xlarge_settings.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("text_size_xlarge_dashboard.png")
        )
        configManager.config.general.textSize = prevTextSize
    }
}
