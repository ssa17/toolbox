import AppKit
import SwiftUI

extension ImageCompressorSettingsView {
    // MARK: - Saving

    @ViewBuilder
    var savingTab: some View {
        let cfg = configManager.config.imageCompressor
        let behavior = cfg.saveBehavior

        FeatureSection(ImageStudioSettingsCopy.whereSectionTitle) {
            SettingRow(ImageStudioSettingsCopy.saveToTitle, subtitle: behavior.settingsExplanation) {
                ToolboxSegmentedControl(
                    options: Array(ImageSaveBehavior.allCases),
                    selection: $configManager.config.imageCompressor.saveBehavior,
                    accentColor: module.accentColor,
                    label: { $0.settingsTitle },
                    symbol: { $0.settingsSymbol },
                    helpText: { $0.settingsExplanation }
                )
            }

            Divider()

            suffixRow(behavior: behavior)

            Divider()

            folderRow(cfg: cfg)

            Divider()

            trashRow(behavior: behavior)
        }

        FeatureSection(ImageStudioSettingsCopy.afterExportSectionTitle) {
            switchRow(
                ImageStudioSettingsCopy.toastTitle,
                subtitle: ImageStudioSettingsCopy.toastSubtitle,
                isOn: $configManager.config.imageCompressor.showToast
            )

            Divider()

            switchRow(
                ImageStudioSettingsCopy.closeTitle,
                subtitle: ImageStudioSettingsCopy.closeSubtitle,
                isOn: $configManager.config.imageCompressor.closeAfterApply
            )
        }
    }

    func suffixRow(behavior: ImageSaveBehavior) -> some View {
        let reason = ImageStudioSettingsRules.suffixDisabledReason(behavior)

        return SettingRow(ImageStudioSettingsCopy.suffixTitle, subtitle: ImageStudioSettingsRules.suffixSubtitle(behavior)) {
            ImageStudioSuffixField(text: $configManager.config.imageCompressor.filenameSuffix)
                .disabled(reason != nil)
                .help(reason ?? "Added to exported file names, e.g. photo-compressed.jpg")
        }
        .opacity(reason == nil ? 1.0 : 0.55)
    }

    func folderRow(cfg: ImageCompressorConfig) -> some View {
        let reason = ImageStudioSettingsRules.folderDisabledReason(cfg.saveBehavior)

        return SettingRow(ImageStudioSettingsCopy.folderTitle, subtitle: ImageStudioSettingsRules.folderSubtitle(cfg.saveBehavior)) {
            HStack(spacing: 10) {
                Label(cfg.defaultSaveDirectory, systemImage: "folder")
                    .toolboxFont(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 220, alignment: .trailing)
                    .help(cfg.defaultSaveDirectory)

                Button(ImageStudioSettingsCopy.chooseFolderButton) {
                    chooseDefaultFolder()
                }
                .buttonStyle(.toolboxSecondary(tint: module.accentColor))
                .controlSize(.regular)
                .disabled(reason != nil)
                .help(reason ?? "Choose the default folder")
                .pointerCursor(reason == nil)
            }
        }
        .opacity(reason == nil ? 1.0 : 0.55)
    }

    func trashRow(behavior: ImageSaveBehavior) -> some View {
        let reason = ImageStudioSettingsRules.trashDisabledReason(behavior)

        return SettingRow(ImageStudioSettingsCopy.trashTitle, subtitle: reason ?? ImageStudioSettingsCopy.trashSubtitle) {
            ToolboxSwitch(
                ImageStudioSettingsCopy.trashTitle,
                isOn: $configManager.config.imageCompressor.trashBackupOnOverwrite,
                accentColor: module.accentColor
            )
            .disabled(reason != nil)
            .help(reason ?? "Move each original to the Trash before replacing it")
        }
        .opacity(reason == nil ? 1.0 : 0.55)
    }

    func chooseDefaultFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use Folder"
        let expanded = (configManager.config.imageCompressor.defaultSaveDirectory as NSString).expandingTildeInPath
        panel.directoryURL = URL(fileURLWithPath: expanded, isDirectory: true)

        let applySelection: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            configManager.config.imageCompressor.defaultSaveDirectory = ConfigManager.compactHomePath(url.path)
        }

        if let hostWindow = MainWindowController.shared.currentWindow, hostWindow.isVisible {
            panel.beginSheetModal(for: hostWindow) { response in
                Task { @MainActor in
                    applySelection(response)
                }
            }
        } else {
            applySelection(panel.runModal())
        }
    }
}

/// File name suffix field. Typing writes through; Return or leaving the field cleans it
/// with `ImageCompressorConfig.sanitizedSuffix` (no slashes or colons, never empty).
struct ImageStudioSuffixField: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("-compressed", text: $text)
            .textFieldStyle(.roundedBorder)
            .frame(width: 160)
            .focused($isFocused)
            .accessibilityLabel(Text(ImageStudioSettingsCopy.suffixTitle))
            .onSubmit(commit)
            .onChange(of: isFocused, initial: false) { _, focused in
                if !focused { commit() }
            }
    }

    private func commit() {
        let cleaned = ImageCompressorConfig.sanitizedSuffix(text)
        if cleaned != text {
            text = cleaned
        }
    }
}
