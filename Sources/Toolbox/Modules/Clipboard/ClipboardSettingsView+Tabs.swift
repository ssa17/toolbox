import SwiftUI

extension ClipboardSettingsView {
    // MARK: - History

    @ViewBuilder
    var historyTab: some View {
        let cfg = configManager.config.clipboard
        let isCustomLimit = uiState.isCustomLimitSelected || !ClipboardHistorySizePresets.isPreset(cfg.maxItems)
        let unpinnedCount = module.entries.filter { !$0.isPinned }.count
        let hasUnpinned = unpinnedCount > 0

        FeatureSection("History") {
            SettingRow("Keep up to", subtitle: "Older unpinned clips drop off. Pins always stay.") {
                HStack(spacing: 6) {
                    ForEach(ClipboardHistorySizePresets.values, id: \.self) { count in
                        ToolboxPresetChip(
                            label: "\(count)",
                            isSelected: !isCustomLimit && cfg.maxItems == count,
                            accentColor: module.accentColor
                        ) {
                            uiState.isCustomLimitSelected = false
                            configManager.config.clipboard.maxItems = count
                            uiState.limitText = String(count)
                        }
                        .help("Keep the last \(count) clips")
                    }
                    ToolboxPresetChip(
                        label: "Custom",
                        isSelected: isCustomLimit,
                        accentColor: module.accentColor
                    ) {
                        uiState.isCustomLimitSelected = true
                        uiState.limitText = String(configManager.config.clipboard.maxItems)
                    }
                    .help("Pick any amount from 1 to 5000")
                }
            }

            if isCustomLimit {
                Divider()

                numberRow(
                    "Custom amount",
                    unit: "clips",
                    text: $uiState.limitText,
                    value: $configManager.config.clipboard.maxItems,
                    range: ClipboardHistorySizePresets.range,
                    step: 5,
                    isFocused: $isLimitFocused
                )
            }

            Divider()

            SettingRow("Skip duplicates", subtitle: "Copying something again moves it to the top.") {
                settingsSwitch($configManager.config.clipboard.deduplicate, label: "Skip duplicates")
            }

            Divider()

            SettingRow("Keep after quitting", subtitle: "Save unpinned clips on this Mac.") {
                settingsSwitch($configManager.config.clipboard.persistHistory, label: "Keep after quitting")
            }

            Divider()

            SettingRow("Skip passwords", subtitle: "Ignore clips that password managers mark secret.") {
                settingsSwitch($configManager.config.clipboard.ignoreConcealedTypes, label: "Skip passwords")
            }
        }

        FeatureSection("Clean Up") {
            SettingRow(
                "Unpinned clips",
                subtitle: "\(unpinnedCount) saved · Pinned clips stay."
            ) {
                Button("Clear Unpinned", role: .destructive) {
                    uiState.showClearConfirmation = true
                }
                .buttonStyle(.toolboxDestructive)
                .disabled(!hasUnpinned)
                .help(hasUnpinned ? "Remove every unpinned clip" : "No unpinned clips to clear")
                .pointerCursor(hasUnpinned)
                .confirmationDialog(
                    "Clear all unpinned clips?",
                    isPresented: $uiState.showClearConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Clear Unpinned", role: .destructive) {
                        module.clearHistory(keepPinned: true)
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This can't be undone. Pinned clips stay.")
                }
            }
        }
    }

    // MARK: - Images

    @ViewBuilder
    var imagesTab: some View {
        let cfg = configManager.config.clipboard
        let imageCount = module.entries.filter { $0.kind == .image }.count
        let hasPinnedImages = module.entries.contains { $0.kind == .image && $0.isPinned }
        let hasImageCache = imageCount > 0 || module.imageDiskUsage > 0
        let diskUsage = ByteCountFormatter.string(fromByteCount: module.imageDiskUsage, countStyle: .file)

        if !cfg.captureImages {
            ToolboxOffNotice(
                title: "Images are off",
                detail: "Turn them on to keep screenshots and copied images.",
                accentColor: module.accentColor
            ) {
                configManager.config.clipboard.captureImages = true
            }
        }

        FeatureSection("Images") {
            SettingRow("Keep up to", subtitle: "Also capped by the total clip limit. Pinned images stay.") {
                stepperValue(
                    "\(cfg.maxImageItems) \(cfg.maxImageItems == 1 ? "image" : "images")",
                    value: $configManager.config.clipboard.maxImageItems,
                    range: 1...100
                )
            }

            Divider()

            SettingRow("Size limit", subtitle: "Bigger images are skipped.") {
                stepperValue(
                    "\(cfg.maxImageSizeMB) MB",
                    value: $configManager.config.clipboard.maxImageSizeMB,
                    range: 1...100
                )
            }
        }
        .opacity(cfg.captureImages ? 1.0 : 0.6)

        FeatureSection("Storage") {
            SettingRow(
                "Saved images",
                subtitle: "\(imageCount) \(imageCount == 1 ? "image" : "images") · \(diskUsage) on disk"
            ) {
                Button("Clear Images", role: .destructive) {
                    uiState.showClearImageConfirmation = true
                }
                .buttonStyle(.toolboxDestructive)
                .disabled(!hasImageCache)
                .help(hasImageCache ? "Delete saved images" : "No saved images to clear")
                .pointerCursor(hasImageCache)
                .confirmationDialog(
                    "Clear saved images?",
                    isPresented: $uiState.showClearImageConfirmation,
                    titleVisibility: .visible
                ) {
                    Button(hasPinnedImages ? "Clear Unpinned Images" : "Clear Images", role: .destructive) {
                        module.clearImageCache(keepPinned: true)
                    }
                    if hasPinnedImages {
                        Button("Clear All Images", role: .destructive) {
                            module.clearImageCache(keepPinned: false)
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(hasPinnedImages ? "Pinned images stay unless you choose Clear All Images." : "This can't be undone.")
                }
            }
        }
        .onAppear {
            module.refreshImageDiskUsage()
        }
    }

    func stepperValue(_ text: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack(spacing: 8) {
            Text(text)
                .toolboxFont(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            Stepper("", value: value, in: range)
                .labelsHidden()
                .pointerCursor()
        }
    }

    // MARK: - Dropdown

    @ViewBuilder
    var dropdownTab: some View {
        let cfg = configManager.config.clipboard
        let activeSize: ClipboardDropdownSizePreset = uiState.isCustomSizeSelected
            ? .custom
            : ClipboardDropdownSizePreset.matching(width: cfg.popoverWidth, height: cfg.popoverHeight)

        FeatureSection("Size") {
            SettingRow("Dropdown size", subtitle: "\(cfg.popoverWidth) × \(cfg.popoverHeight) px") {
                ToolboxSegmentedControl(
                    options: Array(ClipboardDropdownSizePreset.allCases),
                    selection: Binding(
                        get: { activeSize },
                        set: { selectSizePreset($0) }
                    ),
                    accentColor: module.accentColor,
                    label: { $0.rawValue }
                )
            }

            if activeSize == .custom {
                Divider()

                numberRow(
                    "Width",
                    unit: "px",
                    text: $uiState.widthText,
                    value: $configManager.config.clipboard.popoverWidth,
                    range: 320...680,
                    step: 20,
                    isFocused: $isWidthFocused
                )

                Divider()

                numberRow(
                    "Height",
                    unit: "px",
                    text: $uiState.heightText,
                    value: $configManager.config.clipboard.popoverHeight,
                    range: 260...720,
                    step: 20,
                    isFocused: $isHeightFocused
                )
            }
        }

        FeatureSection("Keys", subtitle: "These work while the dropdown is open.") {
            ForEach(Array(ClipboardDropdownKeyGroup.allCases.enumerated()), id: \.element.id) { index, group in
                if index > 0 {
                    Divider()
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(group.title)
                        .toolboxFont(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ToolboxAdaptiveCardGrid(wideColumns: 2, narrowColumns: 1, wideMinWidth: 480, spacing: 8) {
                        ForEach(group.items) { item in
                            keyTile(item)
                        }
                    }
                }
            }
        }
    }

    func selectSizePreset(_ preset: ClipboardDropdownSizePreset) {
        if let dims = preset.dimensions {
            uiState.isCustomSizeSelected = false
            configManager.config.clipboard.popoverWidth = dims.width
            configManager.config.clipboard.popoverHeight = dims.height
            uiState.widthText = String(dims.width)
            uiState.heightText = String(dims.height)
        } else {
            uiState.isCustomSizeSelected = true
            uiState.widthText = String(configManager.config.clipboard.popoverWidth)
            uiState.heightText = String(configManager.config.clipboard.popoverHeight)
        }
    }

    func keyTile(_ item: ClipboardDropdownKey) -> some View {
        HStack(spacing: 8) {
            Text(item.label)
                .toolboxFont(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                ForEach(Array(item.keys.enumerated()), id: \.offset) { index, key in
                    if index > 0 {
                        Text("/")
                            .toolboxFont(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    ShortcutPill(text: key)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
        )
    }
}
