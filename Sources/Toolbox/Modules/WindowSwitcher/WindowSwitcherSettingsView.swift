import AppKit
import SwiftUI

/// Window Switcher settings, one column: how to open it (trigger, Preview, current-app
/// shortcut), how it looks, which windows it lists, and excluded apps folded away.
/// The container shows the header, paused notice, permission banner (including the
/// optional Screen Recording line for thumbnails) and runtime errors.
struct WindowSwitcherSettingsView: View {
    private typealias Copy = WindowSwitcherSettingsSummary

    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject var module: WindowSwitcherModule
    private let showExcludedApps: Bool

    init(module: WindowSwitcherModule, showExcludedApps: Bool = false) {
        self.module = module
        self.showExcludedApps = showExcludedApps
    }

    private var cfg: WindowSwitcherConfig {
        configManager.config.windowSwitcher
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            openSection
            lookSection
            windowsShownSection
            excludedAppsEditor
        }
    }

    // MARK: - Open it

    /// Like `FeatureSection`, with the secondary Preview button at the header's trailing
    /// edge so the trigger row keeps its controls beside the label (page-local: the shared
    /// `FeatureSection` has no header accessory slot).
    private var openSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 12) {
                FeatureSectionHeader(title: Copy.openSectionTitle, subtitle: Copy.openSectionSubtitle)
                Spacer(minLength: 8)
                previewButton
            }
            SectionCard {
                openSectionRows
            }
        }
    }

    @ViewBuilder
    private var openSectionRows: some View {
        SettingRow(Copy.triggerRowTitle, subtitle: Copy.triggerSubtitle(cfg.triggerModifier)) {
            ToolboxSegmentedControl(
                options: Array(SwitcherTriggerModifier.allCases),
                selection: $configManager.config.windowSwitcher.triggerModifier,
                accentColor: module.accentColor,
                label: { $0.label },
                symbol: { _ in nil },
                helpText: { $0.explanation }
            )
            .pointerCursor()

            Text("+")
                .toolboxFont(.callout.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            KeyCapRow(tokens: [Copy.triggerKeyLabel(for: cfg)])
        }

        Divider()

        ToolboxShortcutRow(
            moduleID: module.id,
            title: Copy.currentAppTitle,
            subtitle: Copy.currentAppSubtitle,
            shortcut: cfg.currentAppOnlyShortcut,
            defaultShortcut: ShortcutSpec.none,
            sourceID: Copy.currentAppSourceID,
            registrationKey: module.currentAppHotKeyName,
            accentColor: module.accentColor,
            showsHyperKeyTip: true
        ) { newShortcut in
            configManager.config.windowSwitcher.currentAppOnlyShortcut = newShortcut
        }
    }

    private var previewButton: some View {
        let appEnabled = configManager.config.general.appEnabled
        return Button {
            module.openPreviewHUD()
        } label: {
            Label(Copy.previewTitle, systemImage: "rectangle.stack")
        }
        .buttonStyle(.toolboxSecondary)
        .disabled(!appEnabled)
        .help(Copy.previewButtonHelp(appEnabled: appEnabled))
        .pointerCursor(appEnabled)
    }

    // MARK: - Look

    private var lookSection: some View {
        FeatureSection(Copy.lookSectionTitle) {
            SettingRow(Copy.styleTitle, subtitle: Copy.styleSubtitle(cfg.layoutStyle)) {
                ToolboxSegmentedControl(
                    options: Array(SwitcherLayoutStyle.allCases),
                    selection: $configManager.config.windowSwitcher.layoutStyle,
                    accentColor: module.accentColor,
                    label: { Copy.styleLabel($0) },
                    symbol: { $0.symbolName }
                )
                .pointerCursor()
            }

            Divider()

            SettingRow(Copy.thumbnailsTitle, subtitle: Copy.thumbnailsSubtitle) {
                ToolboxSwitch(
                    Copy.thumbnailsTitle,
                    isOn: $configManager.config.windowSwitcher.showThumbnails,
                    accentColor: module.accentColor
                )
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                SettingRow(Copy.quickKeysTitle, subtitle: Copy.quickKeysSubtitle) {
                    ToolboxSwitch(
                        Copy.quickKeysTitle,
                        isOn: $configManager.config.windowSwitcher.enableQuickActions,
                        accentColor: module.accentColor
                    )
                }
                quickKeysLine
            }
        }
    }

    /// W close · M minimize · H hide · Q quit · / filter, as key caps. The four quick
    /// actions dim when the switch is off; "/" filter always works.
    private var quickKeysLine: some View {
        let enabled = cfg.enableQuickActions
        let keys = Copy.quickKeys
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                ForEach(keys) { quickKeyItem($0, enabled: enabled) }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    ForEach(keys.prefix(3)) { quickKeyItem($0, enabled: enabled) }
                }
                HStack(spacing: 14) {
                    ForEach(keys.dropFirst(3)) { quickKeyItem($0, enabled: enabled) }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Copy.quickKeysLine(quickActionsEnabled: enabled))
    }

    private func quickKeyItem(_ item: WindowSwitcherQuickKey, enabled: Bool) -> some View {
        HStack(spacing: 5) {
            KeyCapRow(tokens: [item.key], size: .small)
            Text(item.action)
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
        }
        .opacity(item.needsQuickActions && !enabled ? 0.4 : 1)
        .fixedSize()
    }

    // MARK: - Windows shown

    private var windowsShownSection: some View {
        FeatureSection(Copy.windowsSectionTitle, subtitle: Copy.windowsSectionSubtitle) {
            ForEach(Array(WindowSwitcherWindowFilter.allCases.enumerated()), id: \.element.id) { index, filter in
                if index > 0 {
                    Divider()
                }
                SettingRow(filter.title, subtitle: filter.subtitle) {
                    ToolboxSwitch(
                        filter.title,
                        isOn: filterBinding(filter),
                        accentColor: module.accentColor
                    )
                }
            }
        }
    }

    private func filterBinding(_ filter: WindowSwitcherWindowFilter) -> Binding<Bool> {
        Binding(
            get: { configManager.config.windowSwitcher[keyPath: filter.keyPath] },
            set: { configManager.config.windowSwitcher[keyPath: filter.keyPath] = $0 }
        )
    }

    // MARK: - Excluded apps

    private var excludedAppsEditor: some View {
        let names = cfg.excludedBundleIDs.map {
            ToolboxAppCandidate.installed(bundleIdentifier: $0)?.name ?? $0
        }
        return ToolboxAppListEditor(
            title: Copy.excludedAppsTitle,
            bundleIDs: $configManager.config.windowSwitcher.excludedBundleIDs,
            accentColor: module.accentColor,
            emptyMessage: Copy.excludedAppsEmpty,
            summary: Copy.excludedAppsSummary(names: names),
            symbol: "eye.slash",
            isCollapsible: true,
            startsExpanded: showExcludedApps
        )
    }
}
