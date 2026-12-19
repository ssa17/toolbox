import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Call Controls settings page and floating pill.
    static func snapshotCallControls(outURL: URL) {
        let configManager = ConfigManager.shared

        let prevCallMicShortcut = configManager.config.callControls.micShortcut
        let prevCallVideoShortcut = configManager.config.callControls.videoShortcut
        let prevBluetoothMicLock = configManager.config.callControls.preventBluetoothMicSwitch
        configManager.config.callControls.micShortcut = CallControlsConfig.defaultMicShortcut
        configManager.config.callControls.videoShortcut = CallControlsConfig.defaultVideoShortcut
        configManager.config.callControls.preventBluetoothMicSwitch = true
        #if DEBUG
        ModuleRegistry.shared.callControls.setPinnedBluetoothMicAppsForDiagnostics(["Microsoft Teams"])
        #endif

        let navCallControls = NavigationState()
        navCallControls.selection = .module("call_controls")
        navCallControls.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navCallControls),
            size: NSSize(width: 940, height: 2380),
            to: outURL.appendingPathComponent("module_call_controls.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navCallControls),
            size: NSSize(width: 820, height: 2660),
            to: outURL.appendingPathComponent("module_call_controls_minwidth.png")
        )
        configManager.config.callControls.micShortcut = prevCallMicShortcut
        configManager.config.callControls.videoShortcut = prevCallVideoShortcut
        configManager.config.callControls.preventBluetoothMicSwitch = prevBluetoothMicLock
        #if DEBUG
        ModuleRegistry.shared.callControls.setPinnedBluetoothMicAppsForDiagnostics(nil)
        #endif

        let micPillState = FloatingMicIndicatorState()
        micPillState.isMuted = true
        micPillState.isTypingMuted = false
        micPillState.inputDeviceName = "MacBook Pro Microphone"
        micPillState.hasInputDevice = true
        micPillState.showVideoStatus = true
        micPillState.isCameraActive = true
        micPillState.cameraDeviceName = "FaceTime HD"
        micPillState.hasCameraDevice = true
        micPillState.canToggleVideo = false
        micPillState.videoUnavailableAppName = "FaceTime"
        saveViewSnapshot(
            FloatingMicIndicatorView(state: micPillState)
                .padding(8),
            size: NSSize(width: 420, height: 68),
            to: outURL.appendingPathComponent("call_controls_floating_pill.png")
        )
    }
}
