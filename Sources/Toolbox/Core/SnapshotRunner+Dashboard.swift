import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// HUD toasts, Dashboard states, README hero, onboarding and the macOS tiling tip.
    static func snapshotDashboardAndShell(outURL: URL) -> NavigationState {
        let configManager = ConfigManager.shared
        let registry = ModuleRegistry.shared

        // HUD toast pill: verify size, font, and material rendering.
        saveViewSnapshot(
            HUDToast.makeToastView(title: "Copied to clipboard", symbol: "doc.on.clipboard", tone: .success),
            size: NSSize(width: 280, height: 88),
            to: outURL.appendingPathComponent("hud_toast.png")
        )
        saveViewSnapshot(
            HUDToast.makeToastView(
                title: ClipboardToastCopy.copiedTitle,
                subtitle: ClipboardToastCopy.autoPasteNeedsAccessibility,
                symbol: "doc.on.clipboard",
                tone: .permission,
                action: .turnOn(.accessibility)
            ),
            size: NSSize(width: 460, height: 110),
            to: outURL.appendingPathComponent("hud_toast_action.png")
        )
        // Every tone as a pill, so colour drift shows up in review.
        saveViewSnapshot(
            VStack(spacing: 12) {
                HUDToast.makeToastView(title: "Snapped left", tone: .success)
                HUDToast.makeToastView(title: "Restored previous layout", symbol: "rectangle.3.group", tone: .accent(.indigo))
                HUDToast.makeToastView(title: "Cut 2 files. Press ⌘V to move.", tone: .info)
                HUDToast.makeToastView(title: "Shortcut already in use", tone: .warning)
                HUDToast.makeToastView(title: "Could not compress image", tone: .error)
                HUDToast.makeToastView(title: "Dock Minimize off", symbol: "dock.rectangle", tone: .neutral)
                HUDToast.makeToastView(title: "Applying Work", subtitle: "2 displays", tone: .accent(.indigo), isLoading: true)
            }
            .padding(20),
            size: NSSize(width: 420, height: 470),
            to: outURL.appendingPathComponent("hud_toast_tones.png")
        )

        let navDashboard = NavigationState()
        navDashboard.selection = .dashboard
        navDashboard.isSidebarVisible = true

        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("dashboard_active.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 1140, height: 1040),
            to: outURL.appendingPathComponent("dashboard_active_default_width.png")
        )

        // README hero Dashboard: show a clean, unclipped full grid with flagship modules active.
        let prevReadmeConfig = configManager.config
        let prevReadmeSimAX = PermissionsManager.shared.simulatedAccessibilityGranted
        let prevReadmeSimScreen = PermissionsManager.shared.simulatedScreenRecordingGranted
        PermissionsManager.shared.setSimulatedAccessibilityGranted(true)
        PermissionsManager.shared.setSimulatedScreenRecordingGranted(true)
        configManager.config.dockMinimize.enabled = true
        configManager.config.clipboard.enabled = true
        configManager.config.portKiller.enabled = true
        configManager.config.windowSnapper.enabled = true
        configManager.config.windowSwitcher.enabled = true
        configManager.config.quickScreenshot.enabled = true
        configManager.config.callControls.enabled = true
        registry.reloadAll(with: configManager.config)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 1140, height: 1040),
            to: outURL.appendingPathComponent("dashboard_readme.png")
        )
        configManager.config = prevReadmeConfig
        registry.reloadAll(with: configManager.config)
        PermissionsManager.shared.setSimulatedAccessibilityGranted(prevReadmeSimAX)
        PermissionsManager.shared.setSimulatedScreenRecordingGranted(prevReadmeSimScreen)

        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 420, height: 680),
            to: outURL.appendingPathComponent("dashboard_compact.png")
        )

        configManager.config.general.showModuleCardDetails = false
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("dashboard_active_compact.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 820, height: 560),
            to: outURL.appendingPathComponent("dashboard_active_compact_minwidth.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 1140, height: 760),
            to: outURL.appendingPathComponent("dashboard_active_compact_default_width.png")
        )
        configManager.config.general.showModuleCardDetails = true

        let prevSimAX = PermissionsManager.shared.simulatedAccessibilityGranted
        PermissionsManager.shared.setSimulatedAccessibilityGranted(false)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 760),
            to: outURL.appendingPathComponent("dashboard_needs_accessibility.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 820, height: 560),
            to: outURL.appendingPathComponent("dashboard_needs_accessibility_compact.png")
        )
        saveViewSnapshot(
            ToolboxDialogSnapshotFrame { AccessibilityOnboardingModalView(permissions: PermissionsManager.shared) },
            size: NSSize(width: 520, height: 500),
            to: outURL.appendingPathComponent("accessibility_onboarding_modal.png")
        )
        let navModuleNeedsAX = NavigationState()
        navModuleNeedsAX.selection = .module("dock_minimize")
        navModuleNeedsAX.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navModuleNeedsAX),
            size: NSSize(width: 940, height: 660),
            to: outURL.appendingPathComponent("module_dock_needs_accessibility.png")
        )

        // Optional need only: Window Switcher thumbnails without Screen Recording show a slim line.
        let prevSimSR = PermissionsManager.shared.simulatedScreenRecordingGranted
        let prevSwitcherEnabled = configManager.config.windowSwitcher.enabled
        let prevThumbnails = configManager.config.windowSwitcher.showThumbnails
        PermissionsManager.shared.setSimulatedAccessibilityGranted(true)
        PermissionsManager.shared.setSimulatedScreenRecordingGranted(false)
        configManager.config.windowSwitcher.enabled = true
        configManager.config.windowSwitcher.showThumbnails = true
        let navSwitcherOptional = NavigationState()
        navSwitcherOptional.selection = .module("window_switcher")
        navSwitcherOptional.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navSwitcherOptional),
            size: NSSize(width: 940, height: 660),
            to: outURL.appendingPathComponent("module_window_switcher_optional_screen_recording.png")
        )
        configManager.config.windowSwitcher.enabled = prevSwitcherEnabled
        configManager.config.windowSwitcher.showThumbnails = prevThumbnails
        PermissionsManager.shared.setSimulatedScreenRecordingGranted(prevSimSR)
        PermissionsManager.shared.setSimulatedAccessibilityGranted(prevSimAX)

        // macOS tiling tip on the dashboard. Pin Apple's defaults (every tiling option on),
        // since this Mac may already have tiling off. The second shot puts it under the
        // Accessibility banner, to check the two no longer look alike.
        let prevTipWindowSnapper = configManager.config.windowSnapper
        let prevTipSimAX = PermissionsManager.shared.simulatedAccessibilityGranted
        registry.windowSnapper.setSequoiaConflictStatusForTesting(snapshotTilingAllOn)
        configManager.config.windowSnapper.enabled = true
        PermissionsManager.shared.setSimulatedAccessibilityGranted(true)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("dashboard_macos_tiling_tip.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 420, height: 680),
            to: outURL.appendingPathComponent("dashboard_macos_tiling_tip_compact.png")
        )
        PermissionsManager.shared.setSimulatedAccessibilityGranted(false)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 760),
            to: outURL.appendingPathComponent("dashboard_macos_tiling_tip_with_accessibility.png")
        )
        PermissionsManager.shared.setSimulatedAccessibilityGranted(prevTipSimAX)
        configManager.config.windowSnapper = prevTipWindowSnapper
        registry.windowSnapper.setSequoiaConflictStatusForTesting(nil)

        return navDashboard
    }

    /// Paused menu bar and Dashboard.
    static func snapshotPausedState(outURL: URL, navDashboard: NavigationState) {
        let configManager = ConfigManager.shared
        let registry = ModuleRegistry.shared

        configManager.config.general.appEnabled = false
        registry.reloadAll(with: configManager.config)

        saveViewSnapshot(
            MenuBarPopoverView(onOpenDashboard: { _ in }, onClosePopover: { _ in }),
            size: NSSize(width: 340, height: 470),
            to: outURL.appendingPathComponent("menubar_paused.png")
        )

        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navDashboard),
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("dashboard_paused.png")
        )

        // Paused notice on a feature page (shared container card).
        let navPausedModule = NavigationState()
        navPausedModule.selection = .module("dock_minimize")
        navPausedModule.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navPausedModule),
            size: NSSize(width: 940, height: 560),
            to: outURL.appendingPathComponent("module_dock_paused.png")
        )

        configManager.config.general.appEnabled = true
        registry.reloadAll(with: configManager.config)
    }
}
