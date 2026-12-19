import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension WindowSnapperSettingsView {
    // MARK: - Keyboard

    @ViewBuilder
    var keyboardTab: some View {
        let cfg = configManager.config.windowSnapper
        let activePreset = WindowSnapperShortcutPreset.matching(cfg.hotKeys)

        if !cfg.keyboardSnappingEnabled {
            ToolboxOffNotice(
                title: "Keyboard shortcuts are off",
                detail: "Turn them on to move the front window with these shortcuts.",
                accentColor: module.accentColor
            ) {
                configManager.config.windowSnapper.keyboardSnappingEnabled = true
            }
        }

        FeatureSection(
            "Shortcuts",
            subtitle: "Hold the keys to preview, release to snap, or press ⌫ to cancel."
        ) {
            SettingRow("Preset", subtitle: "Replaces every shortcut below.") {
                HStack(spacing: 6) {
                    ForEach(WindowSnapperShortcutPreset.allCases) { preset in
                        ToolboxPresetChip(
                            label: preset.chipLabel,
                            isSelected: activePreset == preset,
                            accentColor: module.accentColor
                        ) {
                            module.applyShortcutPreset(preset)
                        }
                        .help(preset.chipHelp)
                    }
                }
            }
            .toolboxRowAnchorHighlight(
                key: AnchorHighlightState.moduleKey(moduleID: module.id, anchor: .shortcuts),
                color: module.accentColor
            )

            ForEach(WindowSnapperShortcutGroup.allCases) { group in
                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text(group.title)
                        .toolboxFont(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(group.actions) { action in
                        hotKeyActionRow(action, cfg: cfg)
                    }
                }
            }
        }
        .id(ModuleFocusAnchor.shortcuts.rawValue)

        FeatureSection("Options") {
            SettingRow(
                "Cycle sizes",
                subtitle: "Press a half shortcut again for ⅔ and then ⅓."
            ) {
                ToolboxSwitch("Cycle sizes", isOn: $configManager.config.windowSnapper.cycleRepeatedDirectionShortcuts, accentColor: module.accentColor)
            }

            Divider()

            SettingRow("Center size", subtitle: "Window size for the Center shortcut.") {
                HStack(spacing: 6) {
                    ForEach([(0.60, 0.72, "Compact"), (0.70, 0.80, "Balanced"), (0.82, 0.88, "Large")], id: \.2) { w, h, label in
                        let isMatch = abs(cfg.centerWidthFraction - w) < 0.03 && abs(cfg.centerHeightFraction - h) < 0.03
                        let sizeText = "\(Int(round(w * 100)))% × \(Int(round(h * 100)))%"
                        ToolboxPresetChip(
                            label: label,
                            isSelected: isMatch,
                            accentColor: module.accentColor
                        ) {
                            configManager.config.windowSnapper.centerWidthFraction = w
                            configManager.config.windowSnapper.centerHeightFraction = h
                            module.flashCenterSizePreview(widthFraction: w, heightFraction: h, label: "\(label) \(sizeText)")
                        }
                        .help("\(sizeText) of the screen")
                    }
                }
            }

            HyperKeyHintStrip(message: "Use Caps Lock as a Hyper Key instead of holding ⌃ ⌥ ⌘.")
        }
    }

    func hotKeyActionRow(_ action: WindowSnapperHotKeyAction, cfg: WindowSnapperConfig) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(module.accentColor.opacity(0.14))
                    .frame(width: 24, height: 24)
                Image(systemName: action.symbolName)
                    .toolboxFont(.system(size: 11, weight: .semibold))
                    .foregroundStyle(readableAccent)
            }

            Text(action.label)
                .toolboxFont(.callout)
                .lineLimit(1)
                .help(actionHelp(for: action))

            Spacer(minLength: 8)

            ShortcutRecorderView(
                shortcut: cfg.hotKeys.shortcut(for: action),
                defaultShortcut: WindowSnapperHotKeys.toolboxSafe.shortcut(for: action),
                sourceID: action.sourceID,
                registrationKey: action.registrationName,
                accentColor: module.accentColor,
                prefersCompactLayout: true
            ) { newShortcut in
                configManager.config.windowSnapper.hotKeys.setShortcut(newShortcut, for: action)
            }
        }
        .padding(.vertical, 1)
        .opacity(cfg.keyboardSnappingEnabled ? 1.0 : 0.6)
    }

    // MARK: - Helpers

    var restoreProfileShortcutSettingRow: some View {
        SettingRow(
            "Press again to restore",
            subtitle: "Pressing a profile's shortcut again puts your windows back."
        ) {
            ToolboxSwitch("Press again to restore", isOn: $configManager.config.windowSnapper.restorePreviousWorkspaceOnShortcutToggle, accentColor: module.accentColor)
        }
    }

    var runningRegularApps: [NSRunningApplication] {
        let selfBundleID = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications
            .filter {
                $0.activationPolicy == .regular
                    && $0.bundleIdentifier != nil
                    && $0.bundleIdentifier != selfBundleID
            }
            .sorted {
                ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending
            }
    }

    @ViewBuilder
    func appIconView(bundleIdentifier: String, size: CGFloat) -> some View {
        WindowSnapperAppIconView(bundleIdentifier: bundleIdentifier, size: size)
    }

    func resolvedAppName(for bundleIdentifier: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier),
              let bundle = Bundle(url: url) else {
            return nil
        }
        return (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
    }

    func actionHelp(for action: WindowSnapperHotKeyAction) -> String {
        switch action {
        case .leftHalf, .rightHalf, .topHalf, .bottomHalf:
            return configManager.config.windowSnapper.cycleRepeatedDirectionShortcuts
                ? "Press again to cycle ½, ⅔, ⅓"
                : "Snap to this half"
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            return "Snap to this quarter"
        case .maximize:
            return "Fill the screen"
        case .center:
            return "Center the window at your Center size"
        case .previousDisplay, .nextDisplay:
            return "Move to the next screen, keeping the same zone"
        case .restorePreSnap:
            return "Back to the size before snapping"
        }
    }
}
