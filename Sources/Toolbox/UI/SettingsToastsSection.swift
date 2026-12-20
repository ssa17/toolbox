import SwiftUI

/// Settings › Toasts: how toasts look and where they appear.
enum SettingsToastsSummary {
    static let title = "Toasts"
    static let subtitle = "Short messages after shortcuts and actions."
    static let styleTitle = "Style"
    static let positionTitle = "Position"
    static let previewHelp = "Show a sample toast"
    static let islandPosition = "Island always sits at the notch."
    static let atNotch = "At the notch"
    static let withoutNotchTitle = "Without a notch"
    static let allDisplaysTitle = "All displays"
    static let allDisplaysSubtitle = "Show toasts on every connected screen."
    static let allDisplaysHelp = "Mirror toasts on every connected display"
    static let customizeLabel = "Customize"
    static let closeLabel = "Close"
    static let expandHelp = "Change how toasts look and where they appear"
    static let collapseHelp = "Hide toast options"
}

struct SettingsToastsSection: View {
    @ObservedObject private var configManager = ConfigManager.shared
    @StateObject private var disclosure: SettingsDisclosureState

    init(initiallyExpanded: Bool = false) {
        _disclosure = StateObject(wrappedValue: SettingsDisclosureState(initiallyExpanded: initiallyExpanded))
    }

    private var style: HUDToastStyle { configManager.config.general.toastStyle }
    private var placement: HUDToastPlacement { configManager.config.general.toastPlacement }
    private var positionSummary: String {
        style.ignoresPlacement ? SettingsToastsSummary.atNotch : placement.title
    }
    private var summaryValue: String {
        let displays = configManager.config.general.toastAllDisplays ? " · \(SettingsToastsSummary.allDisplaysTitle)" : ""
        return "\(positionSummary)\(displays)"
    }

    var body: some View {
        FeatureSection(SettingsToastsSummary.title, subtitle: SettingsToastsSummary.subtitle) {
            SettingsDisclosureHeader(
                state: disclosure,
                expandHelp: SettingsToastsSummary.expandHelp,
                collapseHelp: SettingsToastsSummary.collapseHelp
            ) { isHovered in
                HStack(alignment: .center, spacing: 12) {
                    ToastSummaryBadge(style: style)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(style.title)
                                .toolboxFont(.callout.weight(.semibold))
                            Text(summaryValue)
                                .toolboxFont(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        Text(style.summary)
                            .toolboxFont(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    SettingsDisclosurePill(
                        isExpanded: disclosure.isExpanded,
                        isHovered: isHovered,
                        collapsedLabel: SettingsToastsSummary.customizeLabel,
                        expandedLabel: SettingsToastsSummary.closeLabel
                    ) { spread in
                        ToastToneStack(spread: spread)
                    }
                }
            }

            if disclosure.isExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    Divider()

                    SettingRow(SettingsToastsSummary.styleTitle) {
                        Button("Preview") { preview() }
                            .buttonStyle(.toolboxSecondary)
                            .help(SettingsToastsSummary.previewHelp)
                            .pointerCursor()
                    }
                    .disclosureReveal(disclosure.contentRevealed, order: 0, lift: 4)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 170), spacing: 12)], alignment: .leading, spacing: 12) {
                        ForEach(Array(HUDToast.settingsStyleChoices(current: style).enumerated()), id: \.element) { index, candidate in
                            ToastStyleTile(
                                style: candidate,
                                isSelected: candidate == style,
                                revealOrder: 1 + index % 4 + index / 4,
                                isRevealed: disclosure.contentRevealed
                            ) {
                                configManager.config.general.toastStyle = candidate
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Divider()

                        SettingRow(
                            SettingsToastsSummary.positionTitle,
                            subtitle: style.ignoresPlacement ? SettingsToastsSummary.islandPosition : placement.summary
                        ) {
                            ToolboxChipPicker(
                                "Toast position",
                                selection: $configManager.config.general.toastPlacement,
                                options: HUDToast.settingsPlacementChoices(current: placement).map {
                                    ToolboxChipOption($0.title, value: $0, help: $0.summary)
                                },
                                accentColor: ToolboxTheme.accentBlue
                            )
                            .disabled(style.ignoresPlacement)
                            .opacity(style.ignoresPlacement ? 0.5 : 1)
                            .help(style.ignoresPlacement ? SettingsToastsSummary.islandPosition : "")
                        }
                    }
                    .disclosureReveal(disclosure.contentRevealed, order: 5, step: 0.03, lift: 6)

                    if style == .island {
                        VStack(alignment: .leading, spacing: 12) {
                            Divider()
                            SettingRow(
                                SettingsToastsSummary.withoutNotchTitle,
                                subtitle: configManager.config.general.toastIslandWithoutNotch.summary
                            ) {
                                ToolboxChipPicker(
                                    "Island without a notch",
                                    selection: $configManager.config.general.toastIslandWithoutNotch,
                                    options: HUDToastIslandFallback.allCases.map {
                                        ToolboxChipOption($0.title, value: $0, help: $0.summary)
                                    },
                                    accentColor: ToolboxTheme.accentBlue
                                )
                            }
                        }
                        .disclosureReveal(disclosure.contentRevealed, order: 6, step: 0.03, lift: 6)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Divider()

                        SettingRow(
                            SettingsToastsSummary.allDisplaysTitle,
                            subtitle: SettingsToastsSummary.allDisplaysSubtitle
                        ) {
                            Toggle("", isOn: $configManager.config.general.toastAllDisplays)
                                .labelsHidden()
                                .toggleStyle(ToolboxSwitchToggleStyle(onColor: ToolboxTheme.accentBlue))
                                .help(SettingsToastsSummary.allDisplaysHelp)
                                .pointerCursor()
                        }
                    }
                    .disclosureReveal(disclosure.contentRevealed, order: 7, step: 0.03, lift: 6)
                }
                .transition(.settingsDisclosurePanel)
            }
        }
    }

    private func preview() {
        HUDToast.shared.showSettingsSample(title: "Copied to clipboard", symbol: "doc.on.clipboard", tone: .success)
    }
}

extension HUDToast {
    /// The styles Settings shows: the offered ones, plus the saved one if it isn't offered
    /// (an older pick stays visible and selected until changed).
    static func settingsStyleChoices(current: HUDToastStyle) -> [HUDToastStyle] {
        HUDToastStyle.offeredInSettings.contains(current)
            ? HUDToastStyle.offeredInSettings
            : HUDToastStyle.offeredInSettings + [current]
    }

    static func settingsPlacementChoices(current: HUDToastPlacement) -> [HUDToastPlacement] {
        HUDToastPlacement.offeredInSettings.contains(current)
            ? HUDToastPlacement.offeredInSettings
            : HUDToastPlacement.offeredInSettings + [current]
    }
}
