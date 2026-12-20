import AppKit
import SwiftUI

// MARK: - Key-Cap Shortcut Recorder

@MainActor
final class RecorderAnimationState: ObservableObject {
    @Published var shakeOffset: CGFloat = 0
    @Published var landingPressed = false
    @Published var showsSavedFlash = false
    var commitGeneration: UInt64 = 0
    private var shakeGeneration: UInt64 = 0

    func triggerShake(amplitude: CGFloat = 5) {
        shakeGeneration &+= 1
        let gen = shakeGeneration
        runShakeSequence(
            amplitude: amplitude,
            generation: gen,
            currentGeneration: { [weak self] in self?.shakeGeneration ?? 0 },
            apply: { [weak self] value in self?.shakeOffset = value }
        )
    }

    func resetShake() {
        shakeGeneration &+= 1
        shakeOffset = 0
    }

    func resetAll() {
        commitGeneration &+= 1
        landingPressed = false
        showsSavedFlash = false
        resetShake()
    }
}

/// Canonical key-cap shortcut recorder (`ShortcutRecorderView` is a typealias for it).
/// Held modifiers appear live in both the compact field and the floating large HUD, a taken
/// combo needs a second press without stopping recording (`ShortcutConflictGate`), and saves
/// land with a 2-phase press + green flash.
struct KeyCapShortcutRecorder: View {
    let shortcut: ShortcutSpec
    var defaultShortcut: ShortcutSpec? = nil
    var sourceID: String? = nil
    var registrationKey: String? = nil
    var accentColor: Color = ToolboxTheme.accentBlue
    var allowsChordKeyPicker: Bool = true
    /// Shows the current shortcut's conflict under the field (off where the page shows its own).
    var showConflictWarnings: Bool = true
    /// Refuses combos a Toolbox feature owns and asks for a second press (or click) on taken ones.
    /// Off only where any combo is valid: the Developer conflict probe and keys sent to call apps.
    var checksConflicts: Bool = true
    var allowsAssignHere: Bool = true
    /// True when `onChange` writes to a draft with its own Save and Cancel. A taken combo is then
    /// used without clearing the other shortcut, and Assign Here waits until the draft is saved.
    var editsDraft: Bool = false
    var prefersCompactLayout: Bool = false
    let onChange: (ShortcutSpec) -> Void

    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var hotKeyManager = HotKeyManager.shared
    @ObservedObject private var coordinator = ShortcutRecorderCoordinator.shared
    @StateObject private var instance = RecorderInstanceBox()
    @StateObject private var anim = RecorderAnimationState()
    @StateObject private var popoverState = KeyCapStateBox(false)
    @StateObject private var clickConfirmation = ShortcutClickConfirmation()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let cornerRadius: CGFloat = 9

    private var isRecording: Bool {
        coordinator.activeRecorderID == instance.id
    }

    private var readableAccent: Color {
        ToolboxTheme.readableAccentText(for: accentColor)
    }

    private var activeIssue: ShortcutConflictResolver.Issue? {
        guard showConflictWarnings else { return nil }
        return ShortcutConflictResolver.resolve(
            shortcut: shortcut,
            sourceID: sourceID,
            registrationKey: registrationKey,
            config: configManager.config,
            hotKeyManager: hotKeyManager
        )
    }

    private var hasIssue: Bool {
        !isRecording && activeIssue != nil
    }

    private var showsStackedHeader: Bool {
        allowsChordKeyPicker && !shortcut.isEmpty && !prefersCompactLayout
    }

    private var hasResetButton: Bool {
        if let defaultShortcut, !defaultShortcut.isEmpty, shortcut != defaultShortcut {
            return true
        }
        return false
    }

    private var compactRecordingCaption: String {
        if let hint = coordinator.bareKeyHint {
            return hint
        }
        return coordinator.heldModifiers.isEmpty
            ? "Press combo · ⌫ alone clears · Esc cancels"
            : "Press any key to save"
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            if showsStackedHeader {
                HStack(spacing: 6) {
                    ShortcutChordLevelSwitch(
                        activeLevel: ShortcutModifierLevel.level(for: shortcut.modifiers),
                        accentColor: accentColor
                    ) { level in
                        coordinator.stopRecording(ifID: instance.id)
                        popoverState.value = false
                        pick(ShortcutSpec(key: shortcut.key, modifiers: level.modifiers))
                    }

                    keyPickerHeaderButton
                }
                .opacity(isRecording ? 0.45 : 1.0)
            }

            controlField
                .offset(x: anim.shakeOffset)
                .background(
                    RecorderWindowFrameReader { view in
                        instance.trackingView = view
                    }
                )
                .fixedSize()

            if isRecording {
                Text(compactRecordingCaption)
                    .toolboxFont(.caption2)
                    .foregroundStyle(coordinator.bareKeyHint != nil ? ToolboxTheme.readableAccentText(for: .toolboxWarning) : .secondary)
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -4)))
                    .id(compactRecordingCaption)
            }

            if !isRecording, let pickPrompt = clickConfirmation.message {
                ShortcutConflictNotice(message: pickPrompt)
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -4)))
            } else if showConflictWarnings && !isRecording {
                ShortcutConflictStatusView(
                    shortcut: shortcut,
                    sourceID: sourceID,
                    registrationKey: registrationKey,
                    preResolvedIssue: activeIssue,
                    usesPreResolvedIssue: true,
                    allowsAssignHere: allowsAssignHere,
                    editsDraft: editsDraft,
                    onAssignHere: { onChange(shortcut) }
                )
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78), value: isRecording)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: compactRecordingCaption)
        .onChange(of: isRecording) { _, recording in
            if !recording {
                anim.resetShake()
            }
        }
        .onChange(of: coordinator.rejectionCount) { _, _ in
            guard isRecording, !reduceMotion else { return }
            anim.triggerShake(amplitude: 5)
        }
        .onChange(of: clickConfirmation.refusalCount) { _, _ in
            guard !reduceMotion else { return }
            anim.triggerShake(amplitude: 5)
        }
        .onChange(of: shortcut) { _, _ in
            clickConfirmation.reset()
        }
        .onDisappear {
            clickConfirmation.reset()
            popoverState.value = false
            anim.resetAll()
            coordinator.stopRecording(ifID: instance.id)
        }
    }

    // MARK: - Controls

    private var controlField: some View {
        HStack(spacing: 0) {
            mainButton

            if isRecording {
                divider
                iconButton("xmark", help: "Cancel (Esc)") {
                    coordinator.stopRecording(ifID: instance.id)
                }
            } else {
                if allowsChordKeyPicker && !showsStackedHeader {
                    divider
                    inlinePickButton
                }
                if hasResetButton, let defaultShortcut {
                    divider
                    iconButton("arrow.counterclockwise", help: "Reset to default (\(defaultShortcut.displayString))") {
                        popoverState.value = false
                        pick(defaultShortcut)
                    }
                }
                if !shortcut.isEmpty {
                    divider
                    iconButton("xmark", help: "Clear shortcut") {
                        popoverState.value = false
                        clickConfirmation.reset()
                        anim.resetAll()
                        onChange(.none)
                    }
                }
            }
        }
        .frame(height: 34)
        .background(fieldFill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(borderColor, lineWidth: isRecording || anim.showsSavedFlash ? 1.25 : 1)
        )
        .overlay {
            if isRecording {
                RecordingGlow(color: readableAccent, cornerRadius: cornerRadius + 3)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
    }

    private var mainButton: some View {
        Button {
            beginOrStopCapture()
        } label: {
            HStack(spacing: 8) {
                if isRecording {
                    recordingContent
                } else if shortcut.isEmpty {
                    Image(systemName: "plus.circle")
                        .toolboxFont(.caption.weight(.semibold))
                    Text("Record Shortcut")
                        .toolboxFont(.caption.weight(.medium))
                } else {
                    KeyCapRow(
                        shortcut: shortcut,
                        allPressed: anim.landingPressed,
                        tone: anim.showsSavedFlash ? .saved : .neutral
                    )
                    .padding(.top, 2)
                }
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(minWidth: 132, maxHeight: .infinity)
            .contentShape(Rectangle())
            .menuRowHover(cornerRadius: 0, fillOpacity: isRecording ? 0 : 0.06, borderOpacity: 0)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(isRecording ? "Press keys (⌫ alone clears, Esc cancels)" : "Click and press a shortcut")
        .pointerCursor()
    }

    private var recordingContent: some View {
        let held = coordinator.heldModifiers.map(\.symbol)
        let rejected = coordinator.rejectedTokens
        let displayTokens = rejected.isEmpty ? held : rejected
        let isRejected = !rejected.isEmpty

        return HStack(spacing: 6) {
            if displayTokens.isEmpty {
                Text("Press shortcut...")
                    .toolboxFont(.caption.weight(.semibold))
                    .foregroundStyle(Color.primary.opacity(0.88))
                    .transition(reduceMotion ? .identity : .opacity)
                GhostKeyCap()
                    .transition(reduceMotion ? .identity : .opacity)
            } else {
                KeyCapRow(
                    tokens: displayTokens,
                    allPressed: true,
                    tone: isRejected ? .rejected : .active(accentColor),
                    showsGhost: !isRejected
                )
                .padding(.top, 2)
                .transition(
                    reduceMotion
                        ? .identity
                        : .scale(scale: 0.86).combined(with: .opacity)
                )
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78), value: displayTokens)
    }

    private var keyPickerHeaderButton: some View {
        Button {
            coordinator.stopRecording(ifID: instance.id)
            clickConfirmation.reset()
            popoverState.value.toggle()
        } label: {
            HStack(spacing: 4) {
                Text("Key")
                    .toolboxFont(.system(size: 11.5, weight: .medium))
                Image(systemName: "chevron.down")
                    .toolboxFont(.system(size: 8.5, weight: .semibold))
            }
            .foregroundStyle(popoverState.value ? readableAccent : Color.primary.opacity(0.84))
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(
                popoverState.value ? accentColor.opacity(0.18) : Color.primary.opacity(0.055),
                in: RoundedRectangle(cornerRadius: 7.5, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .strokeBorder(
                        popoverState.value ? readableAccent.opacity(0.55) : Color.primary.opacity(0.12),
                        lineWidth: 1
                    )
            )
            .menuRowHover(cornerRadius: 7.5, fillOpacity: popoverState.value ? 0 : 0.05, borderOpacity: popoverState.value ? 0 : 0.14)
            .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityLabel("Pick shortcut chord and key")
        .help("Pick key or chord")
        .pointerCursor()
        .popover(isPresented: $popoverState.value, arrowEdge: .bottom) {
            shortcutPickerPopoverContent
        }
    }

    private var inlinePickButton: some View {
        Button {
            coordinator.stopRecording(ifID: instance.id)
            clickConfirmation.reset()
            popoverState.value.toggle()
        } label: {
            HStack(spacing: 4) {
                Text("Pick")
                    .toolboxFont(.caption.weight(.medium))
                Image(systemName: "chevron.down")
                    .toolboxFont(.system(size: 9, weight: .semibold))
            }
            .padding(.horizontal, 9)
            .foregroundStyle(popoverState.value ? readableAccent : .secondary)
            .frame(height: 34)
            .contentShape(Rectangle())
            .menuRowHover(cornerRadius: 0, fillOpacity: 0.06, borderOpacity: 0)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityLabel("Pick shortcut chord and key")
        .help("Pick key or chord")
        .pointerCursor()
        .popover(isPresented: $popoverState.value, arrowEdge: .bottom) {
            shortcutPickerPopoverContent
        }
    }

    @ViewBuilder
    private var shortcutPickerPopoverContent: some View {
        ShortcutPickerPopover(
            shortcut: shortcut,
            defaultShortcut: defaultShortcut,
            sourceID: sourceID,
            registrationKey: registrationKey,
            accentColor: accentColor,
            showConflictWarnings: showConflictWarnings,
            checksConflicts: checksConflicts,
            editsDraft: editsDraft,
            onChange: { next in
                if next.isEmpty {
                    anim.resetAll()
                    onChange(.none)
                } else {
                    commit(next)
                }
            },
            onStartRecording: {
                popoverState.value = false
                DispatchQueue.main.async {
                    beginOrStopCapture()
                }
            },
            onDismiss: {
                popoverState.value = false
            }
        )
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.10))
            .frame(width: 1, height: 18)
    }

    private func iconButton(_ systemName: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .toolboxFont(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 34)
                .contentShape(Rectangle())
                .menuRowHover(cornerRadius: 0, fillOpacity: 0.06, borderOpacity: 0)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityLabel(help)
        .help(help)
        .pointerCursor()
    }

    private var fieldFill: Color {
        if isRecording { return Color.primary.opacity(0.085) }
        if anim.showsSavedFlash { return Color.green.opacity(0.10) }
        if hasIssue { return Color.toolboxWarning.opacity(0.09) }
        return Color.primary.opacity(0.065)
    }

    private var borderColor: Color {
        if isRecording { return readableAccent }
        if anim.showsSavedFlash { return ToolboxTheme.readableAccentText(for: .green).opacity(0.8) }
        if hasIssue { return Color.toolboxWarning.opacity(0.62) }
        return Color.primary.opacity(0.14)
    }

    // MARK: - Capture & commit

    private func beginOrStopCapture() {
        if isRecording {
            coordinator.stopRecording(ifID: instance.id)
            return
        }
        anim.resetAll()
        popoverState.value = false
        clickConfirmation.reset()
        let trackingView = instance.trackingView
        let sourceID = sourceID
        let checksConflicts = checksConflicts
        let editsDraft = editsDraft
        // The gate ignores registration errors on purpose: those belong to the *current*
        // binding, so checking them would refuse every new combo, including the fix.
        let validate: ((ShortcutSpec) -> ShortcutCaptureVerdict)? = checksConflicts
            ? { captured in
                ShortcutConflictGate.verdict(
                    for: captured,
                    sourceID: sourceID,
                    editsDraft: editsDraft,
                    config: ConfigManager.shared.config,
                    hotKeyManager: HotKeyManager.shared
                )
            }
            : nil

        coordinator.beginRecording(
            id: instance.id,
            anchorButtonFrameInWindow: { [weak trackingView] in trackingView?.liveFrameInWindow() },
            hudAnchorFrameOnScreen: { [weak trackingView] in trackingView?.liveFrameOnScreen() },
            hudAccentColor: accentColor,
            validateCapture: validate,
            onCapture: { captured in
                if captured.isEmpty {
                    anim.resetAll()
                    onChange(.none)
                    return
                }
                if checksConflicts {
                    // A combo another Toolbox shortcut uses only gets here on its confirming
                    // second press, so move it.
                    ShortcutConflictGate.clearMovedBindings(
                        for: captured,
                        sourceID: sourceID,
                        editsDraft: editsDraft,
                        configManager: ConfigManager.shared
                    )
                }
                commit(captured)
            }
        )
    }

    /// Saves a combo chosen by click (chord switch, Reset); a taken one needs a second click.
    private func pick(_ candidate: ShortcutSpec) {
        if checksConflicts,
           !clickConfirmation.confirmPick(candidate, sourceID: sourceID, editsDraft: editsDraft) {
            return
        }
        commit(candidate)
    }

    /// Saves, then performs a 2-phase landing press (down, then back up) with a green flash.
    private func commit(_ captured: ShortcutSpec) {
        anim.commitGeneration &+= 1
        let gen = anim.commitGeneration
        anim.resetShake()

        onChange(captured)

        guard !reduceMotion else {
            anim.landingPressed = false
            anim.showsSavedFlash = false
            return
        }

        anim.landingPressed = false
        withAnimation(.easeOut(duration: 0.14)) {
            anim.showsSavedFlash = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) {
            guard anim.commitGeneration == gen else { return }
            anim.landingPressed = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.165) {
            guard anim.commitGeneration == gen else { return }
            anim.landingPressed = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.850) {
            guard anim.commitGeneration == gen else { return }
            withAnimation(.easeInOut(duration: 0.35)) {
                anim.showsSavedFlash = false
            }
        }
    }
}
