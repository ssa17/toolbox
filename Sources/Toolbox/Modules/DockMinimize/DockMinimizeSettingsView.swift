import SwiftUI

@MainActor
final class DockSettingsUIState: ObservableObject {
    @Published var showFineTuning: Bool

    init(showFineTuning: Bool = false) {
        self.showFineTuning = showFineTuning
    }
}

/// Dock Click to Minimize settings: the click action first, excluded apps folded away,
/// the optional on/off shortcut, then Fine-tuning. The container renders the header,
/// paused notice, Accessibility banner and runtime error notice.
struct DockMinimizeSettingsView: View {
    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject var module: DockMinimizeModule
    @StateObject private var uiState: DockSettingsUIState
    private let showExcludedApps: Bool

    init(
        module: DockMinimizeModule,
        showExcludedApps: Bool = false,
        showFineTuning: Bool = false
    ) {
        self.module = module
        self.showExcludedApps = showExcludedApps
        _uiState = StateObject(wrappedValue: DockSettingsUIState(showFineTuning: showFineTuning))
    }

    var body: some View {
        let cfg = configManager.config.dockMinimize

        VStack(alignment: .leading, spacing: 18) {
            FeatureSection("When you click the active app's Dock icon") {
                VStack(alignment: .leading, spacing: 10) {
                    ToolboxAdaptiveCardGrid(wideColumns: 4, narrowColumns: 2, wideMinWidth: 540, spacing: 10) {
                        ForEach(DockActionMode.allCases, id: \.self) { mode in
                            DockActionCard(
                                title: DockSettingsSummary.actionTitle(mode),
                                symbolName: DockSettingsSummary.actionSymbol(mode),
                                accentColor: module.accentColor,
                                isSelected: cfg.actionMode == mode
                            ) {
                                configManager.config.dockMinimize.actionMode = mode
                            }
                            .help(DockSettingsSummary.actionCaption(mode))
                        }
                    }

                    Text(DockSettingsSummary.actionCaption(cfg.actionMode))
                        .toolboxFont(.system(size: 12))
                        .foregroundStyle(Color.primary.opacity(0.68))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 2)
                }

                Divider()

                SettingRow("Click", subtitle: "Double click keeps normal app switching.") {
                    ToolboxSegmentedControl(
                        options: Array(DockClickMode.allCases),
                        selection: $configManager.config.dockMinimize.clickMode,
                        accentColor: module.accentColor,
                        label: { DockSettingsSummary.clickLabel($0) },
                        symbol: { DockSettingsSummary.clickSymbol($0) }
                    )
                }
            }

            ToolboxAppListEditor(
                title: DockSettingsSummary.excludedAppsTitle,
                bundleIDs: $configManager.config.dockMinimize.excludedBundleIDs,
                accentColor: module.accentColor,
                emptyMessage: "No excluded apps. \(DockSettingsSummary.excludedAppsEmpty)",
                summary: DockSettingsSummary.excludedApps(cfg.excludedBundleIDs),
                symbol: "nosign",
                isCollapsible: true,
                startsExpanded: showExcludedApps
            )

            FeatureSection("Shortcut") {
                ToolboxShortcutRow(
                    moduleID: module.id,
                    title: "Turn on or off",
                    subtitle: "Optional. Works from any app.",
                    shortcut: cfg.shortcut,
                    defaultShortcut: ShortcutSpec.none,
                    sourceID: "dock_minimize",
                    registrationKey: module.hotKeyName,
                    accentColor: module.accentColor,
                    showsHyperKeyTip: true
                ) { newShortcut in
                    configManager.config.dockMinimize.shortcut = newShortcut
                }
            }

            ToolboxDisclosureCard(
                title: "Fine-tuning",
                summary: DockSettingsSummary.fineTuning(cfg),
                symbol: "slider.horizontal.3",
                accentColor: module.accentColor,
                isExpanded: $uiState.showFineTuning
            ) {
                SettingRow(DockSettingsSummary.modifierRowTitle, subtitle: DockSettingsSummary.modifierRowSubtitle) {
                    ToolboxSwitch(
                        DockSettingsSummary.modifierRowTitle,
                        isOn: $configManager.config.dockMinimize.ignoreModifiedClicks,
                        accentColor: module.accentColor
                    )
                }
            }
        }
    }
}

@MainActor
private final class DockActionCardHoverState: ObservableObject {
    @Published var isHovered = false
}

/// Compact pick-one card: icon and a short title, with a check when selected. Page-local
/// because `SelectableOptionCard` always shows a subtitle line, and this page keeps the
/// detail in one caption under the row.
private struct DockActionCard: View {
    let title: String
    let symbolName: String
    let accentColor: Color
    let isSelected: Bool
    let action: () -> Void

    @StateObject private var hoverState = DockActionCardHoverState()

    var body: some View {
        let radius: CGFloat = 10
        let isHovered = hoverState.isHovered
        let readableAccent = ToolboxTheme.readableAccentText(for: accentColor)

        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 6) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(accentColor.opacity(isSelected ? 0.22 : (isHovered ? 0.18 : 0.13)))
                            .frame(width: 28, height: 28)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(accentColor.opacity(isSelected ? 0.32 : 0.18), lineWidth: 0.75)
                            )
                        Image(systemName: symbolName)
                            .toolboxFont(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isSelected || isHovered ? readableAccent : readableAccent.opacity(0.88))
                    }
                    Spacer(minLength: 4)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .toolboxFont(.system(size: 13, weight: .semibold))
                            .foregroundStyle(readableAccent)
                    }
                }

                Text(title)
                    .toolboxFont(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: radius)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.58))
                    .overlay(
                        RoundedRectangle(cornerRadius: radius)
                            .fill(
                                isSelected
                                    ? accentColor.opacity(isHovered ? 0.13 : 0.10)
                                    : Color.primary.opacity(isHovered ? 0.055 : 0.025)
                            )
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(
                        isSelected ? readableAccent.opacity(0.58) : Color.primary.opacity(isHovered ? 0.22 : 0.10),
                        lineWidth: isSelected ? 1.25 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: radius))
        }
        .buttonStyle(ToolboxPressFeedbackButtonStyle(pressScale: 0.985, pressOpacity: 0.92))
        .focusEffectDisabled()
        .onHover { hoverState.isHovered = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(.easeOut(duration: 0.14), value: isSelected)
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .pointerCursor()
    }
}
