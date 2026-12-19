import SwiftUI

struct CapsLockHyperKeySectionView: View {
    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject private var hyperKey = ModuleRegistry.shared.hyperKey

    private var configBinding: Binding<HyperKeyConfig> {
        $configManager.config.hyperKey
    }

    var body: some View {
        let isEnabled = configManager.config.hyperKey.enabled
        FeatureSection(
            "Caps Lock Hyper Key",
            subtitle: "Turn Caps Lock into a dual-role modifier key: hold for the Toolbox chord, or tap quickly to toggle Caps Lock.",
            highlightKey: AnchorHighlightState.shortcutsKey(.hyperKey),
            highlightColor: .indigo
        ) {
            VStack(alignment: .leading, spacing: 12) {
                SettingRow(
                    "Enable Caps Lock Hyper Key",
                    subtitle: isEnabled
                        ? "Hold Caps Lock for ⌃ ⌥ ⌘ (the Toolbox chord); shortcuts at the Advanced modifier level use Hyper + Shift. A quick tap toggles Caps Lock."
                        : "Off — Caps Lock behaves normally. Turn on to use Caps Lock + Key across Toolbox and other apps."
                ) {
                    Toggle("", isOn: configBinding.enabled)
                        .labelsHidden()
                        .toggleStyle(StatusBarSwitchToggleStyle(onColor: .indigo))
                        .pointerCursor()
                }

                if isEnabled {
                    Divider()

                    if ModulePermissionBanner.isVisible(for: hyperKey, in: configManager.config) {
                        ModulePermissionBanner(module: hyperKey, style: .embedded)
                        Divider()
                    }

                    if let warning = hyperKey.externalCapsLockWarning {
                        externalWarningBanner(warning)
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle")
                                .toolboxFont(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text("Keep System Settings → Keyboard → Modifier Keys → Caps Lock set to “Caps Lock” so macOS delivers raw key presses.")
                                .toolboxFont(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Divider()

                    SettingRow(
                        "Tap Speed Threshold",
                        subtitle: "Presses shorter than \(configManager.config.hyperKey.tapThresholdMs) ms count as a tap; a tap toggles Caps Lock."
                    ) {
                        HStack(spacing: 10) {
                            Slider(
                                value: Binding(
                                    get: { Double(configManager.config.hyperKey.tapThresholdMs) },
                                    set: { configManager.config.hyperKey.tapThresholdMs = HyperKeyConfig.clampedTapThresholdMs(Int($0.rounded())) }
                                ),
                                in: Double(HyperKeyConfig.minTapThresholdMs)...Double(HyperKeyConfig.maxTapThresholdMs),
                                step: 10
                            )
                            .frame(width: 150)
                            .pointerCursor()

                            Text("\(configManager.config.hyperKey.tapThresholdMs) ms")
                                .toolboxFont(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 54, alignment: .trailing)
                        }
                    }

                    Divider()

                    liveKeyTesterStrip
                }
            }
        }
        .animation(.easeInOut(duration: 0.18), value: isEnabled)
    }

    private func externalWarningBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .padding(.top, 1)
            Text(message)
                .toolboxFont(.caption)
                .foregroundStyle(ToolboxTheme.readableAccentText(for: .orange))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.orange.opacity(0.28), lineWidth: 0.75)
        )
    }

    private var liveKeyTesterStrip: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill((hyperKey.isRunning ? Color.indigo : Color.secondary).opacity(0.18))
                    .frame(width: 26, height: 26)
                Image(systemName: "waveform.path")
                    .toolboxFont(.caption.weight(.semibold))
                    .foregroundStyle(hyperKey.isRunning ? ToolboxTheme.readableAccentText(for: .indigo) : .secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Live Key Tester")
                    .toolboxFont(.caption.weight(.semibold))
                if let event = hyperKey.lastLiveEvent {
                    Text(event.summary)
                        .toolboxFont(.caption)
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: .indigo))
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text("Press Caps Lock alone or Caps Lock + Key to see live tap/hold dispatch.")
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer(minLength: 8)

            StatusBadge(
                text: hyperKey.isRunning ? "Listening" : "Standby",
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
}

struct HyperKeyModuleSettingsView: View {
    @ObservedObject var module: HyperKeyModule

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            CapsLockHyperKeySectionView()

            FeatureSection(
                "Keyboard Shortcuts Hub",
                subtitle: "Inspect, search, test, and rebind every Toolbox shortcut from a single command center."
            ) {
                SettingRow(
                    "All Feature Shortcuts",
                    subtitle: "Browse the visual key map, filter unassigned chords, and resolve collisions."
                ) {
                    Button {
                        MainWindowController.shared.navState.navigate(to: .shortcuts)
                    } label: {
                        Label("Open Keyboard Shortcuts", systemImage: "keyboard")
                    }
                    .buttonStyle(.toolboxProminent)
                    .pointerCursor()
                }
            }
        }
    }
}
