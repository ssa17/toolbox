import SwiftUI

@MainActor
final class KeepAwakeSettingsUIState: ObservableObject {
    @Published var showFineTuning: Bool

    init(showFineTuning: Bool = false) {
        self.showFineTuning = showFineTuning
    }
}

/// Keep Awake settings: "Right now" (the timer button, its length and a live line), "After
/// every wake" (the header switch's length), "How" (method and screen), the shortcut, then
/// Fine-tuning. The container renders the header (its switch is `persistentEnabled`) and
/// the paused notice.
struct KeepAwakeSettingsView: View {
    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject var module: KeepAwakeModule
    @StateObject private var uiState: KeepAwakeSettingsUIState

    private let tint = KeepAwakeSettingsSummary.controlTint

    init(module: KeepAwakeModule, showFineTuning: Bool = false) {
        self.module = module
        _uiState = StateObject(wrappedValue: KeepAwakeSettingsUIState(showFineTuning: showFineTuning))
    }

    private var actionState: KeepAwakeActionState {
        let cfg = configManager.config.keepAwake
        return KeepAwakeActionState.resolve(
            appEnabled: configManager.config.general.appEnabled,
            sessionKind: module.activeSessionKind,
            activeMinutes: module.activePresetMinutes,
            timerMinutes: cfg.defaultDurationMinutes,
            persistentMinutes: cfg.persistentDurationMinutes
        )
    }

    var body: some View {
        let cfg = configManager.config.keepAwake
        let state = actionState

        VStack(alignment: .leading, spacing: 18) {
            FeatureSection(KeepAwakeSettingsSummary.rightNowTitle) {
                SettingRow(
                    KeepAwakeSettingsSummary.statusTitle(state),
                    subtitle: KeepAwakeSettingsSummary.statusDetail(state)
                ) {
                    mainButton(state: state)
                }

                Divider()

                SettingRow(KeepAwakeSettingsSummary.endsAfterTitle, subtitle: KeepAwakeSettingsSummary.endsAfterSubtitle) {
                    durationChips(
                        KeepAwakeSettingsSummary.endsAfterTitle,
                        value: $configManager.config.keepAwake.defaultDurationMinutes
                    )
                }

                if state.isAwake {
                    Divider()
                    liveStatsLine(cfg)
                }
            }

            FeatureSection(KeepAwakeSettingsSummary.afterWakeTitle, subtitle: KeepAwakeSettingsSummary.afterWakeSubtitle) {
                SettingRow(
                    KeepAwakeSettingsSummary.stayAwakeTitle,
                    subtitle: KeepAwakeSettingsSummary.stayAwakeSubtitle(persistentEnabled: cfg.persistentEnabled)
                ) {
                    durationChips(
                        KeepAwakeSettingsSummary.stayAwakeTitle,
                        value: $configManager.config.keepAwake.persistentDurationMinutes
                    )
                }
            }

            FeatureSection(KeepAwakeSettingsSummary.howTitle) {
                SettingRow(KeepAwakeSettingsSummary.methodTitle, subtitle: KeepAwakeSettingsSummary.methodCaption(cfg.strategy)) {
                    ToolboxSegmentedControl(
                        options: KeepAwakeSettingsSummary.methodOrder,
                        selection: $configManager.config.keepAwake.strategy,
                        accentColor: tint,
                        label: { KeepAwakeSettingsSummary.methodLabel($0) },
                        symbol: { KeepAwakeSettingsSummary.methodSymbol($0) },
                        helpText: { KeepAwakeSettingsSummary.methodCaption($0) }
                    )
                }

                Divider()

                let screenApplies = KeepAwakeSettingsSummary.screenSwitchApplies(cfg.strategy)
                SettingRow(KeepAwakeSettingsSummary.screenOnTitle, subtitle: KeepAwakeSettingsSummary.screenOnSubtitle(cfg.strategy)) {
                    ToolboxSwitch(
                        KeepAwakeSettingsSummary.screenOnTitle,
                        isOn: $configManager.config.keepAwake.preventDisplaySleep,
                        accentColor: tint
                    )
                    .disabled(!screenApplies)
                }
                .help(screenApplies ? "" : KeepAwakeSettingsSummary.screenOnDisabledHelp)
            }

            FeatureSection("Shortcut") {
                ToolboxShortcutRow(
                    moduleID: module.id,
                    title: KeepAwakeSettingsSummary.shortcutTitle,
                    subtitle: KeepAwakeSettingsSummary.shortcutSubtitle,
                    shortcut: cfg.shortcut,
                    defaultShortcut: ShortcutSpec(key: "k", modifiers: [.control, .option, .command]),
                    sourceID: "keep_awake",
                    registrationKey: module.hotKeyName,
                    accentColor: tint,
                    showsHyperKeyTip: true
                ) { newShortcut in
                    configManager.config.keepAwake.shortcut = newShortcut
                }
            }

            ToolboxDisclosureCard(
                title: KeepAwakeSettingsSummary.fineTuningTitle,
                summary: KeepAwakeSettingsSummary.fineTuning(cfg),
                symbol: "slider.horizontal.3",
                accentColor: tint,
                isExpanded: $uiState.showFineTuning
            ) {
                fineTuningRows(cfg)
            }
        }
    }

    // MARK: - Parts

    private func mainButton(state: KeepAwakeActionState) -> some View {
        Button {
            module.toggle()
        } label: {
            Label(KeepAwakeSettingsSummary.buttonTitle(state), systemImage: KeepAwakeSettingsSummary.buttonSymbol(state))
                .toolboxFont(.callout.weight(.semibold))
                .frame(minWidth: 112)
        }
        .buttonStyle(.toolboxProminent(KeepAwakeSettingsSummary.buttonTone(state)))
        .controlSize(.large)
        .focusEffectDisabled()
        .disabled(!state.isActionAllowed)
        .help(KeepAwakeSettingsSummary.buttonHelp(state))
        .pointerCursor(state.isActionAllowed)
    }

    private func durationChips(_ label: String, value: Binding<Int>) -> some View {
        ToolboxChipPicker(
            label,
            value: value,
            options: KeepAwakeSettingsSummary.durationPresets.map {
                ToolboxChipOption(
                    KeepAwakeSettingsSummary.durationChipLabel($0),
                    value: $0,
                    help: KeepAwakeSettingsSummary.durationHelp($0)
                )
            },
            accentColor: tint,
            custom: ToolboxChipCustomField(
                range: KeepAwakeSettingsSummary.customDurationRange,
                unit: "min",
                help: "Enter 1 to 1440 minutes"
            )
        )
    }

    private func liveStatsLine(_ cfg: KeepAwakeConfig) -> some View {
        HStack(spacing: 8) {
            Image(systemName: KeepAwakeSettingsSummary.nudgesApply(cfg.strategy) ? "cursorarrow.motionlines" : "bolt.shield")
                .toolboxFont(.callout.weight(.semibold))
                .foregroundStyle(ToolboxTheme.readableAccentText(for: tint))
            Text(KeepAwakeSettingsSummary.liveStats(
                remainingSeconds: module.remainingSeconds,
                strategy: cfg.strategy,
                preventDisplaySleep: cfg.preventDisplaySleep,
                nextNudgeSeconds: module.nextJiggleInSeconds,
                idleSeconds: module.currentIdleSeconds,
                nudgeCount: module.jiggleCount
            ))
            .toolboxFont(.callout.monospacedDigit())
            .foregroundStyle(Color.primary.opacity(0.8))
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func fineTuningRows(_ cfg: KeepAwakeConfig) -> some View {
        SettingRow(
            KeepAwakeSettingsSummary.launchTitle,
            subtitle: KeepAwakeSettingsSummary.launchSubtitle(persistentEnabled: cfg.persistentEnabled)
        ) {
            ToolboxSwitch(
                KeepAwakeSettingsSummary.launchTitle,
                isOn: $configManager.config.keepAwake.activeOnLaunch,
                accentColor: tint
            )
            .disabled(cfg.persistentEnabled)
            .help(KeepAwakeSettingsSummary.launchHelp(persistentEnabled: cfg.persistentEnabled))
        }

        Divider()

        SettingRow(KeepAwakeSettingsSummary.displaySleepTitle, subtitle: KeepAwakeSettingsSummary.displaySleepSummary(module.powerInfo)) {
            Button("Refresh") {
                module.refreshMacSleepSettings()
            }
            .buttonStyle(.toolboxSecondary)
            .focusEffectDisabled()
            .help(KeepAwakeSettingsSummary.refreshHelp)
            .pointerCursor()
        }

        Divider()

        let nudges = KeepAwakeSettingsSummary.nudgesApply(cfg.strategy)
        SettingRow(
            KeepAwakeSettingsSummary.leadTitle,
            subtitle: nudges ? KeepAwakeSettingsSummary.leadSubtitle : KeepAwakeSettingsSummary.nudgeDisabledSubtitle
        ) {
            secondsChips(
                KeepAwakeSettingsSummary.leadTitle,
                value: $configManager.config.keepAwake.jiggleLeadSeconds,
                presets: KeepAwakeSettingsSummary.leadPresets,
                range: KeepAwakeSettingsSummary.leadRange,
                step: 5,
                chipLabel: KeepAwakeSettingsSummary.leadChipLabel,
                helpPrefix: "Nudge",
                helpSuffix: "before sleep"
            )
            .disabled(!nudges)
        }
        .help(nudges ? "" : KeepAwakeSettingsSummary.nudgeDisabledHelp)

        Divider()

        SettingRow(
            KeepAwakeSettingsSummary.fallbackTitle,
            subtitle: nudges ? KeepAwakeSettingsSummary.fallbackSubtitle : KeepAwakeSettingsSummary.nudgeDisabledSubtitle
        ) {
            secondsChips(
                KeepAwakeSettingsSummary.fallbackTitle,
                value: $configManager.config.keepAwake.fallbackJiggleIntervalSeconds,
                presets: KeepAwakeSettingsSummary.fallbackPresets,
                range: KeepAwakeSettingsSummary.fallbackRange,
                step: 15,
                chipLabel: KeepAwakeSettingsSummary.secondsChipLabel,
                helpPrefix: "Nudge every",
                helpSuffix: ""
            )
            .disabled(!nudges)
        }
        .help(nudges ? "" : KeepAwakeSettingsSummary.nudgeDisabledHelp)
    }

    private func secondsChips(
        _ label: String,
        value: Binding<Int>,
        presets: [Int],
        range: ClosedRange<Int>,
        step: Int,
        chipLabel: (Int) -> String,
        helpPrefix: String,
        helpSuffix: String
    ) -> some View {
        ToolboxChipPicker(
            label,
            value: value,
            options: presets.map {
                ToolboxChipOption(
                    chipLabel($0),
                    value: $0,
                    help: [helpPrefix, KeepAwakeSettingsSummary.secondsPhrase($0), helpSuffix]
                        .filter { !$0.isEmpty }
                        .joined(separator: " ")
                )
            },
            accentColor: tint,
            custom: ToolboxChipCustomField(
                range: range,
                step: step,
                unit: "s",
                help: "Enter \(range.lowerBound) to \(range.upperBound) seconds"
            )
        )
    }
}
