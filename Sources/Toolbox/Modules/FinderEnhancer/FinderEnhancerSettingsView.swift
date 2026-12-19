import SwiftUI

@MainActor
final class FinderEnhancerSettingsUIState: ObservableObject {
    @Published var selectedTab: FinderEnhancerSettingsTab
    @Published var showFineTuning: Bool

    init(selectedTab: FinderEnhancerSettingsTab = .general, showFineTuning: Bool = false) {
        self.selectedTab = selectedTab
        self.showFineTuning = showFineTuning
    }
}

/// Finder Enhancer settings: the Finder keys and an auto-quit card on General, with the
/// toast and mouse button numbers in Fine-tuning; the app list and wait time on Auto-Quit.
/// The container shows the header, paused notice, permission banner and runtime errors.
struct FinderEnhancerSettingsView: View {
    @ObservedObject var configManager = ConfigManager.shared
    @ObservedObject var module: FinderEnhancerModule
    @StateObject var uiState: FinderEnhancerSettingsUIState

    init(
        module: FinderEnhancerModule,
        initialTab: FinderEnhancerSettingsTab = .general,
        showFineTuning: Bool = false
    ) {
        self.module = module
        _uiState = StateObject(
            wrappedValue: FinderEnhancerSettingsUIState(selectedTab: initialTab, showFineTuning: showFineTuning)
        )
    }

    var body: some View {
        ToolboxTabbedSettingsPage(
            moduleID: module.id,
            accentColor: module.accentColor,
            selection: $uiState.selectedTab
        ) { tab in
            switch tab {
            case .general:
                generalTab
            case .autoQuit:
                autoQuitTab
            }
        }
    }

    func openTab(_ tab: FinderEnhancerSettingsTab) {
        withAnimation(.easeInOut(duration: 0.16)) {
            uiState.selectedTab = tab
        }
    }

    // MARK: - General

    @ViewBuilder
    var generalTab: some View {
        let cfg = configManager.config.finderEnhancer

        VStack(alignment: .leading, spacing: 18) {
            finderKeysSection(cfg: cfg)

            FeatureCardGridSection(FinderEnhancerSettingsCopy.appsSectionTitle) {
                autoQuitCard(cfg: cfg)
            }

            ToolboxDisclosureCard(
                title: FinderEnhancerSettingsCopy.fineTuningTitle,
                summary: FinderEnhancerSettingsSummary.fineTuning(cfg),
                symbol: "slider.horizontal.3",
                accentColor: module.accentColor,
                isExpanded: $uiState.showFineTuning
            ) {
                fineTuningRows(cfg: cfg)
            }
        }
    }

    func finderKeysSection(cfg: FinderEnhancerConfig) -> some View {
        FeatureSection(
            FinderEnhancerSettingsCopy.finderSectionTitle,
            subtitle: FinderEnhancerSettingsCopy.finderSectionSubtitle,
            highlightKey: AnchorHighlightState.moduleKey(moduleID: module.id, anchor: .shortcuts),
            highlightColor: module.accentColor
        ) {
            switchRow(
                FinderEnhancerSettingsCopy.cutTitle,
                subtitle: FinderEnhancerSettingsCopy.cutSubtitle,
                isOn: $configManager.config.finderEnhancer.enableCutAndPaste
            )

            Divider()

            switchRow(
                FinderEnhancerSettingsCopy.returnTitle,
                subtitle: FinderEnhancerSettingsCopy.returnSubtitle,
                isOn: $configManager.config.finderEnhancer.enableReturnToOpen
            )

            Divider()

            switchRow(
                FinderEnhancerSettingsCopy.renameTitle,
                subtitle: FinderEnhancerSettingsCopy.renameSubtitle,
                isOn: $configManager.config.finderEnhancer.enableF2ToRename
            )

            Divider()

            switchRow(
                FinderEnhancerSettingsCopy.mouseTitle,
                subtitle: FinderEnhancerSettingsSummary.mouseSubtitle(cfg),
                isOn: $configManager.config.finderEnhancer.enableMouseBackForward
            )
        }
        .id(ModuleFocusAnchor.shortcuts.rawValue)
    }

    func autoQuitCard(cfg: FinderEnhancerConfig) -> some View {
        ToolboxFeatureCard(
            title: FinderEnhancerSettingsCopy.autoQuitCardTitle,
            detail: FinderEnhancerSettingsCopy.autoQuitCardDetail,
            symbol: FinderEnhancerSettingsTab.autoQuit.symbolName,
            accentColor: module.accentColor,
            isOn: cfg.enableAutoQuitOnLastWindowClose,
            onOpen: { openTab(.autoQuit) }
        ) {
            ToolboxSwitch(
                FinderEnhancerSettingsCopy.autoQuitCardTitle,
                isOn: $configManager.config.finderEnhancer.enableAutoQuitOnLastWindowClose,
                accentColor: module.accentColor
            )
        } status: {
            Text(FinderEnhancerSettingsSummary.autoQuit(cfg))
        }
    }

    @ViewBuilder
    func fineTuningRows(cfg: FinderEnhancerConfig) -> some View {
        SettingRow(FinderEnhancerSettingsCopy.toastTitle, subtitle: FinderEnhancerSettingsCopy.toastSubtitle) {
            ToolboxSwitch(
                FinderEnhancerSettingsCopy.toastTitle,
                isOn: $configManager.config.finderEnhancer.showCutToast,
                accentColor: module.accentColor
            )
            .disabled(!cfg.enableCutAndPaste)
            .help(cfg.enableCutAndPaste ? "Show a toast after ⌘ X" : "Turn on cut and paste first")
        }
        .opacity(cfg.enableCutAndPaste ? 1.0 : 0.55)

        Divider()

        SettingRow(FinderEnhancerSettingsCopy.backButtonTitle, subtitle: FinderEnhancerSettingsCopy.mouseButtonSubtitle) {
            ToolboxNumberField(
                FinderEnhancerSettingsCopy.backButtonTitle,
                value: mouseButtonBinding(\.mouseBackButtonNumber),
                in: mouseButtonRange
            )
        }

        Divider()

        SettingRow(
            FinderEnhancerSettingsCopy.forwardButtonTitle,
            subtitle: "Button numbers \(mouseButtonRange.lowerBound) to \(mouseButtonRange.upperBound)."
        ) {
            ToolboxNumberField(
                FinderEnhancerSettingsCopy.forwardButtonTitle,
                value: mouseButtonBinding(\.mouseForwardButtonNumber),
                in: mouseButtonRange
            )
        }

        if FinderEnhancerSettingsSummary.mouseButtonsClash(cfg) {
            Label(FinderEnhancerSettingsSummary.mouseClashWarning, systemImage: "exclamationmark.circle.fill")
                .toolboxFont(.caption)
                .foregroundStyle(ToolboxTheme.readableAccentText(for: .red))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Shared helpers

    var mouseButtonRange: ClosedRange<Int> {
        FinderEnhancerConfig.minMouseButtonNumber...FinderEnhancerConfig.maxMouseButtonNumber
    }

    func mouseButtonBinding(_ keyPath: WritableKeyPath<FinderEnhancerConfig, Int>) -> Binding<Int> {
        Binding(
            get: { configManager.config.finderEnhancer[keyPath: keyPath] },
            set: { configManager.config.finderEnhancer[keyPath: keyPath] = FinderEnhancerConfig.clampedMouseButtonNumber($0) }
        )
    }

    func switchRow(_ title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        SettingRow(title, subtitle: subtitle) {
            ToolboxSwitch(title, isOn: isOn, accentColor: module.accentColor)
        }
    }
}
