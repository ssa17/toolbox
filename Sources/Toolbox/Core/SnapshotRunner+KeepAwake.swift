import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Keep Awake settings page: first screen (idle), minimum width, the timer running,
    /// an after-wake session, and full-height pages with Fine-tuning open (Automatic, and
    /// Power assertion with the nudge rows disabled).
    static func snapshotKeepAwakePage(outURL: URL) {
        let configManager = ConfigManager.shared
        let registry = ModuleRegistry.shared
        let module = registry.keepAwake

        // First screen, sleeping normally (the acceptance image).
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_keep_awake", outURL: outURL)
        saveFeaturePageSnapshot(
            moduleID: module.id,
            file: "module_keep_awake_minwidth",
            outURL: outURL,
            size: NSSize(width: 820, height: 900)
        )

        // Full page with Fine-tuning open (default Automatic method) and a 45-minute timer,
        // which opens "Ends after" on Custom with its number field.
        let prevFullConfig = configManager.config.keepAwake
        configManager.config.keepAwake.defaultDurationMinutes = 45
        saveFullHeightSnapshot(
            KeepAwakeSettingsView(module: module, showFineTuning: true),
            file: "module_keep_awake_full",
            outURL: outURL
        )
        configManager.config.keepAwake = prevFullConfig

        // Power assertion: the nudge rows stay visible but disabled. Only the config
        // changes; no session runs, so no real assertion is taken.
        let prevStrategyConfig = configManager.config.keepAwake
        configManager.config.keepAwake.strategy = .powerAssertion
        saveFullHeightSnapshot(
            KeepAwakeSettingsView(module: module, showFineTuning: true),
            file: "module_keep_awake_power_assertion",
            outURL: outURL
        )
        configManager.config.keepAwake = prevStrategyConfig

        // Timer running (Mouse nudge, so no real power assertion is acquired): "Allow
        // Sleep" and the live line. Torn down right after, so no state leaks into the app.
        let prevKeepAwakeConfig = configManager.config.keepAwake
        configManager.config.keepAwake.strategy = .smartMouseJiggle
        configManager.config.keepAwake.activeOnLaunch = false
        registry.reloadAll(with: configManager.config)
        module.activate(minutes: 60)
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_keep_awake_active", outURL: outURL)
        module.deactivate()
        configManager.config.keepAwake = prevKeepAwakeConfig
        registry.reloadAll(with: configManager.config)

        // After every wake: header switch on with a persistent session running, then the
        // previous config comes back. Mouse nudge again, so no real assertion is taken.
        let prevPersistentConfig = configManager.config.keepAwake
        configManager.config.keepAwake.strategy = .smartMouseJiggle
        configManager.config.keepAwake.persistentEnabled = true
        configManager.config.keepAwake.persistentDurationMinutes = 60
        configManager.config.keepAwake.defaultDurationMinutes = 15
        registry.reloadAll(with: configManager.config)
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_keep_awake_persistent", outURL: outURL)
        configManager.config.keepAwake = prevPersistentConfig
        registry.reloadAll(with: configManager.config)
    }
}
