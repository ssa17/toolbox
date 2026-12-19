import SwiftUI

extension FinderEnhancerSettingsView {
    // MARK: - Auto-Quit

    @ViewBuilder
    var autoQuitTab: some View {
        let cfg = configManager.config.finderEnhancer

        if !cfg.enableAutoQuitOnLastWindowClose {
            ToolboxOffNotice(
                title: FinderEnhancerSettingsCopy.offTitle,
                detail: FinderEnhancerSettingsCopy.offDetail,
                accentColor: module.accentColor
            ) {
                configManager.config.finderEnhancer.enableAutoQuitOnLastWindowClose = true
            }
        }

        FeatureSection(FinderEnhancerSettingsCopy.whichAppsTitle) {
            SettingRow(FinderEnhancerSettingsCopy.modeRowTitle, subtitle: cfg.autoQuitMode.settingsExplanation) {
                ToolboxSegmentedControl(
                    options: Array(AutoQuitAppMode.allCases),
                    selection: $configManager.config.finderEnhancer.autoQuitMode,
                    accentColor: module.accentColor,
                    label: { $0.settingsTitle },
                    symbol: { $0.settingsSymbol }
                )
                .pointerCursor()
            }

            Divider()

            appListEditor(mode: cfg.autoQuitMode)
                .id(cfg.autoQuitMode)

            Label(FinderEnhancerAutoQuitRules.protectedNote, systemImage: "lock.shield")
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        FeatureSection(FinderEnhancerSettingsCopy.waitTitle) {
            SettingRow(FinderEnhancerSettingsCopy.waitRowTitle, subtitle: FinderEnhancerSettingsCopy.waitRowSubtitle) {
                ToolboxChipPicker(
                    FinderEnhancerSettingsCopy.waitRowTitle,
                    value: delayBinding,
                    options: FinderEnhancerAutoQuitDelay.presetsMs.map { ms in
                        ToolboxChipOption(
                            FinderEnhancerAutoQuitDelay.label(ms: ms),
                            value: ms,
                            help: "Wait \(FinderEnhancerAutoQuitDelay.label(ms: ms)) before quitting"
                        )
                    },
                    accentColor: module.accentColor,
                    custom: ToolboxChipCustomField(
                        range: FinderEnhancerAutoQuitDelay.range,
                        step: FinderEnhancerAutoQuitDelay.customStepMs,
                        unit: "ms",
                        help: "Pick any wait from 200 to 2000 ms"
                    )
                )
            }

            Divider()

            Label(FinderEnhancerAutoQuitRules.safetyNote, systemImage: "checkmark.shield")
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The list for the current mode: the allowlist (with Reset to defaults) or the exclusions.
    func appListEditor(mode: AutoQuitAppMode) -> some View {
        ToolboxAppListEditor(
            title: FinderEnhancerAutoQuitRules.listTitle(for: mode),
            bundleIDs: appListBinding(for: mode),
            accentColor: module.accentColor,
            emptyMessage: FinderEnhancerAutoQuitRules.emptyMessage(for: mode),
            symbol: mode.settingsSymbol,
            defaultBundleIDs: mode == .allowlistOnly ? FinderEnhancerConfig.defaultAllowlistBundleIDs : nil,
            reject: FinderEnhancerAutoQuitRules.rejectReason(for:)
        )
    }

    func appListBinding(for mode: AutoQuitAppMode) -> Binding<[String]> {
        let keyPath = mode.bundleIDsKeyPath
        return Binding(
            get: { configManager.config.finderEnhancer[keyPath: keyPath] },
            set: { configManager.config.finderEnhancer[keyPath: keyPath] = $0 }
        )
    }

    var delayBinding: Binding<Int> {
        Binding(
            get: { FinderEnhancerConfig.clampedAutoQuitDelayMs(configManager.config.finderEnhancer.autoQuitDelayMs) },
            set: { FinderEnhancerAutoQuitDelay.set($0, in: &configManager.config.finderEnhancer) }
        )
    }
}
