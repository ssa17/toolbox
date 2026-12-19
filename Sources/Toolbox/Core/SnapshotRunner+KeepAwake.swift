import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Keep Awake settings page (idle, active and persistent).
    static func snapshotKeepAwakePage(outURL: URL) {
        let configManager = ConfigManager.shared
        let registry = ModuleRegistry.shared

        let navKeepAwake = NavigationState()
        navKeepAwake.selection = .module("keep_awake")
        navKeepAwake.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navKeepAwake),
            size: NSSize(width: 940, height: 1040),
            to: outURL.appendingPathComponent("module_keep_awake.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navKeepAwake),
            size: NSSize(width: 820, height: 1100),
            to: outURL.appendingPathComponent("module_keep_awake_minwidth.png")
        )

        // Active Keep Awake (Smart Mouse Jiggle): verify the prominent nudge
        // countdown card renders. The session is activated briefly (the same
        // enable-then-reload pattern as the README snapshot) and torn down right
        // after the snapshot, so no state leaks into the real app.
        let prevKeepAwakeConfig = configManager.config.keepAwake
        configManager.config.keepAwake.strategy = .smartMouseJiggle
        configManager.config.keepAwake.activeOnLaunch = false
        registry.reloadAll(with: configManager.config)
        registry.keepAwake.activate(minutes: 15)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navKeepAwake),
            size: NSSize(width: 940, height: 1040),
            to: outURL.appendingPathComponent("module_keep_awake_active.png")
        )
        registry.keepAwake.deactivate()
        configManager.config.keepAwake = prevKeepAwakeConfig
        registry.reloadAll(with: configManager.config)

        // Persistent Keep Awake: verify the persistent toggle renders on with an
        // active session, then restore the previous config so no state leaks into the real app.
        // Smart Mouse Jiggle (not the default .both) so no real power assertion is acquired.
        let prevPersistentConfig = configManager.config.keepAwake
        configManager.config.keepAwake.strategy = .smartMouseJiggle
        configManager.config.keepAwake.persistentEnabled = true
        configManager.config.keepAwake.persistentDurationMinutes = 60
        configManager.config.keepAwake.defaultDurationMinutes = 15
        registry.reloadAll(with: configManager.config)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navKeepAwake),
            size: NSSize(width: 940, height: 1040),
            to: outURL.appendingPathComponent("module_keep_awake_persistent.png")
        )
        configManager.config.keepAwake = prevPersistentConfig
        registry.reloadAll(with: configManager.config)
    }
}
