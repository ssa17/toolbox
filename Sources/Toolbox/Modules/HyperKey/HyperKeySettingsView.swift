import SwiftUI

/// Whether the "Not working?" disclosure is open (`@State` needs SwiftUIMacros).
@MainActor
final class CapsLockHyperKeySectionUIState: ObservableObject {
    @Published var showTroubleshooting: Bool
    /// A reset of a permission that is still allowed, waiting for the user to confirm.
    @Published var pendingPermissionReset: ModulePermissionNeed.Kind?

    init(showTroubleshooting: Bool = false) {
        self.showTroubleshooting = showTroubleshooting
    }
}

/// "Caps Lock as Hyper Key" on the Keyboard Shortcuts hub: the on/off switch, the shared
/// permission banner, a neutral notice when something else remaps Caps Lock, tap speed
/// chips, the live key tester, and a collapsed "Not working?" disclosure. The hub gives the
/// whole view `ShortcutsHubAnchor.hyperKey` as its id; the section card flashes on arrival.
struct CapsLockHyperKeySectionView: View {
    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject private var hyperKey = ModuleRegistry.shared.hyperKey
    @StateObject private var uiState: CapsLockHyperKeySectionUIState

    private let previewExternalWarning: String?

    private typealias Copy = HyperKeySettingsSummary
    private let tint: Color = .indigo

    /// `previewExternalWarning` and `showTroubleshooting` are for `SnapshotRunner`; the hub
    /// uses the defaults.
    init(previewExternalWarning: String? = nil, showTroubleshooting: Bool = false) {
        self.previewExternalWarning = previewExternalWarning
        _uiState = StateObject(wrappedValue: CapsLockHyperKeySectionUIState(showTroubleshooting: showTroubleshooting))
    }

    private var externalWarning: String? {
        previewExternalWarning ?? hyperKey.externalCapsLockWarning
    }

    private var missingPermissionKinds: [ModulePermissionNeed.Kind] {
        Copy.permissionKinds.filter { !hyperKey.isPermissionGranted($0) }
    }

    var body: some View {
        let cfg = configManager.config
        let layout = HyperKeySectionLayout.resolve(
            isEnabled: cfg.hyperKey.enabled,
            needsPermission: ModulePermissionBanner.isVisible(for: hyperKey, in: cfg),
            hasExternalWarning: externalWarning != nil
        )

        VStack(alignment: .leading, spacing: 12) {
            FeatureSection(
                Copy.sectionTitle,
                highlightKey: Copy.highlightKey,
                highlightColor: tint
            ) {
                ForEach(Array(layout.rows.enumerated()), id: \.element) { index, row in
                    if index > 0 {
                        Divider()
                    }
                    rowView(row, config: cfg.hyperKey)
                }
            }

            if layout.showsTroubleshooting {
                ToolboxDisclosureCard(
                    title: Copy.troubleshootingTitle,
                    summary: Copy.troubleshootingSummary(
                        missing: missingPermissionKinds,
                        hasExternalWarning: externalWarning != nil
                    ),
                    symbol: "questionmark.circle",
                    accentColor: tint,
                    isExpanded: $uiState.showTroubleshooting
                ) {
                    troubleshootingRows
                }
            }
        }
        .animation(.easeInOut(duration: 0.18), value: cfg.hyperKey.enabled)
        .alert(
            uiState.pendingPermissionReset.map(Copy.resetConfirmTitle) ?? "",
            isPresented: Binding(
                get: { uiState.pendingPermissionReset != nil },
                set: { if !$0 { uiState.pendingPermissionReset = nil } }
            ),
            presenting: uiState.pendingPermissionReset
        ) { kind in
            Button("Cancel", role: .cancel) {}
            Button(Copy.resetConfirmButton, role: .destructive) {
                hyperKey.resetPermission(kind)
            }
        } message: { kind in
            Text(Copy.resetConfirmMessage(kind))
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func rowView(_ row: HyperKeySectionLayout.Row, config: HyperKeyConfig) -> some View {
        switch row {
        case .toggle:
            SettingRow(Copy.switchTitle, subtitle: Copy.switchSubtitle(isEnabled: config.enabled)) {
                ToolboxSwitch(Copy.switchTitle, isOn: $configManager.config.hyperKey.enabled, accentColor: tint)
            }
        case .permissionBanner:
            ModulePermissionBanner(module: hyperKey, style: .embedded)
        case .externalWarning:
            if let externalWarning {
                externalWarningNotice(externalWarning)
            }
        case .tapSpeed:
            SettingRow(Copy.tapSpeedTitle, subtitle: Copy.tapSpeedSubtitle(config.tapThresholdMs)) {
                tapSpeedChips
            }
        case .tryIt:
            liveKeyTesterStrip
        }
    }

    private var tapSpeedChips: some View {
        ToolboxChipPicker(
            Copy.tapSpeedTitle,
            value: Binding(
                get: { configManager.config.hyperKey.tapThresholdMs },
                set: { configManager.config.hyperKey.tapThresholdMs = Copy.committedTapThreshold($0) }
            ),
            options: Copy.tapSpeedPresets.map {
                ToolboxChipOption($0.label, value: $0.milliseconds, help: Copy.tapSpeedHelp($0))
            },
            accentColor: tint,
            custom: ToolboxChipCustomField(
                range: Copy.customTapRange,
                step: Copy.customTapStep,
                unit: "ms",
                help: Copy.customTapHelp
            )
        )
    }

    /// Neutral notice (not orange: it is not a permission). The detail comes from the
    /// remapper and says which key Caps Lock is mapped to and what to change.
    private func externalWarningNotice(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .toolboxFont(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(Copy.externalWarningTitle)
                    .toolboxFont(.callout.weight(.semibold))
                Text(message)
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(Copy.openKeyboardSettingsTitle) {
                    Copy.openKeyboardSettings()
                }
                .buttonStyle(.toolboxSecondary)
                .controlSize(.small)
                .focusEffectDisabled()
                .help(Copy.openKeyboardSettingsHelp)
                .pointerCursor()
                .padding(.top, 6)
            }
            .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
    }

    private var liveKeyTesterStrip: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill((hyperKey.isRunning ? tint : Color.secondary).opacity(0.18))
                    .frame(width: 26, height: 26)
                Image(systemName: "waveform.path")
                    .toolboxFont(.caption.weight(.semibold))
                    .foregroundStyle(hyperKey.isRunning ? ToolboxTheme.readableAccentText(for: tint) : .secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(Copy.tryItTitle)
                    .toolboxFont(.caption.weight(.semibold))
                if let event = hyperKey.lastLiveEvent {
                    Text(event.summary)
                        .toolboxFont(.caption)
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: tint))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(event.summary)
                } else {
                    Text(Copy.tryItIdle)
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer(minLength: 8)

            StatusBadge(
                text: Copy.tryItStatus(isRunning: hyperKey.isRunning),
                color: hyperKey.isRunning ? .green : .secondary
            )
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }

    // MARK: - Not working?

    @ViewBuilder
    private var troubleshootingRows: some View {
        SettingRow(Copy.modifierKeysTitle, subtitle: Copy.modifierKeysHint) {
            Button(Copy.openKeyboardSettingsTitle) {
                Copy.openKeyboardSettings()
            }
            .buttonStyle(.toolboxSecondary)
            .controlSize(.small)
            .focusEffectDisabled()
            .help(Copy.openKeyboardSettingsHelp)
            .pointerCursor()
        }

        Divider()

        SettingRow(Copy.permissionsTitle, subtitle: Copy.permissionsStatus(missing: missingPermissionKinds)) {
            ToolboxMenuButton(title: Copy.permissionsMenuTitle) {
                permissionMenuItems
            }
            .controlSize(.small)
            .help(Copy.permissionsMenuHelp)
        }

        Divider()

        SettingRow(Copy.shiftTitle, subtitle: Copy.shiftHint) {
            EmptyView()
        }
    }

    private var permissionMenuItems: [ToolboxMenuItem] {
        let module = hyperKey
        let uiState = uiState
        var items: [ToolboxMenuItem] = Copy.permissionKinds.map { kind in
            .action(title: Copy.openPermissionTitle(kind), symbolName: "gearshape") {
                module.openPermissionSettings(kind)
            }
        }
        items.append(.divider)
        items += Copy.permissionKinds.map { kind in
            .action(
                title: Copy.resetPermissionTitle(kind),
                symbolName: "arrow.counterclockwise",
                isDisabled: PermissionsManager.shared.isResettingPermission(kind)
            ) {
                if Copy.needsResetConfirmation(isGranted: module.isPermissionGranted(kind)) {
                    uiState.pendingPermissionReset = kind
                } else {
                    module.resetPermission(kind)
                }
            }
        }
        return items
    }
}

/// Module page for Keyboard Shortcuts & Hyper Key (not in the sidebar; the hub hosts the
/// section). Keeps the section and a link to the hub.
struct HyperKeyModuleSettingsView: View {
    @ObservedObject var module: HyperKeyModule

    private typealias Copy = HyperKeySettingsSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            CapsLockHyperKeySectionView()

            FeatureSection(Copy.hubSectionTitle) {
                SettingRow(Copy.hubRowTitle, subtitle: Copy.hubRowSubtitle) {
                    Button {
                        MainWindowController.shared.navState.navigate(to: .shortcuts)
                    } label: {
                        Label(Copy.hubButtonTitle, systemImage: "keyboard")
                    }
                    .buttonStyle(.toolboxProminent)
                    .pointerCursor()
                }
            }
        }
    }
}
