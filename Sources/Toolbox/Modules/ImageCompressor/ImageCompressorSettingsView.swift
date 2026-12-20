import AppKit
import SwiftUI

@MainActor
final class ImageStudioSettingsUIState: ObservableObject {
    @Published var selectedTab: ImageStudioSettingsTab
    @Published var showFineTuning: Bool

    init(selectedTab: ImageStudioSettingsTab = .general, showFineTuning: Bool = false) {
        self.selectedTab = selectedTab
        self.showFineTuning = showFineTuning
    }
}

/// Image Studio settings: a launch card (Open Image Studio plus the shortcut) and overview
/// cards for the batch defaults on General, the output defaults on Output, and where
/// exports go on Saving. `enabled` means "global shortcut is on", so the module has no
/// header switch; the shortcut quick row carries it.
struct ImageCompressorSettingsView: View {
    @ObservedObject var module: ImageCompressorModule
    @ObservedObject var configManager = ConfigManager.shared
    @StateObject var uiState: ImageStudioSettingsUIState

    init(
        module: ImageCompressorModule,
        initialTab: ImageStudioSettingsTab = .general,
        showFineTuning: Bool = false
    ) {
        self.module = module
        _uiState = StateObject(
            wrappedValue: ImageStudioSettingsUIState(selectedTab: initialTab, showFineTuning: showFineTuning)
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
            case .output:
                outputTab
            case .saving:
                savingTab
            }
        }
    }

    func openTab(_ tab: ImageStudioSettingsTab) {
        withAnimation(.easeInOut(duration: 0.16)) {
            uiState.selectedTab = tab
        }
    }

    // MARK: - General

    @ViewBuilder
    var generalTab: some View {
        let cfg = configManager.config.imageCompressor

        VStack(alignment: .leading, spacing: 18) {
            launchSection(cfg: cfg)

            FeatureCardGridSection(ImageStudioSettingsCopy.defaultsSectionTitle) {
                ToolboxAdaptiveCardGrid(wideColumns: 2, narrowColumns: 1, wideMinWidth: 560, spacing: 12) {
                    outputCard(cfg: cfg)
                    savingCard(cfg: cfg)
                }
                privacyCard(cfg: cfg)
            }

            ToolboxDisclosureCard(
                title: ImageStudioSettingsCopy.fineTuningTitle,
                summary: ImageStudioSettingsSummary.fineTuning(cfg),
                symbol: "slider.horizontal.3",
                accentColor: module.accentColor,
                isExpanded: $uiState.showFineTuning
            ) {
                fineTuningRows
            }
        }
    }

    private func launchSection(cfg: ImageCompressorConfig) -> some View {
        FeatureSection(ImageStudioSettingsCopy.launchSectionTitle) {
            launchHeader
            shortcutQuickRow(cfg: cfg)
            HyperKeyHintStrip()
        }
    }

    private var launchHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            ImageStudioCardIcon(symbol: module.symbolName, accentColor: module.accentColor, isOn: true)

            VStack(alignment: .leading, spacing: 3) {
                Text(ImageStudioSettingsCopy.launchTitle)
                    .toolboxFont(.callout.weight(.semibold))
                Text(ImageStudioSettingsCopy.launchDetail)
                    .toolboxFont(.system(size: 12))
                    .foregroundStyle(Color.primary.opacity(0.66))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)

            openButton
        }
    }

    private var openButton: some View {
        let appEnabled = configManager.config.general.appEnabled

        return Button {
            module.showPopover()
        } label: {
            Label(ImageStudioSettingsCopy.openButton, systemImage: "macwindow")
        }
        .buttonStyle(.toolboxSecondary(tint: module.accentColor))
        .controlSize(.regular)
        .disabled(!appEnabled)
        .focusEffectDisabled()
        .help(appEnabled ? ImageStudioSettingsCopy.openHelp : ImageStudioSettingsCopy.openPausedHelp)
        .pointerCursor(appEnabled)
        .fixedSize()
    }

    private func shortcutQuickRow(cfg: ImageCompressorConfig) -> some View {
        ToolboxShortcutQuickRow(
            title: ImageStudioSettingsCopy.shortcutTitle,
            status: ImageStudioSettingsSummary.shortcutStatus(cfg),
            shortcut: cfg.shortcut,
            defaultShortcut: ImageCompressorConfig.defaultShortcut,
            sourceID: "image_compressor",
            registrationKey: module.hotKeyName,
            accentColor: module.accentColor,
            isOn: $configManager.config.imageCompressor.enabled,
            switchLabel: ImageStudioSettingsCopy.shortcutSwitchLabel,
            focusModuleID: module.id
        ) { newShortcut in
            configManager.config.imageCompressor.shortcut = newShortcut
            if !newShortcut.isEmpty && !configManager.config.imageCompressor.enabled {
                configManager.config.imageCompressor.enabled = true
            }
        }
    }

    private func outputCard(cfg: ImageCompressorConfig) -> some View {
        ToolboxFeatureCard(
            title: ImageStudioSettingsCopy.outputCardTitle,
            detail: ImageStudioSettingsCopy.outputCardDetail,
            symbol: ImageStudioSettingsTab.output.symbolName,
            accentColor: module.accentColor,
            onOpen: { openTab(.output) }
        ) {
            EmptyView()
        } status: {
            Text(ImageStudioSettingsSummary.output(cfg))
        }
    }

    private func savingCard(cfg: ImageCompressorConfig) -> some View {
        ToolboxFeatureCard(
            title: ImageStudioSettingsCopy.savingCardTitle,
            detail: ImageStudioSettingsCopy.savingCardDetail,
            symbol: ImageStudioSettingsTab.saving.symbolName,
            accentColor: module.accentColor,
            onOpen: { openTab(.saving) }
        ) {
            EmptyView()
        } status: {
            Text(ImageStudioSettingsSummary.saving(cfg))
        }
    }

    /// Privacy has nothing more to customize, so it is a card without the "Customize ›" footer.
    private func privacyCard(cfg: ImageCompressorConfig) -> some View {
        let copyrightReason = ImageStudioSettingsRules.keepCopyrightDisabledReason(cfg)

        return SectionCard(accentTint: cfg.stripMetadata ? module.accentColor : nil) {
            HStack(alignment: .top, spacing: 12) {
                ImageStudioCardIcon(symbol: "hand.raised", accentColor: module.accentColor, isOn: cfg.stripMetadata)

                VStack(alignment: .leading, spacing: 3) {
                    Text(ImageStudioSettingsCopy.privacyTitle)
                        .toolboxFont(.callout.weight(.semibold))
                    Text(ImageStudioSettingsCopy.privacyDetail)
                        .toolboxFont(.system(size: 12))
                        .foregroundStyle(Color.primary.opacity(0.66))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                ToolboxSwitch(
                    ImageStudioSettingsCopy.privacyTitle,
                    isOn: $configManager.config.imageCompressor.stripMetadata,
                    accentColor: module.accentColor
                )
            }

            ToolboxCardQuickRow(
                title: ImageStudioSettingsCopy.keepCopyrightTitle,
                status: ImageStudioSettingsSummary.keepCopyrightStatus(cfg),
                symbol: "c.circle",
                accentColor: module.accentColor,
                isOn: cfg.stripMetadata && cfg.keepIPTCCopyright,
                tone: copyrightReason == nil ? .normal : .muted
            ) {
                ToolboxSwitch(
                    ImageStudioSettingsCopy.keepCopyrightTitle,
                    isOn: $configManager.config.imageCompressor.keepIPTCCopyright,
                    accentColor: module.accentColor
                )
                .disabled(copyrightReason != nil)
                .help(copyrightReason ?? "Keep the title, caption and copyright credit")
            }
            .opacity(copyrightReason == nil ? 1.0 : 0.7)
        }
    }

    @ViewBuilder
    private var fineTuningRows: some View {
        SettingRow(ImageStudioSettingsCopy.batchLimitTitle, subtitle: ImageStudioSettingsCopy.batchLimitSubtitle) {
            ToolboxChipPicker(
                ImageStudioSettingsCopy.batchLimitTitle,
                value: batchLimitBinding,
                options: ImageStudioPresets.batchLimits.map { limit in
                    ToolboxChipOption("\(limit)", value: limit, help: "Up to \(limit) images per batch")
                },
                accentColor: module.accentColor,
                custom: ToolboxChipCustomField(
                    range: ImageStudioPresets.batchLimitRange,
                    step: 5,
                    unit: "images",
                    help: "Pick any limit from 5 to 100"
                )
            )
        }

        Divider()

        SettingRow(ImageStudioSettingsCopy.subfoldersTitle, subtitle: ImageStudioSettingsCopy.subfoldersSubtitle) {
            ToolboxSwitch(
                ImageStudioSettingsCopy.subfoldersTitle,
                isOn: $configManager.config.imageCompressor.recursiveFolderDrop,
                accentColor: module.accentColor
            )
        }
    }

    private var batchLimitBinding: Binding<Int> {
        Binding(
            get: { ImageCompressorConfig.clampedMaxBatchItems(configManager.config.imageCompressor.maxBatchItems) },
            set: { configManager.config.imageCompressor.maxBatchItems = ImageCompressorConfig.clampedMaxBatchItems($0) }
        )
    }

    // MARK: - Shared helpers

    func switchRow(_ title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        SettingRow(title, subtitle: subtitle) {
            ToolboxSwitch(title, isOn: isOn, accentColor: module.accentColor)
        }
    }
}

/// Rounded icon tile used by the launch header and the Privacy card, matching
/// `ToolboxFeatureCard`'s icon.
struct ImageStudioCardIcon: View {
    let symbol: String
    let accentColor: Color
    let isOn: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isOn ? accentColor.opacity(0.17) : Color.primary.opacity(0.065))
                .frame(width: 32, height: 32)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(isOn ? accentColor.opacity(0.28) : Color.primary.opacity(0.08), lineWidth: 0.75)
                )
            Image(systemName: symbol)
                .toolboxFont(.system(size: 14, weight: .semibold))
                .foregroundStyle(isOn ? ToolboxTheme.readableAccentText(for: accentColor) : Color.secondary)
        }
    }
}
