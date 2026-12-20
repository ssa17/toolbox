import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Dock settings page: first screen, minimum width, and the full page with the excluded
    /// apps and Fine-tuning open.
    static func snapshotDockPage(outURL: URL) {
        let configManager = ConfigManager.shared
        let module = ModuleRegistry.shared.dockMinimize

        saveFeaturePageSnapshot(moduleID: module.id, file: "module_dock", outURL: outURL)
        saveFeaturePageSnapshot(
            moduleID: module.id,
            file: "module_dock_minwidth",
            outURL: outURL,
            size: NSSize(width: 820, height: 900)
        )

        let previous = configManager.config.dockMinimize
        configManager.config.dockMinimize.excludedBundleIDs = ["com.apple.finder", "com.apple.Terminal"]
        configManager.config.dockMinimize.actionMode = .minimizeFrontWindow
        configManager.config.dockMinimize.clickMode = .doubleClick
        saveFullHeightSnapshot(
            DockMinimizeSettingsView(module: module, showExcludedApps: true, showFineTuning: true),
            file: "module_dock_full",
            outURL: outURL
        )
        configManager.config.dockMinimize = previous
    }
}
