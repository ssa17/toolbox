import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Keyboard Lock settings page (ready, locked, no Accessibility, other ways open) and HUD.
    static func snapshotKeyboardLock(outURL: URL) {
        let configManager = ConfigManager.shared
        let permissions = PermissionsManager.shared
        let module = ModuleRegistry.shared.cleanLock

        let prevCleanLock = configManager.config.cleanLock
        let prevSimAX = permissions.simulatedAccessibilityGranted
        configManager.config.cleanLock = CleanLockConfig()

        // First screen, ready to lock (the acceptance image).
        permissions.setSimulatedAccessibilityGranted(true)
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_clean_lock", outURL: outURL)

        // "Other ways to unlock" open, page content only.
        saveFullHeightSnapshot(
            CleanLockSettingsView(module: module, showOtherWays: true),
            file: "module_clean_lock_other_ways",
            outURL: outURL
        )

        // A lock in progress (no event tap, no HUD): the button turns into "Unlock now".
        module.beginCountdownSession(durationSeconds: 60, lockMouseAndTrackpad: true, showHUD: false)
        saveSettingsTabSnapshot(
            CleanLockSettingsView(module: module),
            file: "module_clean_lock_locked",
            outURL: outURL,
            height: 520
        )
        module.unlock(reason: .systemStop)

        // Without Accessibility: banner from the container, Lock button greyed out.
        permissions.setSimulatedAccessibilityGranted(false)
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_clean_lock_no_access", outURL: outURL)

        configManager.config.cleanLock = prevCleanLock
        permissions.setSimulatedAccessibilityGranted(prevSimAX)

        let hudState = CleanLockHUDState()
        hudState.totalSeconds = 60
        hudState.remainingSeconds = 42
        hudState.remainingInterval = 42
        hudState.lockMouseAndTrackpad = true
        hudState.blockedCount = 14
        hudState.killSwitchProgress = 0.35
        saveViewSnapshot(
            CleanLockHUDCardView(state: hudState),
            size: NSSize(width: 320, height: 340),
            to: outURL.appendingPathComponent("clean_lock_hud.png")
        )
    }
}
