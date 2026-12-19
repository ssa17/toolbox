import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Finder Enhancer settings page: first screen, narrow window and large text, General
    /// with Fine-tuning open, and the Auto-Quit tab (on, exclusions, and the Off notice).
    static func snapshotFinderEnhancerPage(outURL: URL) {
        let configManager = ConfigManager.shared
        let permissions = PermissionsManager.shared
        let module = ModuleRegistry.shared.finderEnhancer

        let prevFinderEnhancer = configManager.config.finderEnhancer
        let prevTextSize = configManager.config.general.textSize
        let prevSimAX = permissions.simulatedAccessibilityGranted
        permissions.setSimulatedAccessibilityGranted(true)

        var cfg = FinderEnhancerConfig()
        cfg.enabled = true
        cfg.enableReturnToOpen = true
        cfg.enableMouseBackForward = true
        configManager.config.finderEnhancer = cfg

        // First screen (the acceptance image), the narrowest window, and large text.
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_finder_enhancer", outURL: outURL)
        saveFeaturePageSnapshot(
            moduleID: module.id,
            file: "module_finder_enhancer_minwidth",
            outURL: outURL,
            size: NSSize(width: 820, height: 820)
        )
        configManager.config.general.textSize = .large
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_finder_enhancer_large_text", outURL: outURL)
        configManager.config.general.textSize = prevTextSize

        // General with Fine-tuning open.
        saveSettingsTabSnapshot(
            FinderEnhancerSettingsView(module: module, showFineTuning: true),
            file: "module_finder_enhancer_fine_tuning",
            outURL: outURL,
            height: 860
        )

        // Auto-Quit on, allowlist.
        configManager.config.finderEnhancer.enableAutoQuitOnLastWindowClose = true
        saveSettingsTabSnapshot(
            FinderEnhancerSettingsView(module: module, initialTab: .autoQuit),
            file: "module_finder_enhancer_auto_quit",
            outURL: outURL,
            height: 900
        )

        // Auto-Quit on, all apps except two, custom wait.
        configManager.config.finderEnhancer.autoQuitMode = .allExceptExcluded
        configManager.config.finderEnhancer.autoQuitExcludedBundleIDs = ["com.apple.Safari", "com.apple.Terminal"]
        configManager.config.finderEnhancer.autoQuitDelayMs = 750
        saveSettingsTabSnapshot(
            FinderEnhancerSettingsView(module: module, initialTab: .autoQuit),
            file: "module_finder_enhancer_auto_quit_excluded",
            outURL: outURL,
            height: 720
        )

        // Narrow content width (the main window's minimum): mode switch and chips wrap.
        saveSettingsTabSnapshot(
            FinderEnhancerSettingsView(module: module, initialTab: .autoQuit),
            file: "module_finder_enhancer_auto_quit_narrow",
            outURL: outURL,
            height: 860,
            width: 600
        )

        // Narrow General with both mouse buttons on the same number: the clash warning.
        configManager.config.finderEnhancer.mouseForwardButtonNumber = cfg.mouseBackButtonNumber
        saveSettingsTabSnapshot(
            FinderEnhancerSettingsView(module: module, showFineTuning: true),
            file: "module_finder_enhancer_mouse_clash_narrow",
            outURL: outURL,
            height: 1000,
            width: 600
        )

        // Auto-Quit off: the calm Off notice on top, settings still editable.
        configManager.config.finderEnhancer = cfg
        saveSettingsTabSnapshot(
            FinderEnhancerSettingsView(module: module, initialTab: .autoQuit),
            file: "module_finder_enhancer_auto_quit_off",
            outURL: outURL,
            height: 980
        )

        configManager.config.finderEnhancer = prevFinderEnhancer
        permissions.setSimulatedAccessibilityGranted(prevSimAX)
    }
}
