import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Call Controls settings page (first screen, narrow window, large text, each tab, Fine-tuning
    /// open, an open app row, the add-app builder, the Audio Off notice) and the floating pill.
    static func snapshotCallControls(outURL: URL) {
        let configManager = ConfigManager.shared
        let permissions = PermissionsManager.shared
        let module = ModuleRegistry.shared.callControls

        let prevCallControls = configManager.config.callControls
        let prevTextSize = configManager.config.general.textSize
        let prevSimAX = permissions.simulatedAccessibilityGranted
        permissions.setSimulatedAccessibilityGranted(true)

        var cfg = configManager.config.callControls
        cfg.enabled = true
        cfg.micShortcut = CallControlsConfig.defaultMicShortcut
        cfg.videoShortcut = CallControlsConfig.defaultVideoShortcut
        cfg.preventBluetoothMicSwitch = true
        configManager.config.callControls = cfg
        #if DEBUG
        module.setPinnedBluetoothMicAppsForDiagnostics(["Microsoft Teams"])
        #endif

        // First screen (the acceptance image), the narrowest window, and large text.
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_call_controls", outURL: outURL)
        saveFeaturePageSnapshot(
            moduleID: module.id,
            file: "module_call_controls_minwidth",
            outURL: outURL,
            size: NSSize(width: 820, height: 820)
        )
        configManager.config.general.textSize = .large
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_call_controls_large_text", outURL: outURL)
        configManager.config.general.textSize = prevTextSize

        // General with Fine-tuning open, then each tab.
        saveSettingsTabSnapshot(
            CallControlsSettingsView(module: module, showFineTuning: true),
            file: "module_call_controls_fine_tuning",
            outURL: outURL,
            height: 1040
        )
        saveSettingsTabSnapshot(
            CallControlsSettingsView(module: module, initialTab: .shortcuts),
            file: "module_call_controls_shortcuts",
            outURL: outURL,
            height: 760
        )
        saveSettingsTabSnapshot(
            CallControlsSettingsView(module: module, initialTab: .shortcuts),
            file: "module_call_controls_shortcuts_narrow",
            outURL: outURL,
            height: 900,
            width: 600
        )
        saveSettingsTabSnapshot(
            CallControlsSettingsView(module: module, initialTab: .callApps),
            file: "module_call_controls_call_apps",
            outURL: outURL,
            height: 760
        )

        // Call Apps with an added app open (window title, focus switch, Remove), narrow.
        var custom = CallAppShortcutMapping(
            id: "snapshot_custom",
            appName: "Webex",
            bundleIdentifier: "com.cisco.webexmeetingsapp",
            micShortcut: ShortcutSpec(key: "m", modifiers: [.command, .shift]),
            requiredWindowTitleSubstring: "Meeting",
            allowBriefFocusRestore: true
        )
        custom.enabled = true
        configManager.config.callControls.appShortcutMappings.append(custom)
        saveSettingsTabSnapshot(
            CallControlsSettingsView(
                module: module,
                uiState: CallControlsSettingsUIState(selectedTab: .callApps, expandedAppIDs: [custom.id])
            ),
            file: "module_call_controls_call_apps_open_row",
            outURL: outURL,
            height: 1000,
            width: 600
        )

        // The add-app builder for an app that isn't running.
        let adding = CallControlsSettingsUIState(selectedTab: .callApps)
        adding.isAddingCustomApp = true
        adding.selectedAppName = "Webex"
        adding.selectedBundleID = "com.cisco.webexmeetingsapp"
        adding.customMicShortcut = ShortcutSpec(key: "m", modifiers: [.command, .shift])
        saveSettingsTabSnapshot(
            CallControlsSettingsView(module: module, uiState: adding),
            file: "module_call_controls_add_app",
            outURL: outURL,
            height: 900
        )
        configManager.config.callControls = cfg

        // Audio: headphones in stereo on (a pinned app warning), then off.
        saveSettingsTabSnapshot(
            CallControlsSettingsView(module: module, initialTab: .audio),
            file: "module_call_controls_audio",
            outURL: outURL,
            height: 1000
        )
        configManager.config.callControls.preventBluetoothMicSwitch = false
        saveSettingsTabSnapshot(
            CallControlsSettingsView(module: module, initialTab: .audio),
            file: "module_call_controls_audio_off",
            outURL: outURL,
            height: 820
        )

        configManager.config.callControls = prevCallControls
        permissions.setSimulatedAccessibilityGranted(prevSimAX)
        #if DEBUG
        module.setPinnedBluetoothMicAppsForDiagnostics(nil)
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
