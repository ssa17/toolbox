import AppKit
import Carbon
import SwiftUI

@MainActor
internal final class ShortcutRecorderCoordinator: ObservableObject {
    static let shared = ShortcutRecorderCoordinator()

    enum RejectionKind: Equatable {
        case bareKey
        case conflict
        /// Taken by another shortcut or macOS: pressing the same combo again uses it.
        case needsConfirmation
        case unsupportedKey
    }

    @Published private(set) var activeRecorderID: String?
    @Published private(set) var heldModifiers: [KeyModifier] = []
    @Published private(set) var bareKeyHint: String?
    /// Bumped every time a key press is rejected while recording, so views can shake.
    @Published private(set) var rejectionCount = 0
    /// Label of the last rejected key (kept for compatibility with earlier prototype code).
    @Published private(set) var rejectedKeyLabel: String?
    /// Full token list of the rejected key or combo (e.g. ["⌃", "⌥", "⌘", "V"]).
    @Published private(set) var rejectedTokens: [String] = []
    /// Why the last press was rejected.
    @Published private(set) var rejectionKind: RejectionKind? = nil
    /// A taken combo waiting for its second press (see `ShortcutConflictGate`).
    @Published private(set) var pendingConfirmation: ShortcutSpec?

    private var keyMonitor: Any?
    private var mouseMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var windowResignObserver: NSObjectProtocol?
    private var windowCloseObserver: NSObjectProtocol?
    private var bareKeyHintTask: Task<Void, Never>?
    private var activeValidateCapture: ((ShortcutSpec) -> ShortcutCaptureVerdict)?

    /// Combos macOS consumes before any app key monitor or event tap sees the press.
    /// While recording, a raw HID keyboard monitor watches for the reserved key so the
    /// recorder can reject it with an explanation instead of doing nothing.
    struct MacOSReservedShortcut: Equatable {
        let shortcut: ShortcutSpec
        let owner: String
    }

    static let macOSReservedShortcuts: [MacOSReservedShortcut] = [
        // Apple: "To disconnect all devices, press Control-Option-Command-Delete" (support.apple.com/102459).
        MacOSReservedShortcut(
            shortcut: ShortcutSpec(key: "delete", modifiers: [.control, .option, .command]),
            owner: "Universal Control"
        )
    ]

    static func reservedShortcut(for shortcut: ShortcutSpec) -> MacOSReservedShortcut? {
        macOSReservedShortcuts.first { $0.shortcut == shortcut }
    }

    static func reservedShortcutMessage(owner: String, hyperKeyEnabled: Bool) -> String {
        hyperKeyEnabled
            ? "Reserved by macOS (\(owner)). Hold Caps Lock + ⌫ instead"
            : "Reserved by macOS (\(owner))"
    }
    private var activeOnCapture: ((ShortcutSpec) -> Void)?
    private var showsHUDForActiveRecording = false

    static func mergedModifiers(
        eventFlags: NSEvent.ModifierFlags,
        hyperKeyFlags: CGEventFlags = HyperKeyEventTap.currentHeldModifierFlags()
    ) -> [KeyModifier] {
        let physical = KeyModifier.from(eventFlags: eventFlags)
        let hyper = HyperKeyStateMachine.modifiers(from: hyperKeyFlags)
        return HyperKeyStateMachine.orderedModifierUnion(physical, hyper)
    }

    func handleHyperKeyModifiersChanged(_ hyperFlags: CGEventFlags) {
        guard activeRecorderID != nil else { return }
        heldModifiers = Self.mergedModifiers(eventFlags: NSEvent.modifierFlags, hyperKeyFlags: hyperFlags)
    }

    func beginRecording(
        id: String,
        anchorButtonFrameInWindow: @escaping () -> CGRect?,
        hudAnchorFrameOnScreen: (() -> CGRect?)? = nil,
        hudAccentColor: Color = ToolboxTheme.accentBlue,
        validateCapture: ((ShortcutSpec) -> ShortcutCaptureVerdict)? = nil,
        onCapture: @escaping (ShortcutSpec) -> Void
    ) {
        stopRecording()

        activeRecorderID = id
        activeValidateCapture = validateCapture
        activeOnCapture = onCapture
        showsHUDForActiveRecording = hudAnchorFrameOnScreen != nil
        heldModifiers = Self.mergedModifiers(eventFlags: NSEvent.modifierFlags)
        bareKeyHint = nil
        rejectedKeyLabel = nil
        rejectedTokens = []
        rejectionKind = nil
        pendingConfirmation = nil
        HotKeyManager.shared.setSuspendedForRecording(true)
        startReservedShortcutMonitor()

        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stopRecording()
            }
        }

        windowResignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stopRecording()
            }
        }

        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stopRecording()
            }
        }

        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self, self.activeRecorderID == id else { return event }
            if event.type != .otherMouseDown,
               let buttonFrame = anchorButtonFrameInWindow(),
               buttonFrame.contains(event.locationInWindow) {
                return event
            }
            self.stopRecording()
            return event
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self, self.activeRecorderID == id else { return event }
            let consumed = self.handleKeyEvent(event)
            return consumed ? nil : event
        }

        if let hudAnchorFrameOnScreen {
            HotkeyRecordingHUDController.shared.show(
                recorderID: id,
                anchorFrameOnScreen: hudAnchorFrameOnScreen(),
                accentColor: hudAccentColor
            )
        }
    }

    /// Processes a single keyDown or flagsChanged event while recording.
    /// Returns true if the event was consumed (should be swallowed), false to pass through.
    @discardableResult
    internal func handleKeyEvent(_ event: NSEvent) -> Bool {
        guard activeRecorderID != nil else { return false }

        if event.type == .flagsChanged {
            let previousModifiers = Set(heldModifiers)
            let nextModifiers = Self.mergedModifiers(eventFlags: event.modifierFlags)
            heldModifiers = nextModifiers
            let addedNewModifier = !Set(nextModifiers).isSubset(of: previousModifiers)
            // Re-holding the modifiers of a combo waiting for its second press keeps the prompt up.
            let reHoldsPendingCombo = pendingConfirmation.map {
                Set(nextModifiers).isSubset(of: Set($0.modifiers))
            } ?? false
            if addedNewModifier && rejectionKind != nil && !reHoldsPendingCombo {
                clearRejection()
            }
            return false
        }

        if event.isARepeat {
            return true
        }

        let mods = Self.mergedModifiers(eventFlags: event.modifierFlags)

        // Escape with no modifiers cancels recording without changing shortcut.
        if event.keyCode == UInt16(kVK_Escape) && mods.isEmpty {
            stopRecording()
            return true
        }

        // Delete / Forward Delete with no modifiers clears the shortcut.
        if (event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete)) && mods.isEmpty {
            finishRecording(with: .none)
            return true
        }

        guard let keyName = ShortcutSpec.keyName(for: event.keyCode) else {
            NSSound.beep()
            showRejection(
                tokens: [],
                kind: .unsupportedKey,
                message: "That key isn't supported here"
            )
            return true
        }

        let captured = ShortcutSpec(key: keyName, modifiers: mods)
        guard !mods.isEmpty || captured.isFunctionKey else {
            NSSound.beep()
            showRejection(
                tokens: captured.tokens,
                kind: .bareKey,
                message: "Add ⌘, ⌥, ⌃, or ⇧ (or use F1–F20)"
            )
            return true
        }

        // The second press of a taken combo confirms it.
        if captured == pendingConfirmation {
            finishRecording(with: captured)
            return true
        }

        let verdict = activeValidateCapture?(captured) ?? .accept
        guard let message = verdict.prompt(for: .keyPress) else {
            finishRecording(with: captured)
            return true
        }
        NSSound.beep()
        showRejection(
            tokens: captured.tokens,
            kind: verdict.needsConfirmation ? .needsConfirmation : .conflict,
            message: message
        )
        if verdict.needsConfirmation {
            pendingConfirmation = captured
        }
        return true
    }

    private func showRejection(tokens: [String], kind: RejectionKind, message: String) {
        bareKeyHintTask?.cancel()
        bareKeyHintTask = nil
        pendingConfirmation = nil
        rejectedTokens = tokens
        rejectedKeyLabel = tokens.last
        rejectionKind = kind
        bareKeyHint = message
        rejectionCount += 1
        if showsHUDForActiveRecording {
            HotkeyRecordingHUDController.shared.triggerShake(amplitude: 6)
        }
        let delay: Duration
        switch kind {
        case .needsConfirmation:
            // Stays up until answered: the same combo again, another combo, Esc, or a click away.
            return
        case .conflict:
            delay = .milliseconds(3200)
        case .bareKey, .unsupportedKey:
            delay = .milliseconds(2200)
        }
        bareKeyHintTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.clearRejection()
        }
    }

    private func startReservedShortcutMonitor() {
        ReservedShortcutKeyboardMonitor.shared.start { [weak self] in
            self?.handleReservedShortcutKeyDown()
        }
    }

    private func handleReservedShortcutKeyDown() {
        guard activeRecorderID != nil else { return }
        let captured = ShortcutSpec(
            key: "delete",
            modifiers: KeyModifier.from(eventFlags: NSEvent.modifierFlags)
        )
        guard let reserved = Self.reservedShortcut(for: captured) else { return }
        NSSound.beep()
        showRejection(
            tokens: reserved.shortcut.tokens,
            kind: .conflict,
            message: Self.reservedShortcutMessage(
                owner: reserved.owner,
                hyperKeyEnabled: ConfigManager.shared.config.hyperKey.enabled
            )
        )
    }

    private func clearRejection() {
        bareKeyHintTask?.cancel()
        bareKeyHintTask = nil
        bareKeyHint = nil
        rejectedKeyLabel = nil
        rejectedTokens = []
        rejectionKind = nil
        pendingConfirmation = nil
    }

    func stopRecording(ifID matchesID: String? = nil) {
        if let matchesID, activeRecorderID != matchesID {
            return
        }
        if showsHUDForActiveRecording, let recorderID = activeRecorderID {
            HotkeyRecordingHUDController.shared.dismiss(recorderID: recorderID)
        }
        tearDownRecording()
    }

    private func finishRecording(with captured: ShortcutSpec) {
        let callback = activeOnCapture
        if showsHUDForActiveRecording, let recorderID = activeRecorderID {
            if captured.isEmpty {
                HotkeyRecordingHUDController.shared.dismiss(recorderID: recorderID)
            } else {
                HotkeyRecordingHUDController.shared.dismissWithSave(
                    recorderID: recorderID,
                    shortcut: captured
                )
            }
        }
        tearDownRecording()
        callback?(captured)
    }

    private func tearDownRecording() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
            self.resignObserver = nil
        }
        if let windowResignObserver {
            NotificationCenter.default.removeObserver(windowResignObserver)
            self.windowResignObserver = nil
        }
        if let windowCloseObserver {
            NotificationCenter.default.removeObserver(windowCloseObserver)
            self.windowCloseObserver = nil
        }
        clearRejection()
        activeValidateCapture = nil
        activeOnCapture = nil
        activeRecorderID = nil
        heldModifiers = []
        showsHUDForActiveRecording = false
        ReservedShortcutKeyboardMonitor.shared.stop()
        HotKeyManager.shared.setSuspendedForRecording(false)
    }
}

struct RecorderWindowFrameReader: NSViewRepresentable {
    let onAttach: (FrameTrackingNSView) -> Void

    func makeNSView(context: Context) -> FrameTrackingNSView {
        let view = FrameTrackingNSView()
        onAttach(view)
        return view
    }

    func updateNSView(_ nsView: FrameTrackingNSView, context: Context) {
        onAttach(nsView)
    }

    final class FrameTrackingNSView: NSView {
        func liveFrameInWindow() -> CGRect? {
            guard window != nil else { return nil }
            return convert(bounds, to: nil)
        }

        func liveFrameOnScreen() -> CGRect? {
            guard let window else { return nil }
            return window.convertToScreen(convert(bounds, to: nil))
        }
    }
}

@MainActor
final class RecorderInstanceBox: ObservableObject {
    let id = UUID().uuidString
    weak var trackingView: RecorderWindowFrameReader.FrameTrackingNSView?
}

@MainActor
internal enum ShortcutConflictResolver {
    enum Issue {
        case inApp(String)
        case reservedByFeature(String)
        case registrationError(String)
        case systemOrMenu(String)

        var message: String {
            switch self {
            case .inApp(let msg), .reservedByFeature(let msg), .registrationError(let msg), .systemOrMenu(let msg):
                return msg
            }
        }

        var isInApp: Bool {
            if case .inApp = self { return true }
            return false
        }
    }

    static func resolve(
        shortcut: ShortcutSpec,
        sourceID: String?,
        registrationKey: String?,
        config: ToolboxConfig,
        hotKeyManager: HotKeyManager
    ) -> Issue? {
        guard !shortcut.isEmpty else { return nil }
        if let conflict = hotKeyManager.inAppConflictDescription(
            for: shortcut,
            excludingSourceID: sourceID,
            in: config
        ) {
            return .inApp(conflict)
        }
        if let reserved = ShortcutCatalog.reservedFeatureConflictDescription(for: shortcut, in: config) {
            return .reservedByFeature(reserved)
        }
        if let registrationKey, let err = hotKeyManager.registrationErrors[registrationKey] {
            return .registrationError(err)
        }
        if let sysConflict = hotKeyManager.systemOrMenuConflictDescription(for: shortcut) {
            return .systemOrMenu(sysConflict)
        }
        return nil
    }
}

struct ShortcutConflictStatusView: View {
    let shortcut: ShortcutSpec
    var sourceID: String? = nil
    var registrationKey: String? = nil
    var preResolvedIssue: ShortcutConflictResolver.Issue? = nil
    var usesPreResolvedIssue: Bool = false
    var allowsAssignHere: Bool = true
    /// The field edits an unsaved draft: Assign Here would clear the other shortcut before Save.
    var editsDraft: Bool = false
    var onAssignHere: (() -> Void)? = nil

    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var hotKeyManager = HotKeyManager.shared

    private var resolvedIssue: ShortcutConflictResolver.Issue? {
        if usesPreResolvedIssue {
            return preResolvedIssue
        }
        return ShortcutConflictResolver.resolve(
            shortcut: shortcut,
            sourceID: sourceID,
            registrationKey: registrationKey,
            config: configManager.config,
            hotKeyManager: hotKeyManager
        )
    }

    var body: some View {
        if let issue = resolvedIssue {
            HStack(alignment: .center, spacing: 8) {
                Label(issue.message, systemImage: "exclamationmark.triangle.fill")
                    .toolboxFont(.caption)
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: .orange))
                    .fixedSize(horizontal: false, vertical: true)

                if Self.offersAssignHere(
                    for: issue,
                    allowsAssignHere: allowsAssignHere,
                    sourceID: sourceID,
                    editsDraft: editsDraft
                ) {
                    Button("Assign Here") {
                        hotKeyManager.clearConflictingShortcuts(
                            matching: shortcut,
                            excludingSourceID: sourceID,
                            in: &configManager.config
                        )
                        onAssignHere?()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointerCursor()
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(Color.orange.opacity(0.26), lineWidth: 0.75)
            )
        }
    }

    /// Assign Here clears the other Toolbox shortcut right away, so it follows the same rule as a
    /// confirmed move (`ShortcutConflictGate.canMoveBinding`).
    @MainActor
    static func offersAssignHere(
        for issue: ShortcutConflictResolver.Issue,
        allowsAssignHere: Bool,
        sourceID: String?,
        editsDraft: Bool
    ) -> Bool {
        issue.isInApp
            && allowsAssignHere
            && ShortcutConflictGate.canMoveBinding(sourceID: sourceID, editsDraft: editsDraft)
    }
}

@MainActor
private final class ChordLevelHoverState: ObservableObject {
    @Published var hoveredLevel: ShortcutModifierLevel? = nil
}

struct ShortcutChordLevelSwitch: View {
    let activeLevel: ShortcutModifierLevel
    let accentColor: Color
    let onSelect: (ShortcutModifierLevel) -> Void

    @StateObject private var hoverState = ChordLevelHoverState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var readableAccent: Color {
        ToolboxTheme.readableAccentText(for: accentColor)
    }

    var body: some View {
        HStack(spacing: 2) {
            segmentButton(.basic, helpText: "Basic chord (⌃ ⌥ ⌘): single-key hold with Hyper Key")
            segmentButton(.advanced, helpText: "Advanced chord (⇧ ⌃ ⌥ ⌘): Hyper Key + Shift")
        }
        .padding(2.5)
        .frame(height: 28)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: activeLevel)
    }

    private func segmentButton(_ level: ShortcutModifierLevel, helpText: String) -> some View {
        let isSelected = activeLevel == level
        let isHovered = !isSelected && hoverState.hoveredLevel == level

        return Button {
            guard activeLevel != level else { return }
            onSelect(level)
        } label: {
            Text(level.rawValue)
                .toolboxFont(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Color.primary : (isHovered ? Color.primary.opacity(0.88) : .secondary))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(height: 23)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                    .fill(accentColor.opacity(0.24))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                    .strokeBorder(readableAccent.opacity(0.50), lineWidth: 0.75)
                            )
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering in
            if hovering {
                hoverState.hoveredLevel = level
            } else if hoverState.hoveredLevel == level {
                hoverState.hoveredLevel = nil
            }
        }
        .help(helpText)
        .pointerCursor()
    }
}

/// The canonical key-cap shortcut recorder. All settings pages and UI call sites use
/// `ShortcutRecorderView`, which is implemented by `KeyCapShortcutRecorder`.
typealias ShortcutRecorderView = KeyCapShortcutRecorder

/// Calm, dismisses-when-enabled strip hinting that Caps Lock Hyper Key simplifies ⌃ ⌥ ⌘ shortcuts.
struct HyperKeyHintStrip: View {
    var message: String = "Enable Caps Lock Hyper Key to trigger ⌃ ⌥ ⌘ shortcuts with a single key."

    @ObservedObject private var configManager = ConfigManager.shared

    private var indigoText: Color {
        ToolboxTheme.readableAccentText(for: .indigo)
    }

    var body: some View {
        if !configManager.config.hyperKey.enabled {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    hintLabel
                    Spacer(minLength: 8)
                    enableButton
                }

                VStack(alignment: .leading, spacing: 8) {
                    hintLabel
                    HStack {
                        Spacer(minLength: 0)
                        enableButton
                    }
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(Color.indigo.opacity(0.075), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.indigo.opacity(0.20), lineWidth: 0.75)
            )
        }
    }

    private var hintLabel: some View {
        HStack(spacing: 7) {
            Image(systemName: "capslock.fill")
                .toolboxFont(.system(size: 11, weight: .semibold))
                .foregroundStyle(indigoText)
            Text(message)
                .toolboxFont(.caption)
                .foregroundStyle(Color.primary.opacity(0.80))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var enableButton: some View {
        Button {
            MainWindowController.shared.navState.navigate(toShortcutsAnchor: .hyperKey)
        } label: {
            Text("Enable Hyper Key →")
                .toolboxFont(.caption.weight(.semibold))
                .foregroundStyle(indigoText)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color.indigo.opacity(0.16), in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color.indigo.opacity(0.30), lineWidth: 0.75)
                )
                .menuRowHover(cornerRadius: 999, color: .indigo, fillOpacity: 0.08, borderOpacity: 0.25)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .fixedSize(horizontal: true, vertical: false)
        .pointerCursor()
    }
}
