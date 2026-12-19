import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Keyboard Lock settings page and HUD.
    static func snapshotKeyboardLock(outURL: URL) {
        let navCleanLock = NavigationState()
        navCleanLock.selection = .module("clean_lock")
        navCleanLock.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navCleanLock),
            size: NSSize(width: 940, height: 720),
            to: outURL.appendingPathComponent("module_clean_lock.png")
        )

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
