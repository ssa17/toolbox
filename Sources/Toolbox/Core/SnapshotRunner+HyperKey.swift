import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Hyper Key section on the Keyboard Shortcuts hub. `navShortcuts` is the hub's
    /// navigation state from `snapshotShortcutsHub`.
    static func snapshotHyperKey(outURL: URL, navShortcuts: NavigationState) {
        let configManager = ConfigManager.shared

        let prevHyperKey = configManager.config.hyperKey
        let prevSimAXHyper = PermissionsManager.shared.simulatedAccessibilityGranted
        let prevSimInputHyper = PermissionsManager.shared.simulatedInputMonitoringGranted
        PermissionsManager.shared.setSimulatedAccessibilityGranted(true)
        PermissionsManager.shared.setSimulatedInputMonitoringGranted(true)
        configManager.config.hyperKey.enabled = true
        configManager.config.hyperKey.tapThresholdMs = 250
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 940, height: 1400),
            to: outURL.appendingPathComponent("shortcuts_hub_hyperkey_expanded.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 980, height: 960),
            to: outURL.appendingPathComponent("shortcuts_hub_readme.png")
        )
        configManager.config.hyperKey = prevHyperKey
        PermissionsManager.shared.setSimulatedAccessibilityGranted(prevSimAXHyper)
        PermissionsManager.shared.setSimulatedInputMonitoringGranted(prevSimInputHyper)
    }
}
