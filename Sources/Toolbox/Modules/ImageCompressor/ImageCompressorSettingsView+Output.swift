import SwiftUI

extension ImageCompressorSettingsView {
    // MARK: - Output

    @ViewBuilder
    var outputTab: some View {
        let cfg = configManager.config.imageCompressor

        FeatureSection(ImageStudioSettingsCopy.formatSectionTitle) {
            SettingRow(ImageStudioSettingsCopy.formatTitle, subtitle: cfg.defaultOutputFormat.settingsCaption) {
                ToolboxChipPicker(
                    ImageStudioSettingsCopy.formatTitle,
                    selection: $configManager.config.imageCompressor.defaultOutputFormat,
                    options: formatOptions(current: cfg.defaultOutputFormat).map { format in
                        ToolboxChipOption(format.settingsTitle, value: format, help: format.settingsCaption)
                    },
                    accentColor: module.accentColor
                )
            }

            Divider()

            qualityRow(cfg: cfg)
        }

        FeatureSection(ImageStudioSettingsCopy.sizeSectionTitle) {
            SettingRow(ImageStudioSettingsCopy.resizeTitle, subtitle: cfg.sizingMode.settingsExplanation) {
                ToolboxSegmentedControl(
                    options: Array(ImageSizingMode.allCases),
                    selection: $configManager.config.imageCompressor.sizingMode,
                    accentColor: module.accentColor,
                    label: { $0.settingsTitle },
                    helpText: { $0.settingsExplanation }
                )
            }

            sizeModeRows(cfg: cfg)
        }

        FeatureSection(ImageStudioSettingsCopy.transparencySectionTitle) {
            jpegBackgroundRow(cfg: cfg)
        }
    }

    /// Formats this Mac can write, plus the saved one if it is missing (e.g. AVIF on an older macOS).
    func formatOptions(current: ImageOutputFormat) -> [ImageOutputFormat] {
        var formats = module.engine.writabilityProbe.availableOutputFormats
        if !formats.contains(current) {
            formats.append(current)
        }
        return formats
    }

    func qualityRow(cfg: ImageCompressorConfig) -> some View {
        let reason = ImageStudioSettingsRules.qualityDisabledReason(cfg)

        return SettingRow(ImageStudioSettingsCopy.qualityTitle, subtitle: reason ?? ImageStudioSettingsCopy.qualitySubtitle) {
            ToolboxChipPicker(
                ImageStudioSettingsCopy.qualityTitle,
                value: qualityBinding,
                options: ImageStudioPresets.qualityPercents.map { pct in
                    ToolboxChipOption("\(pct)%", value: pct, help: "Encode at \(pct)% quality")
                },
                accentColor: module.accentColor,
                custom: ToolboxChipCustomField(
                    range: ImageStudioPresets.qualityRange,
                    unit: "%",
                    help: "Pick any quality from 10% to 100%"
                )
            )
            .disabled(reason != nil)
            .help(reason ?? "")
        }
    }

    @ViewBuilder
    func sizeModeRows(cfg: ImageCompressorConfig) -> some View {
        switch cfg.sizingMode {
        case .noCap:
            EmptyView()

        case .maxDimension:
            Divider()
            SettingRow(ImageStudioSettingsCopy.maxSideTitle, subtitle: ImageStudioSettingsCopy.maxSideSubtitle) {
                ToolboxChipPicker(
                    ImageStudioSettingsCopy.maxSideTitle,
                    value: clampedBinding(\.maxDimensionPixels, clamp: ImageCompressorConfig.clampedMaxDimension),
                    options: ImageStudioPresets.maxDimensionPixels.map { px in
                        ToolboxChipOption("\(px) px", value: px, help: "Longest side up to \(px) px")
                    },
                    accentColor: module.accentColor,
                    custom: ToolboxChipCustomField(
                        range: ImageStudioPresets.maxDimensionRange,
                        step: 16,
                        unit: "px",
                        help: "Pick any size from 64 to 16384 px"
                    )
                )
            }

        case .percentage:
            Divider()
            SettingRow(ImageStudioSettingsCopy.scaleTitle, subtitle: ImageStudioSettingsCopy.scaleSubtitle) {
                ToolboxChipPicker(
                    ImageStudioSettingsCopy.scaleTitle,
                    value: clampedBinding(\.resizePercent, clamp: ImageCompressorConfig.clampedResizePercent),
                    options: ImageStudioPresets.resizePercents.map { pct in
                        ToolboxChipOption("\(pct)%", value: pct, help: "Scale to \(pct)%")
                    },
                    accentColor: module.accentColor,
                    custom: ToolboxChipCustomField(
                        range: ImageStudioPresets.resizePercentRange,
                        step: 5,
                        unit: "%",
                        help: "Pick any scale from 10% to 100%"
                    )
                )
            }

        case .exactDimensions:
            Divider()
            SettingRow(ImageStudioSettingsCopy.exactTitle, subtitle: ImageStudioSettingsCopy.exactSubtitle) {
                HStack(spacing: 6) {
                    ToolboxNumberField(
                        "Width",
                        value: clampedBinding(\.exactWidthPixels, clamp: ImageCompressorConfig.clampedExactDimension),
                        in: ImageStudioPresets.exactDimensionRange,
                        showsStepper: false,
                        fieldWidth: 72
                    )
                    Text("×")
                        .foregroundStyle(.secondary)
                    ToolboxNumberField(
                        "Height",
                        value: clampedBinding(\.exactHeightPixels, clamp: ImageCompressorConfig.clampedExactDimension),
                        in: ImageStudioPresets.exactDimensionRange,
                        unit: "px",
                        showsStepper: false,
                        fieldWidth: 72
                    )
                }
            }
            Divider()
            switchRow(
                ImageStudioSettingsCopy.aspectTitle,
                subtitle: ImageStudioSettingsCopy.aspectSubtitle,
                isOn: $configManager.config.imageCompressor.exactMaintainAspect
            )
            Divider()
            switchRow(
                ImageStudioSettingsCopy.enlargeTitle,
                subtitle: ImageStudioSettingsCopy.enlargeSubtitle,
                isOn: $configManager.config.imageCompressor.allowUpscale
            )

        case .targetSize:
            Divider()
            SettingRow(ImageStudioSettingsCopy.fileSizeTitle, subtitle: ImageStudioSettingsCopy.fileSizeSubtitle) {
                ToolboxChipPicker(
                    ImageStudioSettingsCopy.fileSizeTitle,
                    value: targetSizeKBBinding,
                    options: ImageStudioPresets.targetSizesKB.map { kb in
                        let label = ImageStudioPresets.sizeLabel(kb: kb)
                        return ToolboxChipOption(label, value: kb, help: "Keep each file under \(label)")
                    },
                    accentColor: module.accentColor,
                    custom: ToolboxChipCustomField(
                        range: ImageStudioPresets.targetSizeRangeKB,
                        step: 10,
                        unit: "KB",
                        help: "Pick any size from 10 KB to 100 MB"
                    )
                )
            }
        }
    }

    func jpegBackgroundRow(cfg: ImageCompressorConfig) -> some View {
        let reason = ImageStudioSettingsRules.jpegBackgroundDisabledReason(cfg)

        return SettingRow(
            ImageStudioSettingsCopy.jpegBackgroundTitle,
            subtitle: reason.map { "\(ImageStudioSettingsCopy.jpegBackgroundSubtitle) \($0)" }
                ?? ImageStudioSettingsCopy.jpegBackgroundSubtitle
        ) {
            ToolboxSegmentedControl(
                options: Array(ImageOpaqueBackground.allCases),
                selection: $configManager.config.imageCompressor.jpegAlphaBackground,
                accentColor: module.accentColor,
                isDisabled: reason != nil,
                label: { $0.label },
                helpText: { reason ?? "Fill transparent areas with \($0.label.lowercased())" }
            )
        }
    }

    // MARK: - Bindings

    var qualityBinding: Binding<Int> {
        Binding(
            get: { ImageStudioPresets.qualityPercent(configManager.config.imageCompressor.compressionQuality) },
            set: { ImageStudioPresets.setQuality(percent: $0, in: &configManager.config.imageCompressor) }
        )
    }

    var targetSizeKBBinding: Binding<Int> {
        Binding(
            get: { ImageStudioPresets.targetSizeKB(configManager.config.imageCompressor.targetSizeBytes) },
            set: { ImageStudioPresets.setTargetSize(kb: $0, in: &configManager.config.imageCompressor) }
        )
    }

    func clampedBinding(
        _ keyPath: WritableKeyPath<ImageCompressorConfig, Int>,
        clamp: @escaping (Int) -> Int
    ) -> Binding<Int> {
        Binding(
            get: { clamp(configManager.config.imageCompressor[keyPath: keyPath]) },
            set: { configManager.config.imageCompressor[keyPath: keyPath] = clamp($0) }
        )
    }
}
