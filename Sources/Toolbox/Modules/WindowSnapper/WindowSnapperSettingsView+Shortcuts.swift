import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension WindowSnapperSettingsView {
    // MARK: - Tab 4: Shortcuts

    @ViewBuilder
    var shortcutsAndHistoryTab: some View {
        let cfg = configManager.config.windowSnapper

        FeatureSection(
            "Keyboard Snapping Behavior",
            subtitle: "Hold shortcut modifiers to preview & cycle zones, release to snap, or press ⌫ Backspace to cancel."
        ) {
            SettingRow(
                "Enable keyboard shortcuts",
                subtitle: "Turn global window placement and display-hopping hotkeys on or off."
            ) {
                Toggle("", isOn: $configManager.config.windowSnapper.keyboardSnappingEnabled)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .pointerCursor()
            }
            .toolboxRowAnchorHighlight(
                key: AnchorHighlightState.moduleKey(moduleID: module.id, anchor: .shortcuts),
                color: module.accentColor
            )

            Divider()

            SettingRow(
                "Cycle 1/2, 2/3, 1/3 on repeat press",
                subtitle: "Pressing Left, Right, Top, or Bottom repeatedly cycles sizes cleanly."
            ) {
                Toggle("", isOn: $configManager.config.windowSnapper.cycleRepeatedDirectionShortcuts)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .pointerCursor()
            }

            Divider()

            SettingRow(
                "Show snap confirmation toasts",
                subtitle: "Display a compact HUD pill naming the snapped window and target zone."
            ) {
                Toggle("", isOn: $configManager.config.windowSnapper.showSnapHUDToasts)
                    .labelsHidden()
                    .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                    .pointerCursor()
            }

            Divider()

            SettingRow(
                "Center window size",
                subtitle: "Target screen fraction when invoking the Center shortcut."
            ) {
                HStack(spacing: 6) {
                    ForEach([(0.60, 0.72, "Compact 60×72%"), (0.70, 0.80, "Balanced 70×80%"), (0.82, 0.88, "Large 82×88%")], id: \.2) { w, h, label in
                        let isMatch = abs(cfg.centerWidthFraction - w) < 0.03 && abs(cfg.centerHeightFraction - h) < 0.03
                        ToolboxPresetChip(
                            label: label,
                            isSelected: isMatch,
                            accentColor: module.accentColor
                        ) {
                            configManager.config.windowSnapper.centerWidthFraction = w
                            configManager.config.windowSnapper.centerHeightFraction = h
                            module.flashCenterSizePreview(widthFraction: w, heightFraction: h, label: label)
                        }
                        .help("Preview \(Int(round(w * 100)))% × \(Int(round(h * 100)))% centered window on screen")
                    }
                }
            }

            HyperKeyHintStrip(message: "Enable Caps Lock Hyper Key to snap windows with Caps Lock + Arrow / Key instead of holding ⌃ ⌥ ⌘.")
        }
        .id(ModuleFocusAnchor.shortcuts.rawValue)

        FeatureCardGridSection(
            "Shortcut Preset",
            subtitle: "Apply conflict-free Control + Option + Command chords or switch to classic Rectangle-style bindings."
        ) {
            ToolboxAdaptiveCardGrid(wideColumns: 3, narrowColumns: 1, wideMinWidth: 520, spacing: 10) {
                SelectableOptionCard(
                    title: WindowSnapperShortcutPreset.toolboxSafe.label,
                    subtitle: "Control + Option + Command chords designed to avoid macOS, Terminal, and IDE shortcut collisions.",
                    symbolName: "keyboard.badge.ellipsis",
                    accentColor: module.accentColor,
                    badge: "Conflict-Free",
                    isSelected: cfg.hotKeys == WindowSnapperHotKeys.toolboxSafe
                ) {
                    module.applyShortcutPreset(.toolboxSafe)
                }

                SelectableOptionCard(
                    title: WindowSnapperShortcutPreset.rectangleStyle.label,
                    subtitle: "Familiar Control + Option arrow keys, Return to maximize, and classic corner or display chords.",
                    symbolName: "rectangle.split.2x1",
                    accentColor: module.accentColor,
                    badge: "Classic",
                    isSelected: cfg.hotKeys == WindowSnapperHotKeys.rectangleStyle
                ) {
                    module.applyShortcutPreset(.rectangleStyle)
                }

                SelectableOptionCard(
                    title: WindowSnapperShortcutPreset.manual.label,
                    subtitle: "Start with empty shortcut slots so you can bind only the specific window placements you want.",
                    symbolName: "slider.horizontal.3",
                    accentColor: module.accentColor,
                    badge: "Unbound",
                    isSelected: cfg.hotKeys == WindowSnapperHotKeys.unbound
                ) {
                    module.applyShortcutPreset(.manual)
                }
            }
        }

        FeatureSection(
            "Window Placement Shortcuts",
            subtitle: "Customize individual shortcuts by category. Collisions with other Toolbox modules or macOS are flagged inline."
        ) {
            if !cfg.keyboardSnappingEnabled {
                HStack(spacing: 8) {
                    StatusBadge(text: "Shortcuts Off", color: .orange)
                    Text("Turn on Enable keyboard shortcuts above to activate these bindings.")
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.bottom, 2)
            }

            ToolboxSegmentedControl(
                options: Array(WindowSnapperShortcutCategory.allCases),
                selection: $uiState.shortcutCategory,
                accentColor: module.accentColor,
                isFullWidth: true,
                label: { $0.label }
            )

            ForEach(uiState.shortcutCategory.actions) { action in
                Divider()
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(module.accentColor.opacity(0.14))
                            .frame(width: 28, height: 28)
                        Image(systemName: action.symbolName)
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(action.label)
                            .toolboxFont(.callout.weight(.medium))
                        Text(actionSubtitle(for: action))
                            .toolboxFont(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    ShortcutRecorderView(
                        shortcut: cfg.hotKeys.shortcut(for: action),
                        defaultShortcut: WindowSnapperHotKeys.toolboxSafe.shortcut(for: action),
                        sourceID: action.sourceID,
                        registrationKey: action.registrationName,
                        accentColor: module.accentColor
                    ) { newShortcut in
                        configManager.config.windowSnapper.hotKeys.setShortcut(newShortcut, for: action)
                    }
                }
                .opacity(cfg.keyboardSnappingEnabled ? 1.0 : 0.62)
            }
        }

        FeatureSection(
            "Workspace Profile Shortcuts",
            subtitle: "Bind global shortcuts to apply saved workspace profiles in one keystroke."
        ) {
            restoreProfileShortcutSettingRow

            Divider()

            if cfg.profiles.isEmpty {
                Text("No workspace profiles saved yet. Create a profile in the Profiles tab to assign a shortcut.")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(cfg.profiles.enumerated()), id: \.element.id) { idx, profile in
                    if idx > 0 {
                        Divider()
                    }
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 7)
                                .fill(module.accentColor.opacity(0.14))
                                .frame(width: 28, height: 28)
                            Image(systemName: profile.symbolName)
                                .toolboxFont(.caption.weight(.semibold))
                                .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(profile.name)
                                    .toolboxFont(.callout.weight(.medium))
                                    .lineLimit(1)
                                if let firstOverride = profile.displayLayoutOverrides.first {
                                    StatusBadge(
                                        text: firstOverride.hasCustomDividerProportions
                                            ? "\(firstOverride.presetKind.label) · Adjusted"
                                            : firstOverride.presetKind.label,
                                        color: module.accentColor
                                    )
                                }
                            }
                            let effectiveShortcutRules = profile.effectiveAppRules(forDisplayCount: displayRegistry.connectedDisplays.count)
                            Text(
                                effectiveShortcutRules.isEmpty
                                    ? "Layout only"
                                    : "\(effectiveShortcutRules.count) app\(effectiveShortcutRules.count == 1 ? "" : "s") assigned"
                            )
                            .toolboxFont(.caption2)
                            .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        ShortcutRecorderView(
                            shortcut: profile.shortcut,
                            sourceID: "window_snapper.profile.\(profile.id)",
                            registrationKey: "window_snapper.profile.\(profile.id)",
                            accentColor: module.accentColor
                        ) { newShortcut in
                            if let targetIdx = configManager.config.windowSnapper.profiles.firstIndex(where: { $0.id == profile.id }) {
                                configManager.config.windowSnapper.profiles[targetIdx].shortcut = newShortcut
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    var restoreProfileShortcutSettingRow: some View {
        SettingRow(
            "Press again to restore previous layout",
            subtitle: "First press (shortcut, Apply button, or status bar menu) opens this workspace; pressing it again returns windows and hidden apps to how they were before."
        ) {
            Toggle("", isOn: $configManager.config.windowSnapper.restorePreviousWorkspaceOnShortcutToggle)
                .labelsHidden()
                .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                .pointerCursor()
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

    func actionSubtitle(for action: WindowSnapperHotKeyAction) -> String {
        switch action {
        case .leftHalf, .rightHalf, .topHalf, .bottomHalf:
            return "Cycles 1/2, 2/3, 1/3 on repeated presses"
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            return "Snaps window into display quadrant"
        case .maximize:
            return "Fills the usable display area edge-to-edge"
        case .center:
            return "Centers window using your configured size fraction"
        case .previousDisplay, .nextDisplay:
            return "Moves window to adjacent display preserving zone proportion"
        case .restorePreSnap:
            return "Returns focused window to its pre-snap frame"
        }
    }
}
