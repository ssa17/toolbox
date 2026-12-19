import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Finder Enhancer settings page.
    static func snapshotFinderEnhancerPage(outURL: URL) {
        let configManager = ConfigManager.shared

        let prevFinderEnhancer = configManager.config.finderEnhancer
        let prevSimAXFinder = PermissionsManager.shared.simulatedAccessibilityGranted
        PermissionsManager.shared.setSimulatedAccessibilityGranted(true)
        configManager.config.finderEnhancer.enabled = true
        configManager.config.finderEnhancer.enableCutAndPaste = true
        configManager.config.finderEnhancer.showCutToast = true
        configManager.config.finderEnhancer.enableReturnToOpen = true
        configManager.config.finderEnhancer.enableF2ToRename = false
        configManager.config.finderEnhancer.enableMouseBackForward = true
        configManager.config.finderEnhancer.enableAutoQuitOnLastWindowClose = true
        let navFinderEnhancer = NavigationState()
        navFinderEnhancer.selection = .module("finder_enhancer")
        navFinderEnhancer.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navFinderEnhancer),
            size: NSSize(width: 940, height: 1420),
            to: outURL.appendingPathComponent("module_finder_enhancer.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navFinderEnhancer),
            size: NSSize(width: 820, height: 1480),
            to: outURL.appendingPathComponent("module_finder_enhancer_minwidth.png")
        )
        configManager.config.finderEnhancer = prevFinderEnhancer
        PermissionsManager.shared.setSimulatedAccessibilityGranted(prevSimAXFinder)
    }
}
