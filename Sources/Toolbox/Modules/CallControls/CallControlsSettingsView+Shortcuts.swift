import SwiftUI

extension CallControlsSettingsView {
    // MARK: - Shortcuts

    @ViewBuilder
    var shortcutsTab: some View {
        let cfg = self.cfg

        VStack(alignment: .leading, spacing: 18) {
            FeatureSection(Copy.yourShortcutsTitle) {
                ToolboxShortcutRow(
                    moduleID: module.id,
                    title: Copy.muteTitle,
                    subtitle: Summary.readinessText(micReadiness(cfg: cfg)),
                    shortcut: cfg.micShortcut,
                    defaultShortcut: CallControlsConfig.defaultMicShortcut,
                    sourceID: "call_controls.mic",
                    accentColor: module.accentColor,
                    showsHyperKeyTip: true
                ) { newShortcut in
                    configManager.config.callControls.micShortcut = newShortcut
                    promptAccessibilityIfNeeded()
                }

                Divider()

                ToolboxShortcutRow(
                    moduleID: module.id,
                    title: Copy.cameraTitle,
                    subtitle: Summary.readinessText(videoReadiness(cfg: cfg)),
                    shortcut: cfg.videoShortcut,
                    defaultShortcut: CallControlsConfig.defaultVideoShortcut,
                    sourceID: "call_controls.video",
                    accentColor: module.accentColor,
                    isFocusAnchor: false
                ) { newShortcut in
                    configManager.config.callControls.videoShortcut = newShortcut
                    promptAccessibilityIfNeeded()
                }

                Divider()

                ToolboxShortcutRow(
                    moduleID: module.id,
                    title: Copy.macMicOnlyTitle,
                    subtitle: Copy.macMicOnlySubtitle,
                    shortcut: cfg.osMuteShortcut,
                    sourceID: "call_controls.os_mute",
                    registrationKey: module.osMuteHotKeyName,
                    accentColor: module.accentColor,
                    isFocusAnchor: false
                ) { newShortcut in
                    configManager.config.callControls.osMuteShortcut = newShortcut
                }

                if let clash = Summary.osMuteClash(cfg) {
                    warningLine(clash)
                }

                Divider()

                ToolboxShortcutRow(
                    moduleID: module.id,
                    title: Copy.nextOutputTitle,
                    subtitle: Copy.nextOutputSubtitle,
                    shortcut: cfg.cycleOutputShortcut,
                    sourceID: "call_controls.cycle_output",
                    registrationKey: module.cycleOutputHotKeyName,
                    accentColor: module.accentColor,
                    isFocusAnchor: false
                ) { newShortcut in
                    configManager.config.callControls.cycleOutputShortcut = newShortcut
                }
            }

            FeatureSection(Copy.whereTitle) {
                VStack(alignment: .leading, spacing: 8) {
                    ToolboxSegmentedControl(
                        options: Array(CallOverrideScope.allCases),
                        selection: $configManager.config.callControls.overrideScope,
                        accentColor: module.accentColor,
                        isFullWidth: true,
                        label: { $0.settingsTitle },
                        symbol: { $0.settingsSymbol },
                        helpText: { $0.settingsCaption }
                    )
                    Text(cfg.overrideScope.settingsCaption)
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()

                switchRow(
                    Copy.syncTitle,
                    subtitle: Copy.syncSubtitle,
                    isOn: $configManager.config.callControls.syncHardwareMuteWithAppMicToggle
                )
            }
        }
    }

    // MARK: Readiness

    /// What the mute shortcut does right now (scope, call apps open, permission).
    func micReadiness(cfg: CallControlsConfig) -> CallShortcutReadiness {
        if cfg.micShortcut.isEmpty { return .notSet }
        if !cfg.enabled { return .featureOff }
        if !permissions.isAccessibilityGranted { return .needsAccessibility }
        if cfg.overrideScope == .everywhere {
            let note = module.targetReadinessNote(for: .mic)
            return .everywhere(alsoApp: note?.appName, waitsForCall: note?.isMenuReady == false)
        }
        if let target = module.currentTargetSummary(for: .mic) {
            return .ready(app: target.appName, sends: target.shortcut.displayString)
        }
        return .waiting(apps: Summary.enabledAppNames(cfg.appShortcutMappings) { !$0.micShortcut.isEmpty })
    }

    /// What the camera shortcut does right now.
    func videoReadiness(cfg: CallControlsConfig) -> CallShortcutReadiness {
        if cfg.videoShortcut.isEmpty { return .notSet }
        if !cfg.enabled { return .featureOff }
        if !permissions.isAccessibilityGranted { return .needsAccessibility }
        if let target = module.currentTargetSummary(for: .video) {
            return .ready(app: target.appName, sends: target.shortcut.displayString)
        }
        if let unsupported = module.runningVideoUnsupportedApp() {
            return .unsupported(app: CallControlsModule.shortCallAppName(unsupported.appName))
        }
        return .waiting(apps: Summary.enabledAppNames(cfg.appShortcutMappings) { !$0.videoShortcut.isEmpty })
    }
}
