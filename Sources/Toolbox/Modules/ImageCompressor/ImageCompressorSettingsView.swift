import AppKit
import SwiftUI

struct ImageCompressorSettingsView: View {
    @ObservedObject var module: ImageCompressorModule
    @ObservedObject private var configManager = ConfigManager.shared

    private let maxDimensionOptions = [2048, 1600, 1280, 800]
    private let percentOptions = [75, 50, 25]
    private let targetSizeOptionsKB = [100, 200, 500, 1024, 2048, 5120]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            studioAndShortcutSection
            formatQualityResizeSection
            privacyAndTransparencySection
            saveAndExportSection
            batchLimitsSection
        }
    }

    // MARK: - Studio & Shortcut

    private var studioAndShortcutSection: some View {
        let appEnabled = configManager.config.general.appEnabled
        let cfg = configManager.config.imageCompressor

        return FeatureSection(
            "Studio & Shortcut",
            subtitle: "Open the resizable Image Studio window anytime with zero macOS permissions required."
        ) {
            SettingRow(
                "Image Studio Window",
                subtitle: appEnabled
                    ? "Open Image Studio directly from Dashboard, the menu bar, or its optional shortcut."
                    : "Resume Toolbox in the top bar before opening Image Studio."
            ) {
                HStack(spacing: 8) {
                    StatusBadge(
                        text: module.engine.writabilityProbe.supportsAVIF ? "AVIF Supported" : "HEIC / JPEG / PNG",
                        color: .teal
                    )
                    .help(
                        module.engine.writabilityProbe.supportsAVIF
                            ? "AV1 Image File Format (AVIF) — modern ultra-compact format supported on this Mac."
                            : "Supported modern image formats."
                    )

                    Button {
                        module.showPopover()
                    } label: {
                        Label("Open Image Studio", systemImage: "photo.badge.arrow.down")
                    }
                    .buttonStyle(.toolboxProminent(.teal))
                    .controlSize(.regular)
                    .disabled(!appEnabled)
                    .pointerCursor(appEnabled)
                }
            }

            Divider()

            SettingRow(
                "Global Studio Shortcut",
                subtitle: "Enable or disable the global shortcut; Image Studio is always available on demand."
            ) {
                HStack(alignment: .top, spacing: 10) {
                    ShortcutRecorderView(
                        shortcut: cfg.shortcut,
                        defaultShortcut: ImageCompressorConfig.defaultShortcut,
                        sourceID: "image_compressor",
                        registrationKey: module.hotKeyName,
                        accentColor: module.accentColor
                    ) { newShortcut in
                        configManager.config.imageCompressor.shortcut = newShortcut
                        if !newShortcut.isEmpty && !configManager.config.imageCompressor.enabled {
                            configManager.config.imageCompressor.enabled = true
                        }
                    }

                    Toggle("", isOn: $configManager.config.imageCompressor.enabled)
                        .labelsHidden()
                        .toggleStyle(StatusBarSwitchToggleStyle(onColor: .green))
                        .frame(height: 28)
                        .help(cfg.enabled ? "Disable global shortcut" : "Enable global shortcut")
                        .pointerCursor()
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .toolboxRowAnchorHighlight(
                key: AnchorHighlightState.moduleKey(moduleID: module.id, anchor: .shortcuts),
                color: module.accentColor
            )

            HyperKeyHintStrip()
        }
        .id(ModuleFocusAnchor.shortcuts.rawValue)
    }

    // MARK: - Format, Quality & Resize

    private var formatQualityResizeSection: some View {
        let cfg = configManager.config.imageCompressor
        let availableFormats = module.engine.writabilityProbe.availableOutputFormats

        return FeatureSection(
            "Format, Quality & Resize",
            subtitle: "Default starting presets when opening a new batch in Image Studio."
        ) {
            SettingRow(
                "Default Output Format",
                subtitle: "JPEG: small photos · PNG: lossless screenshots · HEIC / AVIF (AV1): modern compact formats · Keep Original converts read-only WebP cleanly."
            ) {
                Picker("", selection: $configManager.config.imageCompressor.defaultOutputFormat) {
                    ForEach(availableFormats, id: \.self) { fmt in
                        Text(fmt.label).tag(fmt)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
                .pointerCursor()
            }

            Divider()

            SettingRow(
                "Default Compression Quality",
                subtitle: cfg.defaultOutputFormat == .png
                    ? "PNG is lossless; compression quality applies to JPEG, HEIC, and AVIF."
                    : "Balanced (78%) shrinks screenshots sharply with minimal visible loss."
            ) {
                HStack(spacing: 10) {
                    Slider(
                        value: $configManager.config.imageCompressor.compressionQuality,
                        in: 0.10...1.0,
                        step: 0.01
                    )
                    .frame(width: 150)
                    .tint(.teal)
                    .disabled(cfg.defaultOutputFormat == .png)
                    .pointerCursor(cfg.defaultOutputFormat != .png)

                    Text("\(Int((cfg.compressionQuality * 100).rounded()))%")
                        .toolboxFont(.callout.monospacedDigit())
                        .foregroundStyle(cfg.defaultOutputFormat == .png ? .secondary : .primary)
                        .frame(width: 40, alignment: .trailing)
                }
            }

            Divider()

            SettingRow(
                "Default Resize Mode",
                subtitle: "Scale by longest side, percentage, exact width × height, or auto-fit under a target file size."
            ) {
                HStack(spacing: 8) {
                    Picker("", selection: $configManager.config.imageCompressor.sizingMode) {
                        ForEach(ImageSizingMode.allCases, id: \.self) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                    .pointerCursor()

                    switch cfg.sizingMode {
                    case .noCap:
                        EmptyView()
                    case .maxDimension:
                        Picker("", selection: $configManager.config.imageCompressor.maxDimensionPixels) {
                            ForEach(maxDimensionOptions, id: \.self) { px in
                                Text("≤ \(px) px").tag(px)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        .pointerCursor()
                    case .percentage:
                        Picker("", selection: $configManager.config.imageCompressor.resizePercent) {
                            ForEach(percentOptions, id: \.self) { pct in
                                Text("\(pct)%").tag(pct)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 90)
                        .pointerCursor()
                    case .exactDimensions:
                        HStack(spacing: 4) {
                            TextField("W", value: $configManager.config.imageCompressor.exactWidthPixels, format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 64)
                            Text("×")
                                .toolboxFont(.caption)
                                .foregroundStyle(.secondary)
                            TextField("H", value: $configManager.config.imageCompressor.exactHeightPixels, format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 64)
                        }
                    case .targetSize:
                        Picker("", selection: $configManager.config.imageCompressor.targetSizeBytes) {
                            ForEach(targetSizeOptionsKB, id: \.self) { kb in
                                Text(kb >= 1024 ? "≤ \(kb / 1024) MB" : "≤ \(kb) KB").tag(kb * 1024)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        .pointerCursor()
                    }
                }
            }

            if cfg.sizingMode == .exactDimensions {
                Divider()

                SettingRow(
                    "Exact Width × Height Options",
                    subtitle: "Lock aspect ratio to fit within W×H, and optionally allow enlarging smaller images."
                ) {
                    HStack(spacing: 12) {
                        Toggle("Keep Aspect Ratio", isOn: $configManager.config.imageCompressor.exactMaintainAspect)
                            .toggleStyle(.checkbox)
                            .pointerCursor()
                        Toggle("Allow Enlarging", isOn: $configManager.config.imageCompressor.allowUpscale)
                            .toggleStyle(.checkbox)
                            .pointerCursor()
                    }
                }
            }
        }
    }

    // MARK: - Privacy & Transparency

    private var privacyAndTransparencySection: some View {
        let cfg = configManager.config.imageCompressor

        return FeatureSection(
            "Privacy & Transparency",
            subtitle: "Control camera/location metadata stripping and transparent background handling."
        ) {
            SettingRow(
                "Remove Photo Metadata (EXIF & GPS)",
                subtitle: "Strips camera model, capture timestamps, and GPS location coordinates before sharing."
            ) {
                Toggle("", isOn: $configManager.config.imageCompressor.stripMetadata)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .pointerCursor()
            }

            Divider()

            SettingRow(
                "Keep Copyright & Caption (IPTC)",
                subtitle: "Preserves IPTC title, description, and copyright credit while still removing GPS location and camera details."
            ) {
                Toggle("", isOn: $configManager.config.imageCompressor.keepIPTCCopyright)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .disabled(!cfg.stripMetadata)
                    .pointerCursor(cfg.stripMetadata)
            }

            Divider()

            SettingRow(
                "Transparent Background Fill (JPEG)",
                subtitle: "JPEG does not support transparency. Choose white or black to fill transparent areas when converting PNG or WebP images."
            ) {
                Picker("", selection: $configManager.config.imageCompressor.jpegAlphaBackground) {
                    ForEach(ImageOpaqueBackground.allCases, id: \.self) { bg in
                        Text(bg.label).tag(bg)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 160)
                .pointerCursor()
            }
        }
    }

    // MARK: - Save & Export

    private var saveAndExportSection: some View {
        let cfg = configManager.config.imageCompressor

        return FeatureSection(
            "Save & Export",
            subtitle: "Choose where exported images land and how filenames or overwrites are handled."
        ) {
            SettingRow(
                "Default Save Action",
                subtitle: "Overwrite uses an atomic same-volume swap and safely degrades on format changes."
            ) {
                Picker("", selection: $configManager.config.imageCompressor.saveBehavior) {
                    ForEach(ImageSaveBehavior.allCases, id: \.self) { behavior in
                        Text(behavior.label).tag(behavior)
                    }
                }
                .labelsHidden()
                .frame(width: 220)
                .pointerCursor()
            }

            Divider()

            SettingRow(
                "Filename Suffix",
                subtitle: "Appended before the output extension when saving alongside or into a folder."
            ) {
                TextField("-compressed", text: $configManager.config.imageCompressor.filenameSuffix)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                    .onSubmit {
                        configManager.config.imageCompressor.filenameSuffix =
                            ImageCompressorConfig.sanitizedSuffix(configManager.config.imageCompressor.filenameSuffix)
                    }
            }

            Divider()

            SettingRow(
                "Default Save Folder",
                subtitle: cfg.defaultSaveDirectory
            ) {
                Button("Choose…") {
                    chooseDefaultFolder()
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .pointerCursor()
            }

            Divider()

            SettingRow(
                "Back Up Originals to Trash on Overwrite",
                subtitle: "Moves the original file to macOS Trash before replacing it."
            ) {
                Toggle("", isOn: $configManager.config.imageCompressor.trashBackupOnOverwrite)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .disabled(cfg.saveBehavior != .overwriteOriginals)
                    .pointerCursor(cfg.saveBehavior == .overwriteOriginals)
            }

            Divider()

            SettingRow(
                "Show Confirmation Toast",
                subtitle: "Displays before and after size savings when exporting or copying images."
            ) {
                Toggle("", isOn: $configManager.config.imageCompressor.showToast)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .pointerCursor()
            }

            Divider()

            SettingRow(
                "Close Window After Export",
                subtitle: "Automatically dismisses Image Studio after a clean batch export."
            ) {
                Toggle("", isOn: $configManager.config.imageCompressor.closeAfterApply)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .pointerCursor()
            }
        }
    }

    // MARK: - Batch Limits

    private var batchLimitsSection: some View {
        let cfg = configManager.config.imageCompressor

        return FeatureSection(
            "Batch Limits",
            subtitle: "Control memory-bounded batch limits and folder traversal."
        ) {
            SettingRow(
                "Max Items Per Batch",
                subtitle: "Caps simultaneous staged images between 5 and 100 (processed one at a time)."
            ) {
                Stepper(
                    "\(cfg.maxBatchItems) items",
                    value: $configManager.config.imageCompressor.maxBatchItems,
                    in: 5...100,
                    step: 5
                )
                .pointerCursor()
            }

            Divider()

            SettingRow(
                "Include Subfolders on Folder Drop",
                subtitle: "Recursively collects images inside nested directories when a folder is dropped."
            ) {
                Toggle("", isOn: $configManager.config.imageCompressor.recursiveFolderDrop)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .pointerCursor()
            }
        }
    }

    private func chooseDefaultFolder() {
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
