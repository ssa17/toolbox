import AppKit
import SwiftUI

@MainActor
final class QuickScreenshotSettingsUIState: ObservableObject {
    @Published var selectedTab: QuickScreenshotSettingsTab
    @Published var showFineTuning: Bool

    init(selectedTab: QuickScreenshotSettingsTab = .general, showFineTuning: Bool = false) {
        self.selectedTab = selectedTab
        self.showFineTuning = showFineTuning
    }
}

/// Quick Screenshot settings: a capture card (Capture Now plus the shortcut), what happens
/// after a capture, overview cards for the editor and saving, and Fine-tuning on General;
/// starting tool and styles on Editor; format and folder on Saving. Screen Recording, the
/// paused notice and the header come from the module detail container.
struct QuickScreenshotSettingsView: View {
    @ObservedObject var module: QuickScreenshotModule
    @ObservedObject var configManager = ConfigManager.shared
    @ObservedObject var permissions = PermissionsManager.shared
    @StateObject var uiState: QuickScreenshotSettingsUIState

    init(
        module: QuickScreenshotModule,
        initialTab: QuickScreenshotSettingsTab = .general,
        showFineTuning: Bool = false
    ) {
        self.module = module
        _uiState = StateObject(
            wrappedValue: QuickScreenshotSettingsUIState(selectedTab: initialTab, showFineTuning: showFineTuning)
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
            case .editor:
                editorTab
            case .saving:
                savingTab
            }
        }
    }

    func openTab(_ tab: QuickScreenshotSettingsTab) {
        withAnimation(.easeInOut(duration: 0.16)) {
            uiState.selectedTab = tab
        }
    }

    // MARK: - General

    @ViewBuilder
    var generalTab: some View {
        let cfg = configManager.config.quickScreenshot

        VStack(alignment: .leading, spacing: 18) {
            FeatureSection("Capture") {
                captureHeader
                shortcutQuickRow(cfg: cfg)
                HyperKeyHintStrip()
            }

            afterCaptureSection(cfg: cfg)

            FeatureCardGridSection("Customize") {
                ToolboxAdaptiveCardGrid(wideColumns: 2, narrowColumns: 1, wideMinWidth: 560, spacing: 12) {
                    editorCard(cfg: cfg)
                    savingCard(cfg: cfg)
                }
            }

            ToolboxDisclosureCard(
                title: "Fine-tuning",
                summary: QuickScreenshotSettingsSummary.fineTuning(cfg),
                symbol: "slider.horizontal.3",
                accentColor: module.accentColor,
                isExpanded: $uiState.showFineTuning
            ) {
                SettingRow("Leave out the window shadow", subtitle: "For window captures (press Space).") {
                    ToolboxSwitch(
                        "Leave out the window shadow",
                        isOn: $configManager.config.quickScreenshot.omitWindowShadow,
                        accentColor: module.accentColor
                    )
                }

                Divider()

                SettingRow("Show a confirmation toast", subtitle: "A short note after each copy or save.") {
                    ToolboxSwitch(
                        "Show a confirmation toast",
                        isOn: $configManager.config.quickScreenshot.showToast,
                        accentColor: module.accentColor
                    )
                }
            }
        }
    }

    private var captureHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(module.accentColor.opacity(0.17))
                    .frame(width: 32, height: 32)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(module.accentColor.opacity(0.28), lineWidth: 0.75)
                    )
                Image(systemName: "camera.viewfinder")
                    .toolboxFont(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Capture an area or a window")
                    .toolboxFont(.callout.weight(.semibold))
                Text("Drag an area, or press Space for a window. Esc cancels.")
                    .toolboxFont(.system(size: 12))
                    .foregroundStyle(Color.primary.opacity(0.66))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)

            captureNowButton
        }
    }

    private var captureNowButton: some View {
        let availability = QuickScreenshotSettingsSummary.captureAvailability(
            appEnabled: configManager.config.general.appEnabled,
            screenRecordingGranted: permissions.isScreenRecordingGranted,
            isCaptureInFlight: module.isCaptureInFlight
        )

        return Button {
            module.captureRegion()
        } label: {
            HStack(spacing: 6) {
                if module.isCapturing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "camera.viewfinder")
                }
                Text(module.isCapturing ? "Selecting…" : "Capture Now")
            }
        }
        .buttonStyle(.toolboxSecondary(tint: module.accentColor))
        .controlSize(.regular)
        .disabled(!availability.isEnabled)
        .focusEffectDisabled()
        .help(availability.help)
        .pointerCursor(availability.isEnabled)
        .fixedSize()
    }

    private func shortcutQuickRow(cfg: QuickScreenshotConfig) -> some View {
        ToolboxShortcutQuickRow(
            title: "Shortcut",
            status: QuickScreenshotSettingsSummary.shortcutStatus(cfg),
            shortcut: cfg.shortcut,
            defaultShortcut: QuickScreenshotConfig.defaultShortcut,
            sourceID: "quick_screenshot",
            registrationKey: module.hotKeyName,
            accentColor: module.accentColor,
            isOn: $configManager.config.quickScreenshot.enabled,
            switchLabel: "Capture shortcut",
            focusModuleID: module.id
        ) { newShortcut in
            configManager.config.quickScreenshot.shortcut = newShortcut
            if !newShortcut.isEmpty && !configManager.config.quickScreenshot.enabled {
                configManager.config.quickScreenshot.enabled = true
            }
        }
    }

    private func afterCaptureSection(cfg: QuickScreenshotConfig) -> some View {
        let after = QuickScreenshotAfterCapture(cfg)
        let closeEnabled = QuickScreenshotSettingsSummary.isCloseAfterCopyEnabled(cfg)

        return FeatureSection("After capture") {
            SettingRow("Then", subtitle: after.explanation) {
                ToolboxSegmentedControl(
                    options: QuickScreenshotAfterCapture.allCases,
                    selection: afterCaptureBinding,
                    accentColor: module.accentColor,
                    label: { $0.title },
                    symbol: { $0.symbolName },
                    helpText: { $0.explanation }
                )
                .fixedSize()
            }

            Divider()

            SettingRow("Close the editor after copying", subtitle: "Copy with ⌘ C or Return, and it closes.") {
                ToolboxSwitch(
                    "Close the editor after copying",
                    isOn: $configManager.config.quickScreenshot.closeEditorAfterCopy,
                    accentColor: module.accentColor
                )
                .disabled(!closeEnabled)
                .help(closeEnabled ? "Close the editor after copying" : "Only used when the editor opens")
            }
            .opacity(closeEnabled ? 1 : 0.55)
        }
    }

    private var afterCaptureBinding: Binding<QuickScreenshotAfterCapture> {
        Binding(
            get: { QuickScreenshotAfterCapture(configManager.config.quickScreenshot) },
            set: { configManager.config.quickScreenshot.openEditorAfterCapture = $0.opensEditor }
        )
    }

    private func editorCard(cfg: QuickScreenshotConfig) -> some View {
        ToolboxFeatureCard(
            title: "Editor",
            detail: "First tool, redaction, colors and frame.",
            symbol: QuickScreenshotSettingsTab.editor.symbolName,
            accentColor: module.accentColor,
            onOpen: { openTab(.editor) }
        ) {
            EmptyView()
        } status: {
            Text(QuickScreenshotSettingsSummary.editorCard(cfg))
        }
    }

    private func savingCard(cfg: QuickScreenshotConfig) -> some View {
        ToolboxFeatureCard(
            title: "Saving",
            detail: "File format and folder for ⌘ S.",
            symbol: QuickScreenshotSettingsTab.saving.symbolName,
            accentColor: module.accentColor,
            onOpen: { openTab(.saving) }
        ) {
            EmptyView()
        } status: {
            Text(QuickScreenshotSettingsSummary.savingCard(cfg))
        }
    }

    // MARK: - Saving

    @ViewBuilder
    var savingTab: some View {
        let cfg = configManager.config.quickScreenshot
        let qualityEnabled = QuickScreenshotSettingsSummary.isJPEGQualityEnabled(cfg)

        VStack(alignment: .leading, spacing: 18) {
            FeatureSection("Format") {
                SettingRow("File format", subtitle: "Used by Save (⌘ S) and Save As (⇧ ⌘ S).") {
                    ToolboxSegmentedControl(
                        options: ScreenshotSaveFormat.allCases,
                        selection: $configManager.config.quickScreenshot.saveFormat,
                        accentColor: module.accentColor,
                        label: { $0.label }
                    )
                    .fixedSize()
                }

                Divider()

                SettingRow(
                    "JPEG quality",
                    subtitle: qualityEnabled ? "Higher keeps text sharper." : "Only used for JPEG."
                ) {
                    ToolboxChipPicker(
                        "JPEG quality",
                        value: jpegQualityPercentBinding,
                        options: QuickScreenshotJPEGQuality.presetsPercent.map {
                            ToolboxChipOption("\($0)%", value: $0)
                        },
                        accentColor: module.accentColor,
                        custom: ToolboxChipCustomField(
                            range: QuickScreenshotJPEGQuality.rangePercent,
                            step: QuickScreenshotJPEGQuality.customStepPercent,
                            unit: "%"
                        )
                    )
                    .disabled(!qualityEnabled)
                    .help(qualityEnabled ? "JPEG quality" : "Pick JPEG to set the quality")
                }
                .opacity(qualityEnabled ? 1 : 0.55)
            }

            FeatureSection("Folder") {
                SettingRow("Save to", subtitle: "Used by ⌘ S and the Save button.") {
                    HStack(spacing: 8) {
                        Text(cfg.defaultSaveDirectory)
                            .toolboxFont(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 220, alignment: .trailing)
                            .help(cfg.defaultSaveDirectory)

                        Button("Choose…") {
                            chooseSaveDirectory()
                        }
                        .buttonStyle(.toolboxSecondary(tint: module.accentColor))
                        .controlSize(.regular)
                        .fixedSize()
                        .focusEffectDisabled()
                        .pointerCursor()
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
    }

    private var jpegQualityPercentBinding: Binding<Int> {
        Binding(
            get: { QuickScreenshotJPEGQuality.percent(configManager.config.quickScreenshot.jpegQuality) },
            set: { configManager.config.quickScreenshot.jpegQuality = QuickScreenshotJPEGQuality.quality(percent: $0) }
        )
    }

    private func chooseSaveDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        let current = (configManager.config.quickScreenshot.defaultSaveDirectory as NSString).expandingTildeInPath
        panel.directoryURL = URL(fileURLWithPath: current, isDirectory: true)
        if panel.runModal() == .OK, let url = panel.url {
            configManager.config.quickScreenshot.defaultSaveDirectory = ConfigManager.compactHomePath(url.path)
        }
    }
}
