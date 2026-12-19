import SwiftUI

@MainActor
final class ClipboardSettingsUIState: ObservableObject {
    @Published var selectedTab: ClipboardSettingsTab
    @Published var showFineTuning: Bool
    @Published var isCustomLimitSelected: Bool = false
    @Published var isCustomPollSelected: Bool = false
    @Published var isCustomSizeSelected: Bool = false
    @Published var showClearConfirmation = false
    @Published var showClearImageConfirmation = false

    init(selectedTab: ClipboardSettingsTab = .general, showFineTuning: Bool = false) {
        self.selectedTab = selectedTab
        self.showFineTuning = showFineTuning
    }
}

/// Clipboard History settings, laid out like Window Snapper: a General overview with
/// cards that open the History, Images, and Dropdown tabs, and Fine-tuning tucked away.
struct ClipboardSettingsView: View {
    @ObservedObject var configManager = ConfigManager.shared
    @ObservedObject var permissions = PermissionsManager.shared
    @ObservedObject var module: ClipboardModule
    @StateObject var uiState: ClipboardSettingsUIState

    init(
        module: ClipboardModule,
        initialTab: ClipboardSettingsTab = .general,
        showFineTuning: Bool = false
    ) {
        self.module = module
        _uiState = StateObject(
            wrappedValue: ClipboardSettingsUIState(selectedTab: initialTab, showFineTuning: showFineTuning)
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
            case .history:
                historyTab
            case .images:
                imagesTab
            case .dropdown:
                dropdownTab
            }
        }
        .onAppear {
            syncDrafts()
            module.refreshImageDiskUsage()
        }
    }

    func openTab(_ tab: ClipboardSettingsTab) {
        withAnimation(.easeInOut(duration: 0.16)) {
            uiState.selectedTab = tab
        }
    }

    /// Seeds the "Custom" selections from the saved config.
    func syncDrafts() {
        let cfg = configManager.config.clipboard
        uiState.isCustomLimitSelected = !ClipboardHistorySizePresets.isPreset(cfg.maxItems)
        uiState.isCustomPollSelected = ClipboardPollSpeedPreset.matching(ms: cfg.pollIntervalMs) == .custom
        uiState.isCustomSizeSelected = ClipboardDropdownSizePreset.matching(
            width: cfg.popoverWidth,
            height: cfg.popoverHeight
        ) == .custom
    }

    // MARK: - General

    @ViewBuilder
    var generalTab: some View {
        let cfg = configManager.config.clipboard

        VStack(alignment: .leading, spacing: 18) {
            FeatureSection("Shortcut") {
                SettingRow("Open clipboard", subtitle: "Pinned and recent clips, from any app.") {
                    ShortcutRecorderView(
                        shortcut: cfg.shortcut,
                        defaultShortcut: ShortcutSpec(key: "v", modifiers: [.control, .option, .command]),
                        sourceID: "clipboard",
                        registrationKey: module.hotKeyName,
                        accentColor: module.accentColor
                    ) { newShortcut in
                        configManager.config.clipboard.shortcut = newShortcut
                    }
                }
                .toolboxRowAnchorHighlight(
                    key: AnchorHighlightState.moduleKey(moduleID: module.id, anchor: .shortcuts),
                    color: module.accentColor
                )

                HyperKeyHintStrip(message: "Use Caps Lock as a Hyper Key instead of holding ⌃ ⌥ ⌘.")
            }
            .id(ModuleFocusAnchor.shortcuts.rawValue)

            FeatureCardGridSection("Saved Clips") {
                ToolboxAdaptiveCardGrid(wideColumns: 2, narrowColumns: 1, wideMinWidth: 560, spacing: 12) {
                    historyCard(cfg: cfg)
                    imagesCard(cfg: cfg)
                }
            }

            FeatureCardGridSection("Dropdown") {
                dropdownCard(cfg: cfg)
            }

            ToolboxDisclosureCard(
                title: "Fine-tuning",
                summary: "How often Toolbox checks for new copies.",
                symbol: "slider.horizontal.3",
                accentColor: module.accentColor,
                isExpanded: $uiState.showFineTuning
            ) {
                pollSpeedRows(cfg: cfg)
            }
        }
    }

    func historyCard(cfg: ClipboardConfig) -> some View {
        ToolboxFeatureCard(
            title: "History",
            detail: "Recent copies, newest first. Pins always stay.",
            symbol: "clock.arrow.circlepath",
            accentColor: module.accentColor,
            onOpen: { openTab(.history) }
        ) {
            EmptyView()
        } status: {
            Text(ClipboardSettingsSummary.history(cfg))
        }
    }

    func imagesCard(cfg: ClipboardConfig) -> some View {
        ToolboxFeatureCard(
            title: "Images",
            detail: "Keep screenshots and copied images too.",
            symbol: "photo.on.rectangle",
            accentColor: module.accentColor,
            isOn: cfg.captureImages,
            onOpen: { openTab(.images) }
        ) {
            ToolboxSwitch("Capture copied images", isOn: $configManager.config.clipboard.captureImages, accentColor: module.accentColor)
                .help("Capture copied images")
        } status: {
            Text(ClipboardSettingsSummary.images(cfg))
        }
    }

    func dropdownCard(cfg: ClipboardConfig) -> some View {
        ToolboxFeatureCard(
            title: "Dropdown",
            detail: "Search, pin, and paste your clips.",
            symbol: "list.bullet.rectangle",
            accentColor: module.accentColor,
            onOpen: { openTab(.dropdown) }
        ) {
            Button {
                DispatchQueue.main.async {
                    module.showPopover()
                }
            } label: {
                Label("Open Dropdown", systemImage: "doc.on.clipboard")
            }
            .buttonStyle(.toolboxSecondary(tint: module.accentColor))
            .controlSize(.regular)
            .focusEffectDisabled()
            .help("Open the dropdown now")
            .pointerCursor()
        } extra: {
            autoPasteQuickRow(cfg: cfg)
        } status: {
            Text(ClipboardSettingsSummary.dropdown(cfg))
        }
    }

    /// Auto-paste switch inside the Dropdown card, styled like Window Snapper's display-connect row.
    func autoPasteQuickRow(cfg: ClipboardConfig) -> some View {
        let isOn = cfg.pasteAutomatically
        let needsAccess = isOn && !permissions.isAccessibilityGranted
        let status: String = {
            if needsAccess { return "Needs Accessibility. Until then, clips are only copied." }
            return isOn ? "Pastes into the app you were using." : "Copies the clip so you can paste it yourself."
        }()

        return ToolboxCardQuickRow(
            title: "Paste automatically",
            status: status,
            symbol: "command",
            accentColor: module.accentColor,
            isOn: isOn,
            tone: needsAccess ? .permission : .normal
        ) {
            ToolboxSwitch("Paste automatically", isOn: Binding(
                get: { configManager.config.clipboard.pasteAutomatically },
                set: { newValue in
                    configManager.config.clipboard.pasteAutomatically = newValue
                    if newValue && !permissions.isAccessibilityGranted {
                        permissions.promptAndOpenSettings()
                    }
                }
            ), accentColor: module.accentColor)
        }
    }

    @ViewBuilder
    func pollSpeedRows(cfg: ClipboardConfig) -> some View {
        let activePreset: ClipboardPollSpeedPreset = uiState.isCustomPollSelected
            ? .custom
            : ClipboardPollSpeedPreset.matching(ms: cfg.pollIntervalMs)

        SettingRow("Copy check", subtitle: "Balanced is the default. Faster feels instant. Slower saves battery.") {
            HStack(spacing: 6) {
                ForEach(ClipboardPollSpeedPreset.allCases) { preset in
                    ToolboxPresetChip(
                        label: preset.chipLabel,
                        isSelected: activePreset == preset,
                        accentColor: module.accentColor
                    ) {
                        selectPollPreset(preset)
                    }
                    .help(preset.help)
                }
            }
        }

        if activePreset == .custom {
            Divider()

            numberRow(
                "Custom interval",
                unit: "ms",
                value: $configManager.config.clipboard.pollIntervalMs,
                range: 100...5000,
                step: 50
            )
        }
    }

    func selectPollPreset(_ preset: ClipboardPollSpeedPreset) {
        if let ms = preset.intervalMs {
            uiState.isCustomPollSelected = false
            configManager.config.clipboard.pollIntervalMs = ms
        } else {
            uiState.isCustomPollSelected = true
        }
    }

    // MARK: - Shared row helpers

    /// Number field + stepper row that commits on Return or when focus leaves, clamped to `range`.
    func numberRow(
        _ title: String,
        subtitle: String? = nil,
        unit: String,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int
    ) -> some View {
        SettingRow(title, subtitle: subtitle ?? ToolboxNumberField.rangeSubtitle(range, unit: unit)) {
            ToolboxNumberField(title, value: value, in: range, step: step, unit: unit)
        }
    }
}
