import AppKit
import SwiftUI

extension CallControlsSettingsView {
    typealias Copy = CallControlsSettingsCopy
    typealias Summary = CallControlsSettingsSummary

    // MARK: - General

    @ViewBuilder
    var generalTab: some View {
        let cfg = self.cfg

        VStack(alignment: .leading, spacing: 18) {
            FeatureSection(Copy.nowTitle) {
                liveStatusRow
            }

            FeatureCardGridSection(Copy.featuresTitle) {
                VStack(alignment: .leading, spacing: 12) {
                    ToolboxAdaptiveCardGrid(wideColumns: 2, narrowColumns: 1, wideMinWidth: 560, spacing: 12) {
                        shortcutsCard(cfg: cfg)
                        callAppsCard(cfg: cfg)
                        floatingPillCard(cfg: cfg)
                        headphonesCard(cfg: cfg)
                    }
                    typingCard(cfg: cfg)
                }
            }

            ToolboxDisclosureCard(
                title: Copy.fineTuningTitle,
                summary: Summary.fineTuning(cfg, hasCustomPillPosition: module.hasCustomFloatingPillPosition),
                symbol: "slider.horizontal.3",
                accentColor: module.accentColor,
                isExpanded: $uiState.showFineTuning
            ) {
                fineTuningRows(cfg: cfg)
            }
        }
    }

    // MARK: Live status

    /// Mic, camera and last relayed action on one line, with Mute and the output picker.
    private var liveStatusRow: some View {
        let hasInput = module.defaultInputDevice != nil
        let micColor: Color = !hasInput ? .secondary : (module.isTypingMuted ? .yellow : (module.isInputMuted ? .red : .green))
        let micSymbol = module.isTypingMuted ? "keyboard" : (module.isInputMuted ? "mic.slash.fill" : "mic.fill")
        let cameraColor: Color = module.hasCameraDevice ? (module.isCameraActive ? .green : .secondary) : .secondary

        let status = HStack(spacing: 14) {
            statusItem(
                symbol: micSymbol,
                color: micColor,
                text: Summary.micStatus(
                    isMuted: module.isInputMuted,
                    isTypingMuted: module.isTypingMuted,
                    hasInput: hasInput
                ),
                help: module.defaultInputDevice?.name ?? "No input device"
            )
            statusItem(
                symbol: module.isCameraActive ? "video.fill" : "video.slash.fill",
                color: cameraColor,
                text: Summary.cameraStatus(hasCamera: module.hasCameraDevice, isActive: module.isCameraActive),
                help: module.activeCameraName ?? ""
            )
            if let last = Summary.lastAction(module.lastRelayedActionLabel) {
                statusItem(symbol: "bolt.horizontal.circle.fill", color: .secondary, text: last, help: last)
            }
        }

        let controls = HStack(spacing: 8) {
            muteButton
            outputMenu
        }

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                status
                Spacer(minLength: 8)
                controls
            }
            VStack(alignment: .leading, spacing: 10) {
                status
                controls
            }
        }
    }

    private func statusItem(symbol: String, color: Color, text: String, help: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .toolboxFont(.caption.weight(.semibold))
                .foregroundStyle(color == .secondary ? Color.secondary : ToolboxTheme.readableAccentText(for: color))
            Text(text)
                .toolboxFont(.callout.weight(.medium))
                .lineLimit(1)
        }
        .fixedSize()
        .help(help)
        .accessibilityElement(children: .combine)
    }

    private var muteButton: some View {
        let hasInput = module.defaultInputDevice != nil
        return Button {
            module.toggleHardwareMicMute()
        } label: {
            Label(
                module.isInputMuted ? "Unmute" : "Mute",
                systemImage: module.isInputMuted ? "mic.fill" : "mic.slash.fill"
            )
        }
        .buttonStyle(.toolboxSecondary(tint: module.accentColor))
        .focusEffectDisabled()
        .fixedSize()
        .disabled(!hasInput)
        .help(hasInput ? "Mute or unmute the Mac mic" : "No input device")
        .pointerCursor(hasInput)
    }

    private var outputMenu: some View {
        let output = module.defaultOutputDevice
        let outputs = module.outputDevices
        return ToolboxDropdownMenu(
            title: output?.name ?? "No output",
            isPlaceholder: output == nil,
            symbolName: output?.transport.symbolName(isInput: false) ?? "speaker.wave.2.fill",
            accentColor: module.accentColor,
            width: 190
        ) {
            outputs.map { device -> ToolboxMenuItem in
                .action(
                    title: device.name,
                    symbolName: device.transport.symbolName(isInput: false),
                    isSelected: device.isDefaultOutput
                ) {
                    if !device.isDefaultOutput {
                        _ = module.selectOutputDevice(device)
                    }
                }
            }
        }
        .disabled(outputs.isEmpty)
        .help("Sound output")
    }

    // MARK: Feature cards

    private func shortcutsCard(cfg: CallControlsConfig) -> some View {
        ToolboxFeatureCard(
            title: Copy.shortcutsCardTitle,
            detail: Copy.shortcutsCardDetail,
            symbol: CallControlsSettingsTab.shortcuts.symbolName,
            accentColor: module.accentColor,
            isOn: !cfg.micShortcut.isEmpty || !cfg.videoShortcut.isEmpty,
            onOpen: { openTab(.shortcuts) }
        ) {
            EmptyView()
        } extra: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    cardKeys(Copy.muteKeysLabel, shortcut: cfg.micShortcut)
                    cardKeys(Copy.cameraKeyLabel, shortcut: cfg.videoShortcut)
                }
                VStack(alignment: .leading, spacing: 6) {
                    cardKeys(Copy.muteKeysLabel, shortcut: cfg.micShortcut)
                    cardKeys(Copy.cameraKeyLabel, shortcut: cfg.videoShortcut)
                }
            }
            .padding(.leading, 44)
        } status: {
            Text(Summary.shortcutsCard(cfg))
        }
    }

    private func callAppsCard(cfg: CallControlsConfig) -> some View {
        ToolboxFeatureCard(
            title: Copy.callAppsCardTitle,
            detail: Copy.callAppsCardDetail,
            symbol: CallControlsSettingsTab.callApps.symbolName,
            accentColor: module.accentColor,
            isOn: cfg.appShortcutMappings.contains(where: \.enabled),
            onOpen: { openTab(.callApps) }
        ) {
            EmptyView()
        } extra: {
            let enabled = cfg.appShortcutMappings.filter(\.enabled)
            if !enabled.isEmpty {
                HStack(spacing: 6) {
                    ForEach(enabled.prefix(7)) { mapping in
                        appIcon(for: mapping)
                            .help(Summary.displayName(mapping))
                            .accessibilityLabel(Summary.displayName(mapping))
                    }
                }
                .padding(.leading, 44)
            }
        } status: {
            Text(Summary.callAppsCard(cfg.appShortcutMappings))
        }
    }

    private func cardKeys(_ label: String, shortcut: ShortcutSpec) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
                .frame(minWidth: 46, alignment: .leading)
            if shortcut.isEmpty {
                Text("Not set")
                    .toolboxFont(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            } else {
                KeyCapRow(tokens: shortcut.tokens, size: .small)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private func floatingPillCard(cfg: CallControlsConfig) -> some View {
        CallControlsQuietCard(
            title: Copy.pillTitle,
            detail: Copy.pillDetail,
            symbol: "capsule.portrait",
            accentColor: module.accentColor,
            isOn: cfg.showFloatingMicIndicator
        ) {
            ToolboxSwitch(
                Copy.pillTitle,
                isOn: $configManager.config.callControls.showFloatingMicIndicator,
                accentColor: module.accentColor
            )
        } extra: {
            ToolboxCardQuickRow(
                title: Copy.pillOnlyDuringCallsTitle,
                status: Summary.pillVisibility(cfg, isCallActive: module.isCallOrMediaActive),
                symbol: "phone.fill",
                accentColor: module.accentColor,
                isOn: cfg.showFloatingMicIndicator && cfg.showFloatingPillOnlyDuringCalls,
                tone: cfg.showFloatingMicIndicator ? .normal : .muted
            ) {
                ToolboxSwitch(
                    Copy.pillOnlyDuringCallsTitle,
                    isOn: $configManager.config.callControls.showFloatingPillOnlyDuringCalls,
                    accentColor: module.accentColor
                )
            }
        }
        .toolboxSectionAnchorHighlight(
            key: AnchorHighlightState.moduleKey(moduleID: module.id, anchor: .floatingPill),
            color: module.accentColor
        )
        .id(ModuleFocusAnchor.floatingPill.rawValue)
    }

    private func typingCard(cfg: CallControlsConfig) -> some View {
        CallControlsQuietCard(
            title: Copy.typingTitle,
            detail: Copy.typingDetail,
            symbol: "keyboard",
            accentColor: module.accentColor,
            isOn: cfg.autoMuteWhileTyping
        ) {
            ToolboxSwitch(Copy.typingTitle, isOn: Binding(
                get: { configManager.config.callControls.autoMuteWhileTyping },
                set: { newValue in
                    configManager.config.callControls.autoMuteWhileTyping = newValue
                    if newValue && !permissions.isAccessibilityGranted {
                        permissions.promptAndOpenSettings()
                    }
                }
            ), accentColor: module.accentColor)
        } extra: {
            ViewThatFits(in: .horizontal) {
                typingDelayRow(cfg: cfg, chipsInline: true)
                typingDelayRow(cfg: cfg, chipsInline: false)
            }
        }
    }

    /// "Unmute after" with the chips beside the label when they fit, else under it.
    private func typingDelayRow(cfg: CallControlsConfig, chipsInline: Bool) -> some View {
        ToolboxCardQuickRow(
            title: Copy.typingDelayTitle,
            status: Summary.typingStatus(cfg),
            symbol: "timer",
            accentColor: module.accentColor,
            isOn: cfg.autoMuteWhileTyping,
            tone: cfg.autoMuteWhileTyping ? .normal : .muted,
            revealsContent: !chipsInline
        ) {
            if chipsInline {
                typingDelayChips
                    .fixedSize()
            }
        } revealed: {
            typingDelayChips
        }
    }

    private var typingDelayChips: some View {
        ToolboxChipPicker(
            Copy.typingDelayTitle,
            value: Binding(
                get: { CallControlsConfig.clampedTypingDelayMs(configManager.config.callControls.typingUnmuteDelayMs) },
                set: { CallControlsTypingDelay.set($0, in: &configManager.config.callControls) }
            ),
            options: CallControlsTypingDelay.presetsMs.map { ms in
                ToolboxChipOption(
                    CallControlsTypingDelay.label(ms: ms),
                    value: ms,
                    help: "Unmute \(CallControlsTypingDelay.label(ms: ms)) after your last key"
                )
            },
            accentColor: module.accentColor,
            custom: ToolboxChipCustomField(
                range: CallControlsTypingDelay.range,
                step: CallControlsTypingDelay.customStepMs,
                unit: "ms",
                help: "Pick any delay from \(CallControlsTypingDelay.range.lowerBound) to \(CallControlsTypingDelay.range.upperBound) ms"
            )
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func headphonesCard(cfg: CallControlsConfig) -> some View {
        ToolboxFeatureCard(
            title: Copy.headphonesTitle,
            detail: Copy.headphonesDetail,
            symbol: "headphones",
            accentColor: module.accentColor,
            isOn: cfg.preventBluetoothMicSwitch,
            onOpen: { openTab(.audio) }
        ) {
            ToolboxSwitch(
                Copy.headphonesTitle,
                isOn: $configManager.config.callControls.preventBluetoothMicSwitch,
                accentColor: module.accentColor
            )
        } status: {
            Text(Summary.headphonesCard(cfg, fallbackName: headphonesFallbackName(cfg: cfg)))
        }
    }

    /// The mic used instead of the headset: the live resolved one, else the saved choice.
    func headphonesFallbackName(cfg: CallControlsConfig) -> String? {
        if let resolved = module.bluetoothMicLockState.resolvedFallbackName {
            return resolved
        }
        guard let uid = cfg.bluetoothMicLockFallbackUID else { return nil }
        return module.bluetoothMicFallbackOptions.first { $0.uid == uid }?.name
    }

    // MARK: Fine-tuning

    @ViewBuilder
    private func fineTuningRows(cfg: CallControlsConfig) -> some View {
        switchRow(
            Copy.cameraInPillTitle,
            subtitle: Summary.cameraInPillSubtitle(cfg.appShortcutMappings),
            isOn: $configManager.config.callControls.showVideoInFloatingIndicator
        )

        Divider()

        let hasCustomPosition = module.hasCustomFloatingPillPosition
        SettingRow(Copy.pillPositionTitle, subtitle: Summary.pillPositionSubtitle(hasCustomPosition: hasCustomPosition)) {
            Button("Reset") {
                module.resetFloatingPillPosition()
            }
            .buttonStyle(.toolboxSecondary)
            .focusEffectDisabled()
            .disabled(!hasCustomPosition)
            .help(hasCustomPosition ? "Move the pill back to the top-right corner" : "Already in the top-right corner")
            .pointerCursor(hasCustomPosition)
        }

        Divider()

        switchRow(
            Copy.toastsTitle,
            subtitle: Copy.toastsSubtitle,
            isOn: $configManager.config.callControls.showToasts
        )
    }
}
