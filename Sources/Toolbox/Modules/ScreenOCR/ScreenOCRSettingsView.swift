import AppKit
import SwiftUI

@MainActor
final class ScreenOCRSettingsUIState: ObservableObject {
    @Published var copiedCaptureID: String?
    @Published var expandedCaptureID: String?
    @Published var showAllRecent: Bool
    @Published var showFineTuning: Bool

    private var copiedResetTask: Task<Void, Never>?

    init(showAllRecent: Bool = false, showFineTuning: Bool = false) {
        self.showAllRecent = showAllRecent
        self.showFineTuning = showFineTuning
    }

    func markCopied(_ id: String) {
        copiedCaptureID = id
        copiedResetTask?.cancel()
        copiedResetTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            if self?.copiedCaptureID == id {
                self?.copiedCaptureID = nil
            }
        }
    }
}

/// Screen OCR settings: a capture card (Capture Now plus the shortcut), the two reading
/// switches, this session's recent captures, and Fine-tuning. Screen Recording, the paused
/// notice and the header come from the module detail container.
struct ScreenOCRSettingsView: View {
    @ObservedObject var module: ScreenOCRModule
    @ObservedObject var configManager = ConfigManager.shared
    @ObservedObject var permissions = PermissionsManager.shared
    @StateObject var uiState: ScreenOCRSettingsUIState

    static let defaultShortcut = ShortcutSpec(key: "0", modifiers: [.control, .option, .command])

    init(module: ScreenOCRModule, showAllRecent: Bool = false, showFineTuning: Bool = false) {
        self.module = module
        _uiState = StateObject(
            wrappedValue: ScreenOCRSettingsUIState(showAllRecent: showAllRecent, showFineTuning: showFineTuning)
        )
    }

    var body: some View {
        let cfg = configManager.config.screenOCR

        VStack(alignment: .leading, spacing: 18) {
            captureSection(cfg: cfg)
            readingSection
            recentSection(cfg: cfg)

            ToolboxDisclosureCard(
                title: "Fine-tuning",
                summary: ScreenOCRSettingsSummary.fineTuning(cfg),
                symbol: "slider.horizontal.3",
                accentColor: module.accentColor,
                isExpanded: $uiState.showFineTuning
            ) {
                SettingRow("Show a confirmation toast", subtitle: "A short note after each capture.") {
                    ToolboxSwitch(
                        "Show a confirmation toast",
                        isOn: $configManager.config.screenOCR.showToast,
                        accentColor: module.accentColor
                    )
                }
            }
        }
    }

    // MARK: - Capture

    private func captureSection(cfg: ScreenOCRConfig) -> some View {
        FeatureSection("Capture") {
            captureHeader
            shortcutQuickRow(cfg: cfg)
            if ScreenOCRSettingsSummary.showsOnDemandPermissionRow(cfg, screenRecordingGranted: module.screenRecordingGranted) {
                screenRecordingQuickRow
            }
            HyperKeyHintStrip()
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
                Image(systemName: "text.viewfinder")
                    .toolboxFont(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Capture an area")
                    .toolboxFont(.callout.weight(.semibold))
                Text("Drag over text or a QR code to copy it. Runs on your Mac.")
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
        let availability = ScreenOCRSettingsSummary.captureAvailability(
            appEnabled: configManager.config.general.appEnabled,
            screenRecordingGranted: module.screenRecordingGranted,
            isCaptureInFlight: module.isCaptureInFlight
        )
        let title = module.isCapturing ? "Selecting…" : module.isRecognizing ? "Recognizing…" : "Capture Now"

        return Button {
            module.captureRegion()
        } label: {
            HStack(spacing: 6) {
                if module.isCapturing || module.isRecognizing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "viewfinder")
                }
                Text(title)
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

    private func shortcutQuickRow(cfg: ScreenOCRConfig) -> some View {
        let isActive = ScreenOCRSettingsSummary.isShortcutActive(cfg)

        return ToolboxCardQuickRow(
            title: "Shortcut",
            status: ScreenOCRSettingsSummary.shortcutStatus(cfg),
            symbol: "keyboard",
            accentColor: module.accentColor,
            isOn: isActive,
            tone: isActive ? .normal : .muted
        ) {
            HStack(spacing: 10) {
                ShortcutRecorderView(
                    shortcut: cfg.shortcut,
                    defaultShortcut: Self.defaultShortcut,
                    sourceID: "screen_ocr",
                    registrationKey: module.hotKeyName,
                    accentColor: module.accentColor,
                    prefersCompactLayout: true
                ) { newShortcut in
                    configManager.config.screenOCR.shortcut = newShortcut
                    if !newShortcut.isEmpty && !configManager.config.screenOCR.enabled {
                        configManager.config.screenOCR.enabled = true
                    }
                }
                ToolboxSwitch(
                    "Capture shortcut",
                    isOn: $configManager.config.screenOCR.enabled,
                    accentColor: module.accentColor
                )
                .help(cfg.enabled ? "Turn off the shortcut" : "Turn on the shortcut")
            }
        }
        .toolboxRowAnchorHighlight(
            key: ToolboxShortcutRow.highlightKey(moduleID: module.id),
            color: module.accentColor,
            cornerRadius: 9
        )
        .id(ModuleFocusAnchor.shortcuts.rawValue)
    }

    /// Asks for Screen Recording while the shortcut is off, when the container banner
    /// stays hidden (see `ScreenOCRSettingsSummary.showsOnDemandPermissionRow`).
    private var screenRecordingQuickRow: some View {
        let orange = ToolboxTheme.readableAccentText(for: .orange)
        let isWaiting = module.isAwaitingScreenPermission

        return ToolboxCardQuickRow(
            title: "Screen Recording",
            status: isWaiting ? "Waiting for access…" : "Capture Now needs it to read the screen.",
            symbol: "lock.shield",
            accentColor: module.accentColor,
            isOn: false,
            tone: .permission,
            appearance: ToolboxCardQuickRowAppearance(
                iconTint: orange,
                iconFill: Color.orange.opacity(0.16),
                border: Color.orange.opacity(0.30)
            )
        ) {
            Button("Allow…") {
                module.requestScreenAccess()
            }
            .buttonStyle(.toolboxSecondary(tint: .orange))
            .controlSize(.small)
            .focusEffectDisabled()
            .help("Allow Screen Recording in System Settings")
            .pointerCursor()
        }
    }

    // MARK: - Reading

    private var readingSection: some View {
        FeatureSection("Reading") {
            SettingRow("Keep line breaks", subtitle: "Off joins wrapped lines with spaces.") {
                ToolboxSwitch(
                    "Keep line breaks",
                    isOn: $configManager.config.screenOCR.preserveLineBreaks,
                    accentColor: module.accentColor
                )
            }

            Divider()

            SettingRow("Read QR codes and barcodes", subtitle: "Copies what the code contains.") {
                ToolboxSwitch(
                    "Read QR codes and barcodes",
                    isOn: $configManager.config.screenOCR.detectQRCodes,
                    accentColor: module.accentColor
                )
            }
        }
    }
}
