import SwiftUI

@MainActor
final class CleanLockSettingsUIState: ObservableObject {
    @Published var showOtherWays: Bool

    init(showOtherWays: Bool = false) {
        self.showOtherWays = showOtherWays
    }
}

/// Keyboard Lock settings: one "Lock" section with the Lock button, the duration chips,
/// the mouse switch and a visible safety line, then the other unlock methods folded away.
struct CleanLockSettingsView: View {
    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject var module: CleanLockModule
    @StateObject private var uiState: CleanLockSettingsUIState

    init(module: CleanLockModule, showOtherWays: Bool = false) {
        self.module = module
        _uiState = StateObject(wrappedValue: CleanLockSettingsUIState(showOtherWays: showOtherWays))
    }

    private var actionState: CleanLockActionState {
        CleanLockActionState.resolve(
            appEnabled: configManager.config.general.appEnabled,
            accessibilityGranted: permissions.isAccessibilityGranted,
            isLocked: module.isLocked,
            remainingSeconds: module.remainingSeconds
        )
    }

    private var durationSelection: Binding<Int> {
        Binding(
            get: { CleanLockConfig.clampedDuration(configManager.config.cleanLock.durationSeconds) },
            set: { configManager.config.cleanLock.durationSeconds = CleanLockConfig.clampedDuration($0) }
        )
    }

    var body: some View {
        let cfg = configManager.config.cleanLock
        let state = actionState

        VStack(alignment: .leading, spacing: 18) {
            FeatureSection("Lock") {
                SettingRow(
                    CleanLockSettingsSummary.statusTitle(state: state, lockMouseAndTrackpad: cfg.lockMouseAndTrackpad),
                    subtitle: CleanLockSettingsSummary.statusDetail(state: state, lockMouseAndTrackpad: cfg.lockMouseAndTrackpad)
                ) {
                    lockButton(state: state, durationSeconds: cfg.durationSeconds)
                }

                Divider()

                SettingRow("Unlocks after", subtitle: CleanLockSettingsSummary.durationSubtitle) {
                    ToolboxChipPicker(
                        "Unlocks after",
                        selection: durationSelection,
                        options: CleanLockSettingsSummary.durationChipValues(for: cfg.durationSeconds).map {
                            ToolboxChipOption(
                                CleanLockSettingsSummary.durationChipLabel($0),
                                value: $0,
                                help: "Unlock after \(CleanLockSettingsSummary.durationPhrase($0))"
                            )
                        },
                        accentColor: module.accentColor
                    )
                }

                Divider()

                SettingRow("Also lock mouse and trackpad", subtitle: "Blocks clicks and scrolling. The pointer still moves.") {
                    ToolboxSwitch(
                        "Also lock mouse and trackpad",
                        isOn: $configManager.config.cleanLock.lockMouseAndTrackpad,
                        accentColor: module.accentColor
                    )
                }

                Divider()

                safetyLine
            }

            ToolboxDisclosureCard(
                title: CleanLockSettingsSummary.otherWaysTitle,
                summary: CleanLockSettingsSummary.otherWaysSummary,
                symbol: "lock.open",
                accentColor: module.accentColor,
                isExpanded: $uiState.showOtherWays
            ) {
                ForEach(Array(CleanLockSettingsSummary.unlockMethods.enumerated()), id: \.element.id) { index, method in
                    if index > 0 {
                        Divider()
                            .opacity(0.55)
                    }
                    unlockMethodRow(method)
                }
            }
        }
    }

    // MARK: - Parts

    private func lockButton(state: CleanLockActionState, durationSeconds: Int) -> some View {
        Button {
            if module.isLocked {
                module.unlock(reason: .killSwitchHeld)
            } else {
                _ = module.lock()
            }
        } label: {
            Label(
                CleanLockSettingsSummary.buttonTitle(state: state, durationSeconds: durationSeconds),
                systemImage: CleanLockSettingsSummary.buttonSymbol(state: state)
            )
            .toolboxFont(.callout.weight(.semibold))
        }
        .buttonStyle(.toolboxProminent(.red))
        .controlSize(.large)
        .disabled(!state.isActionAllowed)
        .help(CleanLockSettingsSummary.buttonHelp(state: state))
        .pointerCursor(state.isActionAllowed)
    }

    private var safetyLine: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.shield")
                .toolboxFont(.callout.weight(.semibold))
                .foregroundStyle(ToolboxTheme.readableAccentText(for: ToolboxTheme.accentBlue))
            Text(CleanLockSettingsSummary.safetyLine)
                .toolboxFont(.callout)
                .foregroundStyle(Color.primary.opacity(0.8))
        }
        .accessibilityElement(children: .combine)
    }

    private func unlockMethodRow(_ method: CleanLockUnlockMethod) -> some View {
        HStack(alignment: .center, spacing: 11) {
            Image(systemName: method.symbolName)
                .toolboxFont(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(Color.primary.opacity(0.07), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(method.title)
                    .toolboxFont(.callout.weight(.medium))
                Text(method.detail)
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if !method.keys.isEmpty {
                ShortcutPill(tokens: method.keys)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
