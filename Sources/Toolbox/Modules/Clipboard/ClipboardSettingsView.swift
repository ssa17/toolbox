import SwiftUI

@MainActor
final class ClipboardSettingsUIState: ObservableObject {
    @Published var selectedTab: ClipboardSettingsTab
    @Published var showFineTuning: Bool
    @Published var limitText: String = ""
    @Published var isCustomLimitSelected: Bool = false
    @Published var pollMsText: String = ""
    @Published var isCustomPollSelected: Bool = false
    @Published var widthText: String = ""
    @Published var heightText: String = ""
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
    @ObservedObject var navState = MainWindowController.shared.navState
    @ObservedObject var module: ClipboardModule
    @StateObject var uiState: ClipboardSettingsUIState
    @FocusState var isLimitFocused: Bool
    @FocusState var isPollFocused: Bool
    @FocusState var isWidthFocused: Bool
    @FocusState var isHeightFocused: Bool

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

    var readableAccent: Color {
        ToolboxTheme.readableAccentText(for: module.accentColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ViewThatFits(in: .horizontal) {
                settingsTabBar(showsIcons: true, showsLabels: true)
                    .frame(minWidth: 460)
                settingsTabBar(showsIcons: false, showsLabels: true)
                    .frame(minWidth: 320)
                settingsTabBar(showsIcons: true, showsLabels: false)
            }

            switch uiState.selectedTab {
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
            applyPendingFocus(navState.pendingModuleFocus)
            module.refreshImageDiskUsage()
        }
        .onChange(of: navState.pendingModuleFocus) { _, pending in
            applyPendingFocus(pending)
        }
    }

    func settingsTabBar(showsIcons: Bool, showsLabels: Bool) -> some View {
        ToolboxSegmentedControl(
            options: Array(ClipboardSettingsTab.allCases),
            selection: $uiState.selectedTab,
            accentColor: module.accentColor,
            isFullWidth: true,
            label: { showsLabels ? $0.label : "" },
            symbol: showsIcons ? { $0.symbolName } : nil,
            helpText: { $0.label }
        )
    }

    func applyPendingFocus(_ pending: PendingModuleFocus?) {
        guard let pending,
              pending.moduleID == module.id,
              let tab = ClipboardSettingsTab.tab(focusing: pending.anchor) else {
            return
        }
        uiState.selectedTab = tab
    }

    func openTab(_ tab: ClipboardSettingsTab) {
        withAnimation(.easeInOut(duration: 0.16)) {
            uiState.selectedTab = tab
        }
    }

    /// Seeds the number fields and "Custom" selections from the saved config.
    func syncDrafts() {
        let cfg = configManager.config.clipboard
        uiState.limitText = String(cfg.maxItems)
        uiState.isCustomLimitSelected = !ClipboardHistorySizePresets.isPreset(cfg.maxItems)
        uiState.pollMsText = String(cfg.pollIntervalMs)
        uiState.isCustomPollSelected = ClipboardPollSpeedPreset.matching(ms: cfg.pollIntervalMs) == .custom
        uiState.widthText = String(cfg.popoverWidth)
        uiState.heightText = String(cfg.popoverHeight)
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
            settingsSwitch($configManager.config.clipboard.captureImages, label: "Capture copied images")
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
        let warningText = ToolboxTheme.readableAccentText(for: .orange)
        let subtitle: String = {
            if needsAccess { return "Needs Accessibility. Until then, clips are only copied." }
            return isOn ? "Pastes into the app you were using." : "Copies the clip so you can paste it yourself."
        }()

        return HStack(spacing: 10) {
            Image(systemName: "command")
                .toolboxFont(.system(size: 11, weight: .bold))
                .foregroundStyle(isOn ? readableAccent : .secondary)
                .frame(width: 26, height: 26)
                .background(isOn ? module.accentColor.opacity(0.16) : Color.primary.opacity(0.07), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text("Paste automatically")
                    .toolboxFont(.callout.weight(.medium))
                Text(subtitle)
                    .toolboxFont(.caption)
                    .foregroundStyle(needsAccess ? warningText : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            settingsSwitch(Binding(
                get: { configManager.config.clipboard.pasteAutomatically },
                set: { newValue in
                    configManager.config.clipboard.pasteAutomatically = newValue
                    if newValue && !permissions.isAccessibilityGranted {
                        permissions.promptAndOpenSettings()
                    }
                }
            ), label: "Paste automatically")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(isOn ? module.accentColor.opacity(0.30) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.16), value: isOn)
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
                text: $uiState.pollMsText,
                value: $configManager.config.clipboard.pollIntervalMs,
                range: 100...5000,
                step: 50,
                isFocused: $isPollFocused
            )
        }
    }

    func selectPollPreset(_ preset: ClipboardPollSpeedPreset) {
        if let ms = preset.intervalMs {
            uiState.isCustomPollSelected = false
            configManager.config.clipboard.pollIntervalMs = ms
            uiState.pollMsText = String(ms)
        } else {
            uiState.isCustomPollSelected = true
            uiState.pollMsText = String(configManager.config.clipboard.pollIntervalMs)
        }
    }

    // MARK: - Shared row helpers

    func settingsSwitch(_ isOn: Binding<Bool>, label: String) -> some View {
        Toggle(label, isOn: isOn)
            .labelsHidden()
            .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
            .accessibilityLabel(Text(label))
            .pointerCursor()
    }

    /// Number field + stepper row that commits on Return or when focus leaves, clamped to `range`.
    func numberRow(
        _ title: String,
        subtitle: String? = nil,
        unit: String,
        text: Binding<String>,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int,
        isFocused: FocusState<Bool>.Binding
    ) -> some View {
        SettingRow(title, subtitle: subtitle ?? "\(range.lowerBound)–\(range.upperBound) \(unit)") {
            HStack(spacing: 6) {
                TextField("", text: text)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                    .toolboxFont(.body.monospacedDigit())
                    .frame(width: 68)
                    .focused(isFocused)
                    .onChange(of: text.wrappedValue, initial: false) { _, newValue in
                        let digitsOnly = newValue.filter(\.isNumber)
                        if digitsOnly != newValue {
                            text.wrappedValue = digitsOnly
                        }
                    }
                    .onSubmit {
                        commitNumber(text: text, value: value, range: range)
                    }
                    .onChange(of: isFocused.wrappedValue, initial: false) { _, focused in
                        if !focused {
                            commitNumber(text: text, value: value, range: range)
                        }
                    }
                    .onChange(of: value.wrappedValue, initial: false) { _, newValue in
                        let desired = String(newValue)
                        if text.wrappedValue != desired && !isFocused.wrappedValue {
                            text.wrappedValue = desired
                        }
                    }
                Stepper("", value: value, in: range, step: step)
                    .labelsHidden()
                    .pointerCursor()
                Text(unit)
                    .foregroundStyle(.secondary)
            }
        }
    }

    func commitNumber(text: Binding<String>, value: Binding<Int>, range: ClosedRange<Int>) {
        if let parsed = Int(text.wrappedValue) {
            let clamped = min(max(parsed, range.lowerBound), range.upperBound)
            value.wrappedValue = clamped
            text.wrappedValue = String(clamped)
        } else {
            text.wrappedValue = String(value.wrappedValue)
        }
    }
}
