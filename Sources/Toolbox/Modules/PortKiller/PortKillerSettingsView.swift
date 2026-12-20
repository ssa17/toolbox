import AppKit
import SwiftUI

@MainActor
final class PortKillerSettingsUIState: ObservableObject {
    @Published var selectedTab: PortKillerSettingsTab
    @Published var showFineTuning: Bool
    @Published var isCustomSizeSelected = false
    @Published var searchQuery = ""
    @Published var filterMode: PortFilterMode = .all
    @Published var customPortText = ""

    let polling: PortKillerLiveListPolling

    init(
        selectedTab: PortKillerSettingsTab = .general,
        showFineTuning: Bool = false,
        onPollingChange: @escaping (Bool) -> Void = { _ in }
    ) {
        self.selectedTab = selectedTab
        self.showFineTuning = showFineTuning
        self.polling = PortKillerLiveListPolling(selectedTab: selectedTab, apply: onPollingChange)
    }
}

/// Port Killer settings: General (open the popover, its shortcut, what clicking a port does,
/// a favorites summary and Fine-tuning) and Ports (favorites and the live list, which only
/// refreshes while that tab shows).
struct PortKillerSettingsView: View {
    @ObservedObject var module: PortKillerModule
    @ObservedObject var configManager = ConfigManager.shared
    @StateObject var uiState: PortKillerSettingsUIState

    static let defaultShortcut = ShortcutSpec(key: "p", modifiers: [.control, .option, .command])

    /// `scansLivePorts: false` keeps snapshots on their sample ports (no real scan).
    init(
        module: PortKillerModule,
        initialTab: PortKillerSettingsTab = .general,
        showFineTuning: Bool = false,
        scansLivePorts: Bool = true
    ) {
        self.module = module
        _uiState = StateObject(wrappedValue: PortKillerSettingsUIState(
            selectedTab: initialTab,
            showFineTuning: showFineTuning,
            onPollingChange: { [weak module] visible in
                guard scansLivePorts else { return }
                module?.setSettingsVisible(visible)
            }
        ))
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
            case .ports:
                portsTab
            }
        }
        .onAppear {
            let cfg = configManager.config.portKiller
            uiState.isCustomSizeSelected = PortKillerPopoverSizePreset.matching(
                width: cfg.popoverWidth,
                height: cfg.popoverHeight
            ) == .custom
            uiState.polling.pageAppeared(tab: uiState.selectedTab)
        }
        .onDisappear {
            uiState.polling.pageDisappeared()
        }
        .onChange(of: uiState.selectedTab) { _, tab in
            uiState.polling.tabChanged(to: tab)
        }
    }

    func openTab(_ tab: PortKillerSettingsTab) {
        withAnimation(.easeInOut(duration: 0.16)) {
            uiState.selectedTab = tab
        }
    }

    // MARK: - General

    @ViewBuilder
    var generalTab: some View {
        let cfg = configManager.config.portKiller

        VStack(alignment: .leading, spacing: 18) {
            FeatureSection("Open Port Killer") {
                launchHeader
                shortcutQuickRow(cfg: cfg)
                HyperKeyHintStrip()
            }

            FeatureSection("Clicking a port") {
                VStack(alignment: .leading, spacing: 8) {
                    ToolboxSegmentedControl(
                        options: PortKillSignal.allCases,
                        selection: $configManager.config.portKiller.defaultSignal,
                        accentColor: module.accentColor,
                        isFullWidth: true,
                        label: { PortKillerSettingsSummary.signalTitle($0) },
                        symbol: { $0 == .sigterm ? "hand.raised" : "bolt.slash" },
                        helpText: { $0.label }
                    )
                    Text(PortKillerSettingsSummary.signalCaption(cfg.defaultSignal))
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            FeatureCardGridSection("Favorites") {
                favoritesCard(cfg: cfg)
            }

            ToolboxDisclosureCard(
                title: "Fine-tuning",
                summary: PortKillerSettingsSummary.fineTuning(cfg),
                symbol: "slider.horizontal.3",
                accentColor: module.accentColor,
                isExpanded: $uiState.showFineTuning
            ) {
                fineTuningRows(cfg: cfg)
            }
        }
    }

    private var launchHeader: some View {
        let appEnabled = configManager.config.general.appEnabled

        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(module.accentColor.opacity(0.17))
                    .frame(width: 32, height: 32)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(module.accentColor.opacity(0.28), lineWidth: 0.75)
                    )
                Image(systemName: "network")
                    .toolboxFont(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Listening ports")
                    .toolboxFont(.callout.weight(.semibold))
                Text("See what's listening and stop it.")
                    .toolboxFont(.system(size: 12))
                    .foregroundStyle(Color.primary.opacity(0.66))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                DispatchQueue.main.async {
                    module.showPopover()
                }
            } label: {
                Label("Open Port Killer", systemImage: "network")
            }
            .buttonStyle(.toolboxSecondary(tint: module.accentColor))
            .controlSize(.regular)
            .disabled(!appEnabled)
            .focusEffectDisabled()
            .help(appEnabled ? "Open the Port Killer popover now" : "Resume Toolbox to open Port Killer")
            .pointerCursor(appEnabled)
            .fixedSize()
        }
    }

    private func shortcutQuickRow(cfg: PortKillerConfig) -> some View {
        ToolboxShortcutQuickRow(
            title: "Shortcut",
            status: PortKillerSettingsSummary.shortcutStatus(cfg),
            shortcut: cfg.shortcut,
            defaultShortcut: Self.defaultShortcut,
            sourceID: "port_killer",
            registrationKey: module.hotKeyName,
            accentColor: module.accentColor,
            isOn: $configManager.config.portKiller.enabled,
            switchLabel: "Port Killer shortcut",
            focusModuleID: module.id
        ) { newShortcut in
            configManager.config.portKiller.shortcut = newShortcut
            if !newShortcut.isEmpty && !configManager.config.portKiller.enabled {
                configManager.config.portKiller.enabled = true
            }
        }
    }

    private func favoritesCard(cfg: PortKillerConfig) -> some View {
        ToolboxFeatureCard(
            title: "Favorite ports",
            detail: "Pinned ports sort to the top of the list.",
            symbol: "star",
            accentColor: module.accentColor,
            isOn: !cfg.favoritePorts.isEmpty,
            onOpen: { openTab(.ports) }
        ) {
            EmptyView()
        } status: {
            Text(PortKillerSettingsSummary.favorites(cfg))
        }
    }

    // MARK: - Fine-tuning

    @ViewBuilder
    private func fineTuningRows(cfg: PortKillerConfig) -> some View {
        SettingRow("Hide macOS system processes", subtitle: "Hides Apple background services. Dev servers stay.") {
            ToolboxSwitch(
                "Hide macOS system processes",
                isOn: $configManager.config.portKiller.hideSystemProcesses,
                accentColor: module.accentColor
            )
        }

        Divider()

        SettingRow("Refresh every", subtitle: "Only while the popover or Ports tab is open.") {
            ToolboxChipPicker(
                "Refresh every",
                value: $configManager.config.portKiller.refreshIntervalSeconds,
                options: PortKillerRefreshInterval.presets.map {
                    ToolboxChipOption(
                        PortKillerRefreshInterval.label(for: $0),
                        value: $0,
                        help: PortKillerRefreshInterval.help(for: $0)
                    )
                },
                accentColor: module.accentColor,
                custom: ToolboxChipCustomField(
                    range: PortKillerRefreshInterval.customRange,
                    unit: "s",
                    help: "Pick your own interval"
                )
            )
        }

        Divider()

        popoverSizeRows(cfg: cfg)
    }

    @ViewBuilder
    private func popoverSizeRows(cfg: PortKillerConfig) -> some View {
        let activeSize: PortKillerPopoverSizePreset = uiState.isCustomSizeSelected
            ? .custom
            : PortKillerPopoverSizePreset.matching(width: cfg.popoverWidth, height: cfg.popoverHeight)

        SettingRow("Popover size", subtitle: "\(cfg.popoverWidth) × \(cfg.popoverHeight) px") {
            HStack(spacing: 6) {
                ForEach(PortKillerPopoverSizePreset.allCases) { preset in
                    ToolboxPresetChip(
                        label: preset.rawValue,
                        isSelected: activeSize == preset,
                        accentColor: module.accentColor
                    ) {
                        selectSizePreset(preset)
                    }
                    .help(preset.help)
                }
            }
        }

        if activeSize == .custom {
            Divider()

            SettingRow(
                "Width",
                subtitle: ToolboxNumberField.rangeSubtitle(PortKillerPopoverSizePreset.widthRange, unit: "px")
            ) {
                ToolboxNumberField(
                    "Popover width",
                    value: $configManager.config.portKiller.popoverWidth,
                    in: PortKillerPopoverSizePreset.widthRange,
                    step: PortKillerPopoverSizePreset.step,
                    unit: "px"
                )
            }

            Divider()

            SettingRow(
                "Height",
                subtitle: ToolboxNumberField.rangeSubtitle(PortKillerPopoverSizePreset.heightRange, unit: "px")
            ) {
                ToolboxNumberField(
                    "Popover height",
                    value: $configManager.config.portKiller.popoverHeight,
                    in: PortKillerPopoverSizePreset.heightRange,
                    step: PortKillerPopoverSizePreset.step,
                    unit: "px"
                )
            }
        }
    }

    func selectSizePreset(_ preset: PortKillerPopoverSizePreset) {
        if let dims = preset.dimensions {
            uiState.isCustomSizeSelected = false
            configManager.config.portKiller.popoverWidth = dims.width
            configManager.config.portKiller.popoverHeight = dims.height
        } else {
            uiState.isCustomSizeSelected = true
        }
    }
}
