import AppKit
import SwiftUI

/// Headless visual snapshot utility (`Toolbox --snapshot-ui <dir>`).
/// Renders key Toolbox views offscreen into PNG files so agents and developers can
/// visually inspect spacing, card hierarchy, contrast, and icon states without
/// touching user configuration or stealing desktop focus.
@MainActor
enum SnapshotRunner {
    static func run(outputDir: String) -> Int32 {
        let fm = FileManager.default
        let outURL = URL(fileURLWithPath: outputDir, isDirectory: true)
        do {
            try fm.createDirectory(at: outURL, withIntermediateDirectories: true)
        } catch {
            fputs("SnapshotRunner failed to create directory \(outputDir): \(error)\n", stderr)
            return 1
        }

        let configManager = ConfigManager.shared
        let registry = ModuleRegistry.shared

        // Reset clean temporary state for deterministic screenshots
        configManager.config = ToolboxConfig()
        registry.reloadAll(with: configManager.config)

        // Each feature renders its own snapshots in SnapshotRunner+<Feature>.swift.
        // Keep this order: state flows through shared singletons between sections.
        let navDashboard = snapshotDashboardAndShell(outURL: outURL)
        snapshotDockPage(outURL: outURL)
        snapshotScrollDirectionPage(outURL: outURL)
        snapshotClipboard(outURL: outURL)
        snapshotPortKillerPage(outURL: outURL)
        snapshotScreenOCRPage(outURL: outURL)
        snapshotQuickScreenshot(outURL: outURL)
        snapshotImageStudio(outURL: outURL)
        snapshotCustomCommandsPage(outURL: outURL)
        snapshotKeepAwakePage(outURL: outURL)
        snapshotKeyboardLock(outURL: outURL)
        snapshotCallControls(outURL: outURL)
        snapshotWindowSnapperSettings(outURL: outURL)
        snapshotFinderEnhancerPage(outURL: outURL)
        snapshotWindowSwitcherPage(outURL: outURL)
        let navShortcuts = snapshotShortcutsHub(outURL: outURL)
        snapshotHyperKey(outURL: outURL, navShortcuts: navShortcuts)
        snapshotWindowSwitcherPanels(outURL: outURL)
        snapshotWindowSnapperOverlays(outURL: outURL)
        snapshotAppPages(outURL: outURL)
        snapshotPermissionHelper(outURL: outURL)
        snapshotPortKillerPopover(outURL: outURL)
        snapshotPausedState(outURL: outURL, navDashboard: navDashboard)
        snapshotDeveloperPages(outURL: outURL)
        snapshotStatusBarAndTextSize(outURL: outURL, navDashboard: navDashboard)

        // Clean up temp config dir created by ConfigManager isolated mode
        let tempDir = configManager.configURL.deletingLastPathComponent()
        if tempDir.path.contains("toolbox-isolated-") {
            try? fm.removeItem(at: tempDir)
        }

        print("Saved UI snapshots to \(outURL.path)")
        return 0
    }
}
