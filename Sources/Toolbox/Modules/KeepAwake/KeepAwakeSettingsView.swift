import SwiftUI

@MainActor
private final class KeepAwakeSettingsDraft: ObservableObject {
    @Published var customMinutesText: String = ""
}

@MainActor
private final class KeepAwakeToggleHoverState: ObservableObject {
    @Published var isHovered = false
}

private struct KeepAwakeActionButtonStyle: ButtonStyle {
    let isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        KeepAwakeActionButtonBody(configuration: configuration, isActive: isActive)
    }
}

private struct KeepAwakeActionButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let isActive: Bool

    @Environment(\.isEnabled) private var isEnabled
    @StateObject private var hoverState = KeepAwakeToggleHoverState()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let isHovered = isEnabled && hoverState.isHovered
        let isPressed = isEnabled && configuration.isPressed
        let toneFill = isActive ? ToolboxProminentTone.neutral.fillColor : ToolboxProminentTone.orange.fillColor

        configuration.label
            .toolboxFont(.callout.weight(.semibold))
            .foregroundStyle(isEnabled ? Color.white : Color.white.opacity(0.45))
            .tint(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6.5)
            .background {
                ZStack {
                    shape.fill(isEnabled ? toneFill : toneFill.opacity(0.32))
                        .animation(.easeInOut(duration: 0.22), value: isActive)
                    if isEnabled {
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.11), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                    shape.fill(Color.white.opacity(isHovered && !isPressed ? 0.08 : 0))
                        .animation(.easeOut(duration: 0.12), value: isHovered)
                    shape.fill(Color.black.opacity(isPressed ? 0.16 : 0))
                }
            }
            .overlay(
                shape.strokeBorder(
                    Color.white.opacity(!isEnabled ? 0.08 : (isHovered ? 0.24 : 0.16)),
                    lineWidth: 0.75
                )
            )
            .scaleEffect(isPressed ? 0.97 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.72), value: isPressed)
            .contentShape(shape)
            .onHover { hoverState.isHovered = isEnabled && $0 }
            .onChange(of: isEnabled) { _, enabled in
                if !enabled {
                    hoverState.isHovered = false
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .toolboxMenuBarPopoverDidClose)) { _ in
                hoverState.isHovered = false
            }
    }
}

struct KeepAwakeSettingsView: View {
    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject var module: KeepAwakeModule
    @StateObject private var draft = KeepAwakeSettingsDraft()

    private let durations: [(minutes: Int, shortLabel: String)] = [
        (15, "15m"),
        (30, "30m"),
        (60, "1h"),
        (120, "2h"),
        (240, "4h"),
        (0, "∞")
    ]

    private var defaultDurationLabel: String {
        let mins = configManager.config.keepAwake.defaultDurationMinutes
        if mins == 0 { return "∞" }
        return mins >= 60 && mins % 60 == 0 ? "\(mins / 60)h" : "\(mins)m"
    }

    var body: some View {
        let appEnabled = configManager.config.general.appEnabled

        VStack(alignment: .leading, spacing: 22) {
            FeatureToggleShortcutCard(
                accentColor: module.accentColor,
                title: "Toggle Shortcut",
                subtitle: "Press this shortcut to turn Keep Awake on or off from anywhere."
            ) {
                ShortcutRecorderView(
                    shortcut: configManager.config.keepAwake.shortcut,
                    defaultShortcut: ShortcutSpec(key: "k", modifiers: [.control, .option, .command]),
                    sourceID: "keep_awake",
                    registrationKey: "keep_awake.toggle"
                ) { newShortcut in
                    configManager.config.keepAwake.shortcut = newShortcut
                }
                .toolboxRowAnchorHighlight(
                    key: AnchorHighlightState.moduleKey(moduleID: module.id, anchor: .shortcuts),
                    color: module.accentColor
                )
            }

            FeatureSection("Persistent Keep Awake", subtitle: "Keeps your Mac awake for the set duration after each wake.") {
                SettingRow(
                    "Persistent duration",
                    subtitle: "How long the Mac stays awake after each wake. Arm Persistent Keep Awake with the switch in the header — when the timer expires, the Mac can sleep, and the timer restarts when you wake the Mac."
                ) {
                    HStack(spacing: 6) {
                        ForEach(durations, id: \.minutes) { option in
                            ToolboxPresetChip(
                                label: option.shortLabel,
                                isSelected: configManager.config.keepAwake.persistentDurationMinutes == option.minutes,
                                accentColor: module.accentColor
                            ) {
                                configManager.config.keepAwake.persistentDurationMinutes = option.minutes
                            }
                        }
                    }
                }
            }

            FeatureSection("Temp Timer", subtitle: "Start a temporary awake session.") {
                SettingRow(
                    module.isTempSessionActive
                        ? "Temp timer is active"
                        : (module.isPersistentSessionActive ? "Temp timer is off" : "Sleep behavior is normal"),
                    subtitle: activeSubtitle
                ) {
                    let canPress = module.isTempSessionActive || appEnabled
                    Button {
                        module.toggle()
                    } label: {
                        ZStack {
                            Label("Temp Timer (\(defaultDurationLabel))", systemImage: "timer")
                                .opacity(module.isTempSessionActive ? 0 : 1)
                                .offset(y: module.isTempSessionActive ? -7 : 0)
                                .scaleEffect(module.isTempSessionActive ? 0.94 : 1.0)
                            Label("Allow Sleep", systemImage: "moon.zzz.fill")
                                .opacity(module.isTempSessionActive ? 1 : 0)
                                .offset(y: module.isTempSessionActive ? 0 : 7)
                                .scaleEffect(module.isTempSessionActive ? 1.0 : 0.94)
                        }
                        .frame(minWidth: 164)
                        .clipped()
                        .animation(.easeInOut(duration: 0.22), value: module.isTempSessionActive)
                    }
                    .buttonStyle(KeepAwakeActionButtonStyle(isActive: module.isTempSessionActive))
                    .controlSize(.large)
                    .focusEffectDisabled()
                    .disabled(!canPress)
                    .help(canPress ? "Start or stop the temp timer" : "Resume Toolbox first to start the temp timer")
                    .pointerCursor(canPress)
                }

                Divider()

                SettingRow(
                    "Temp duration",
                    subtitle: "How long a temp session lasts. Resets while you're actively working; expires after this long of inactivity."
                ) {
                    HStack(spacing: 6) {
                        ForEach(durations, id: \.minutes) { option in
                            ToolboxPresetChip(
                                label: option.shortLabel,
                                isSelected: configManager.config.keepAwake.defaultDurationMinutes == option.minutes,
                                accentColor: module.accentColor
                            ) {
                                configManager.config.keepAwake.defaultDurationMinutes = option.minutes
                            }
                        }
                    }
                }

                Divider()

                if module.isAwakeActive {
                    sessionCountdownCard

                    Divider()
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        quickStartChips(enabled: appEnabled)
                        Spacer(minLength: 8)
                        customDurationControls(enabled: appEnabled)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        quickStartChips(enabled: appEnabled)
                        customDurationControls(enabled: appEnabled)
                    }
                }

                if module.isAwakeActive {
                    Divider()

                    if configManager.config.keepAwake.strategy == .powerAssertion {
                        HStack(spacing: 10) {
                            Label(
                                configManager.config.keepAwake.preventDisplaySleep
                                    ? "Power assertion active (System & Display sleep blocked)"
                                    : "Power assertion active (System sleep blocked)",
                                systemImage: "bolt.shield.fill"
                            )
                            Spacer(minLength: 0)
                        }
                        .toolboxFont(.caption.weight(.medium))
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    } else {
                        HStack(spacing: 14) {
                            if let next = module.nextJiggleInSeconds {
                                VStack(alignment: .leading, spacing: 2) {
                                    Label("Next nudge", systemImage: "cursorarrow.motionlines")
                                        .toolboxFont(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Text(formattedCountdown(next))
                                        .toolboxFont(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(.primary)
                                }
                                Divider()
                                    .frame(height: 38)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Label("Idle: \(module.currentIdleSeconds)s", systemImage: "cursorarrow")
                                Label("Nudges: \(module.jiggleCount)", systemImage: "arrow.left.and.right")
                            }
                            .toolboxFont(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                        )
                    }
                }
            }

            FeatureCardGridSection("Keep Awake Strategy", subtitle: "Choose how Toolbox keeps your Mac awake.") {
                ToolboxAdaptiveCardGrid(wideColumns: 3, narrowColumns: 1, wideMinWidth: 560, spacing: 12) {
                    strategyCard(.both, title: "Both", subtitle: "Combines a native power assertion with subtle cursor nudges as a fallback.", symbolName: "bolt.shield.fill", badge: "Best")
                    strategyCard(.smartMouseJiggle, title: "Smart Mouse Jiggle", subtitle: "Sends a subtle 1px nudge right before display sleep. Works even under strict corporate policies.", symbolName: "cursorarrow.motionlines", badge: "Policy-Safe")
                    strategyCard(.powerAssertion, title: "Power Assertion", subtitle: "Holds a native macOS power assertion without moving your cursor.", symbolName: "battery.100.bolt", badge: "Zero Cursor")
                }
            }

            FeatureSection("Defaults") {
                if configManager.config.keepAwake.strategy != .smartMouseJiggle {
                    SettingRow("Also prevent display sleep", subtitle: "Keeps your screen from dimming or turning off while Keep Awake is active.") {
                        Toggle("", isOn: $configManager.config.keepAwake.preventDisplaySleep)
                            .labelsHidden()
                            .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                            .pointerCursor()
                    }
                }

                Divider()

                SettingRow("Activate when Toolbox launches", subtitle: configManager.config.keepAwake.persistentEnabled ? "Persistent Keep Awake already starts a session on launch." : nil) {
                    Toggle("", isOn: $configManager.config.keepAwake.activeOnLaunch)
                        .labelsHidden()
                        .toggleStyle(ToolboxSwitchToggleStyle(onColor: module.accentColor))
                        .pointerCursor()
                        .disabled(configManager.config.keepAwake.persistentEnabled)
                }
            }

            FeatureSection("Display Sleep & Timing", subtitle: "Reads your Mac power settings so nudges fire just before the screen turns off.") {
                SettingRow("Detected Display Sleep", subtitle: module.powerInfo.summaryText) {
                    HStack(spacing: 10) {
                        if module.isAwakeActive {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(module.accentColor)
                                    .frame(width: 6, height: 6)
                                Text("Live")
                                    .toolboxFont(.caption.weight(.medium))
                                    .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                            }
                            .help("Auto-refreshing every 30 seconds while Keep Awake is active")
                        }
                        Button("Refresh") {
                            module.refreshMacSleepSettings()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .focusEffectDisabled()
                        .pointerCursor()
                    }
                }

                if configManager.config.keepAwake.strategy != .powerAssertion {
                    Divider()

                    SettingRow(
                        "Lead time before screen turns off",
                        subtitle: "How many seconds before macOS display sleep to send a tiny cursor nudge."
                    ) {
                        HStack(spacing: 8) {
                            Text("\(configManager.config.keepAwake.jiggleLeadSeconds)s before sleep")
                                .toolboxFont(.callout.monospacedDigit())
                            Stepper("", value: $configManager.config.keepAwake.jiggleLeadSeconds, in: 5...300, step: 5)
                                .labelsHidden()
                                .pointerCursor()
                        }
                    }

                    Divider()

                    SettingRow(
                        "Fallback nudge interval",
                        subtitle: module.powerInfo.activeDisplaySleepMinutes == 0
                            ? "Used when macOS Display Sleep is set to Never (0)."
                            : "Used when macOS Display Sleep is set to Never (0). (Unused while Display Sleep is set.)"
                    ) {
                        HStack(spacing: 8) {
                            Text(formattedFallbackInterval(configManager.config.keepAwake.fallbackJiggleIntervalSeconds))
                                .toolboxFont(.callout.monospacedDigit())
                            Stepper("", value: $configManager.config.keepAwake.fallbackJiggleIntervalSeconds, in: 15...600, step: 15)
                                .labelsHidden()
                                .pointerCursor()
                        }
                    }
                }
            }
        }
    }

    private func strategyCard(
        _ strategy: KeepAwakeStrategy,
        title: String,
        subtitle: String,
        symbolName: String,
        badge: String
    ) -> some View {
        SelectableOptionCard(
            title: title,
            subtitle: subtitle,
            symbolName: symbolName,
            accentColor: module.accentColor,
            badge: badge,
            isSelected: configManager.config.keepAwake.strategy == strategy
        ) {
            configManager.config.keepAwake.strategy = strategy
        }
    }

    private func quickStartChips(enabled appEnabled: Bool) -> some View {
        HStack(spacing: 8) {
            Text("Quick Start:")
                .toolboxFont(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            ForEach([15, 30, 60, 0], id: \.self) { mins in
                ToolboxPresetChip(
                    label: mins == 0 ? "∞" : (mins == 60 ? "1h" : "\(mins)m"),
                    isSelected: module.isTempSessionActive && module.activePresetMinutes == mins,
                    accentColor: module.accentColor
                ) {
                    guard appEnabled else { return }
                    module.activate(minutes: mins, kind: .temp)
                }
                .disabled(!appEnabled)
                .opacity(appEnabled ? 1.0 : 0.5)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func customDurationControls(enabled appEnabled: Bool) -> some View {
        let canStartCustom = appEnabled && (Int(draft.customMinutesText) ?? 0) > 0
        return HStack(spacing: 5) {
            TextField("Min", text: $draft.customMinutesText)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .toolboxFont(.caption.monospacedDigit())
                .frame(width: 50)
                .help("Enter custom duration (1–1440m)")
                .onChange(of: draft.customMinutesText, initial: false) { _, val in
                    let digits = val.filter(\.isNumber)
                    if let parsed = Int(digits), parsed > 1440 {
                        draft.customMinutesText = "1440"
                    } else if digits != val {
                        draft.customMinutesText = digits
                    }
                }
                .onSubmit {
                    if canStartCustom {
                        startCustomDuration()
                    }
                }
            Text("min")
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
            Button("Start") {
                startCustomDuration()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .focusEffectDisabled()
            .disabled(!canStartCustom)
            .help("Start a custom temp timer (1–1440 min)")
            .pointerCursor(canStartCustom)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var activeSubtitle: String {
        if !configManager.config.general.appEnabled && !module.isTempSessionActive {
            return "Resume Toolbox in the top bar before starting a temp session."
        }
        if module.isTempSessionActive {
            return "Your Mac will stay awake according to your chosen strategy."
        }
        if module.isPersistentSessionActive {
            return "Persistent Keep Awake is active. Use the switch in the header to disarm, or start a temp timer to override."
        }
        if configManager.config.keepAwake.persistentEnabled {
            return "Persistent mode is armed: the timer restarts when you wake the Mac."
        }
        return "Start a temp session anytime to block idle sleep."
    }

    @ViewBuilder
    private var sessionCountdownCard: some View {
        let timerLabel = module.isTempSessionActive ? "Temp timer remaining" : "Persistent timer remaining"
        if let remaining = module.remainingSeconds {
            VStack(alignment: .leading, spacing: 4) {
                Label(timerLabel, systemImage: "timer")
                    .toolboxFont(.caption.weight(.semibold))
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                Text(formattedSessionCountdown(remaining))
                    .toolboxFont(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                Text("Resets while you're actively working · expires after the chosen duration of inactivity")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Label(timerLabel, systemImage: "timer")
                    .toolboxFont(.caption.weight(.semibold))
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                Text("∞")
                    .toolboxFont(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                Text("Until you turn it off · Your Mac will stay awake according to your chosen strategy")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func formattedSessionCountdown(_ totalSeconds: Int) -> String {
        let hours = totalSeconds / 3600
        let mins = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    private func formattedCountdown(_ totalSeconds: Int) -> String {
        if totalSeconds >= 60 {
            return "\(totalSeconds / 60)m \(totalSeconds % 60)s"
        }
        return "\(totalSeconds)s"
    }

    private func formattedFallbackInterval(_ seconds: Int) -> String {
        if seconds >= 60 {
            let mins = seconds / 60
            let rem = seconds % 60
            return rem == 0 ? "Every \(mins)m" : "Every \(mins)m \(rem)s"
        }
        return "Every \(seconds)s"
    }

    private func startCustomDuration() {
        guard configManager.config.general.appEnabled else { return }
        if let mins = Int(draft.customMinutesText), mins > 0 {
            let clamped = min(mins, 1440)
            draft.customMinutesText = String(clamped)
            module.activate(minutes: clamped, kind: .temp)
        }
    }
}
