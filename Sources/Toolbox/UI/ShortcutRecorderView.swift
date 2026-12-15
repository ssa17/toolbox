import AppKit
import Carbon
import SwiftUI

@MainActor
internal final class ShortcutRecorderCoordinator: ObservableObject {
    static let shared = ShortcutRecorderCoordinator()

    @Published private(set) var activeRecorderID: String?
    @Published private(set) var heldModifiers: [KeyModifier] = []
    @Published private(set) var bareKeyHint: String?

    private var keyMonitor: Any?
    private var mouseMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var windowResignObserver: NSObjectProtocol?
    private var windowCloseObserver: NSObjectProtocol?
    private var bareKeyHintTask: Task<Void, Never>?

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
        onCapture: @escaping (ShortcutSpec) -> Void
    ) {
        stopRecording()

        activeRecorderID = id
        heldModifiers = Self.mergedModifiers(eventFlags: NSEvent.modifierFlags)
        bareKeyHint = nil
        HotKeyManager.shared.setSuspendedForRecording(true)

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

            if event.type == .flagsChanged {
                self.heldModifiers = Self.mergedModifiers(eventFlags: event.modifierFlags)
                return event
            }

            let mods = Self.mergedModifiers(eventFlags: event.modifierFlags)

            // Escape with no modifiers cancels recording without changing shortcut.
            if event.keyCode == UInt16(kVK_Escape) && mods.isEmpty {
                self.stopRecording()
                return nil
            }

            // Delete / Forward Delete with no modifiers clears the shortcut.
            if (event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete)) && mods.isEmpty {
                self.stopRecording()
                onCapture(.none)
                return nil
            }

            guard let keyName = ShortcutSpec.keyName(for: event.keyCode) else {
                NSSound.beep()
                return nil
            }

            let captured = ShortcutSpec(key: keyName, modifiers: mods)
            guard !mods.isEmpty || captured.isFunctionKey else {
                NSSound.beep()
                self.showBareKeyHint()
                return nil
            }

            self.stopRecording()
            onCapture(captured)
            return nil
        }
    }

    private func showBareKeyHint() {
        bareKeyHintTask?.cancel()
        bareKeyHint = "Add ⌘, ⌥, ⌃, or ⇧ (or use F1–F20)"
        bareKeyHintTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.bareKeyHint = nil
        }
    }

    func stopRecording(ifID matchesID: String? = nil) {
        if let matchesID, activeRecorderID != matchesID {
            return
        }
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
        bareKeyHintTask?.cancel()
        bareKeyHintTask = nil
        bareKeyHint = nil
        activeRecorderID = nil
        heldModifiers = []
        HotKeyManager.shared.setSuspendedForRecording(false)
    }
}

private struct RecorderWindowFrameReader: NSViewRepresentable {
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
    }
}

@MainActor
private final class RecorderInstanceBox: ObservableObject {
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

                if issue.isInApp {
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
}

@MainActor
private final class ShortcutPickerPopoverVisibility: ObservableObject {
    @Published var isPresented = false
}

@MainActor
private final class ChordLevelHoverState: ObservableObject {
    @Published var hoveredLevel: ShortcutModifierLevel? = nil
}

private struct ShortcutChordLevelSwitch: View {
    let activeLevel: ShortcutModifierLevel
    let accentColor: Color
    let onSelect: (ShortcutModifierLevel) -> Void

    @StateObject private var hoverState = ChordLevelHoverState()

    private var readableAccent: Color {
        ToolboxTheme.readableAccentText(for: accentColor)
    }

    var body: some View {
        HStack(spacing: 2) {
            segmentButton(.basic, helpText: "Basic chord (⌃ ⌥ ⌘) — single-key hold with Hyper Key")
            segmentButton(.advanced, helpText: "Advanced chord (⇧ ⌃ ⌥ ⌘) — Hyper Key + Shift")
        }
        .padding(2.5)
        .frame(height: 28)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.15), value: activeLevel)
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

struct ShortcutRecorderView: View {
    let shortcut: ShortcutSpec
    var defaultShortcut: ShortcutSpec? = nil
    var sourceID: String? = nil
    var registrationKey: String? = nil
    var accentColor: Color = ToolboxTheme.accentBlue
    var allowsChordKeyPicker: Bool = true
    var showConflictWarnings: Bool = true
    /// Keeps a set shortcut on one line (pill · Pick · reset · clear) instead of the stacked
    /// Basic/Advanced header. The Pick popover still offers both chords. Use in long lists.
    var prefersCompactLayout: Bool = false
    let onChange: (ShortcutSpec) -> Void

    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var hotKeyManager = HotKeyManager.shared
    @ObservedObject private var coordinator = ShortcutRecorderCoordinator.shared
    @StateObject private var instance = RecorderInstanceBox()
    @StateObject private var popoverState = ShortcutPickerPopoverVisibility()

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

    private func beginOrStopCapture() {
        if isRecording {
            coordinator.stopRecording(ifID: instance.id)
        } else {
            popoverState.isPresented = false
            let trackingView = instance.trackingView
            coordinator.beginRecording(
                id: instance.id,
                anchorButtonFrameInWindow: { [weak trackingView] in
                    trackingView?.liveFrameInWindow()
                },
                onCapture: onChange
            )
        }
    }

    private var hasResetButton: Bool {
        if let defaultShortcut, !defaultShortcut.isEmpty, shortcut != defaultShortcut {
            return true
        }
        return false
    }

    private var hasClearButton: Bool {
        !shortcut.isEmpty
    }

    private var hairlineDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.10))
            .frame(width: 1, height: 16)
    }

    private var showsStackedHeader: Bool {
        allowsChordKeyPicker && !shortcut.isEmpty && !prefersCompactLayout
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            VStack(alignment: .trailing, spacing: 5) {
                if showsStackedHeader {
                    HStack(spacing: 6) {
                        ShortcutChordLevelSwitch(
                            activeLevel: ShortcutModifierLevel.level(for: shortcut.modifiers),
                            accentColor: accentColor
                        ) { level in
                            coordinator.stopRecording(ifID: instance.id)
                            popoverState.isPresented = false
                            onChange(ShortcutSpec(key: shortcut.key, modifiers: level.modifiers))
                        }

                        keyPickerHeaderButton
                    }
                    .opacity(isRecording ? 0.45 : 1.0)

                    if isRecording {
                        recordingControl(expanded: true)
                    } else {
                        stackedPreviewControl
                    }
                } else {
                    if isRecording {
                        recordingControl(expanded: false)
                    } else {
                        idleControl
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            if isRecording {
                Text(coordinator.bareKeyHint ?? "Press keys · ⌫ clear · Esc cancel")
                    .toolboxFont(.caption2)
                    .foregroundStyle(coordinator.bareKeyHint != nil ? ToolboxTheme.readableAccentText(for: .orange) : .secondary)
            }

            if showConflictWarnings {
                ShortcutConflictStatusView(
                    shortcut: shortcut,
                    sourceID: sourceID,
                    registrationKey: registrationKey,
                    preResolvedIssue: activeIssue,
                    usesPreResolvedIssue: true,
                    onAssignHere: { onChange(shortcut) }
                )
            }
        }
        .onDisappear {
            popoverState.isPresented = false
            coordinator.stopRecording(ifID: instance.id)
        }
    }

    private var keyPickerHeaderButton: some View {
        Button {
            coordinator.stopRecording(ifID: instance.id)
            popoverState.isPresented.toggle()
        } label: {
            HStack(spacing: 4) {
                Text("Key")
                    .toolboxFont(.system(size: 11.5, weight: .medium))
                Image(systemName: "chevron.down")
                    .toolboxFont(.system(size: 8.5, weight: .semibold))
            }
            .foregroundStyle(popoverState.isPresented ? readableAccent : Color.primary.opacity(0.84))
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(
                popoverState.isPresented ? accentColor.opacity(0.18) : Color.primary.opacity(0.055),
                in: RoundedRectangle(cornerRadius: 7.5, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .strokeBorder(
                        popoverState.isPresented ? readableAccent.opacity(0.55) : Color.primary.opacity(0.12),
                        lineWidth: 1
                    )
            )
            .menuRowHover(cornerRadius: 7.5, fillOpacity: popoverState.isPresented ? 0 : 0.05, borderOpacity: popoverState.isPresented ? 0 : 0.14)
            .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityLabel("Pick shortcut chord and key")
        .help("Pick key or chord")
        .pointerCursor()
        .popover(isPresented: $popoverState.isPresented, arrowEdge: .bottom) {
            shortcutPickerPopoverContent
        }
    }

    private func recordingControl(expanded: Bool) -> some View {
        HStack(spacing: 0) {
            Button {
                beginOrStopCapture()
            } label: {
                HStack(spacing: 6) {
                    if expanded {
                        Spacer(minLength: 6)
                    }
                    Circle()
                        .fill(readableAccent)
                        .frame(width: 6, height: 6)
                    if coordinator.heldModifiers.isEmpty {
                        Text("Press shortcut…")
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    } else {
                        ShortcutPill(tokens: coordinator.heldModifiers.map(\.symbol) + ["…"])
                    }
                    if expanded {
                        Spacer(minLength: 6)
                    }
                }
                .padding(.horizontal, expanded ? 4 : 10)
                .frame(maxWidth: expanded ? .infinity : nil, minHeight: 28, maxHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Press keys (⌫ to clear, Esc to cancel)")
            .pointerCursor()

            hairlineDivider

            Button {
                coordinator.stopRecording(ifID: instance.id)
            } label: {
                Image(systemName: "xmark")
                    .toolboxFont(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 28)
                    .contentShape(Rectangle())
                    .menuRowHover(cornerRadius: 0, fillOpacity: 0.06, borderOpacity: 0)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityLabel("Cancel recording")
            .help("Cancel recording (Esc)")
            .pointerCursor()
        }
        .frame(maxWidth: expanded ? .infinity : nil, minHeight: 30, maxHeight: 30)
        .background(accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(readableAccent, lineWidth: 1.25)
        )
        .background(
            RecorderWindowFrameReader { view in
                instance.trackingView = view
            }
        )
    }

    private var stackedPreviewControl: some View {
        HStack(spacing: 0) {
            Button {
                beginOrStopCapture()
            } label: {
                HStack(spacing: 6) {
                    Spacer(minLength: 8)
                    ShortcutPill(shortcut: shortcut)
                    Spacer(minLength: 8)
                }
                .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28)
                .contentShape(Rectangle())
                .menuRowHover(cornerRadius: 0, fillOpacity: 0.06, borderOpacity: 0)
                .background(
                    RecorderWindowFrameReader { view in
                        instance.trackingView = view
                    }
                )
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Click and press keys to record a custom shortcut")
            .pointerCursor()

            if hasResetButton, let defaultShortcut {
                hairlineDivider

                Button {
                    popoverState.isPresented = false
                    coordinator.stopRecording(ifID: instance.id)
                    onChange(defaultShortcut)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .toolboxFont(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 28)
                        .contentShape(Rectangle())
                        .menuRowHover(cornerRadius: 0, fillOpacity: 0.06, borderOpacity: 0)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityLabel("Reset shortcut to default")
                .help("Reset to default (\(defaultShortcut.displayString))")
                .pointerCursor()
            }

            if hasClearButton {
                hairlineDivider

                Button {
                    popoverState.isPresented = false
                    coordinator.stopRecording(ifID: instance.id)
                    onChange(.none)
                } label: {
                    Image(systemName: "xmark")
                        .toolboxFont(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 28)
                        .contentShape(Rectangle())
                        .menuRowHover(cornerRadius: 0, fillOpacity: 0.06, borderOpacity: 0)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityLabel("Clear shortcut")
                .help("Clear shortcut")
                .pointerCursor()
            }
        }
        .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30)
        .background(
            activeIssue != nil ? Color.orange.opacity(0.09) : Color.primary.opacity(0.065),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    activeIssue != nil ? Color.orange.opacity(0.62) : Color.primary.opacity(0.14),
                    lineWidth: 1
                )
        )
    }

    private var idleControl: some View {
        HStack(spacing: 0) {
            Button {
                beginOrStopCapture()
            } label: {
                HStack(spacing: 6) {
                    if !shortcut.isEmpty {
                        ShortcutPill(shortcut: shortcut)
                            .padding(.horizontal, 9)
                    } else {
                        Image(systemName: "plus.circle")
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text("Record Shortcut")
                            .toolboxFont(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, shortcut.isEmpty ? 10 : 0)
                .frame(height: 28)
                .contentShape(Rectangle())
                .menuRowHover(cornerRadius: 0, fillOpacity: 0.06, borderOpacity: 0)
                .background(
                    RecorderWindowFrameReader { view in
                        instance.trackingView = view
                    }
                )
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Click and press a shortcut")
            .pointerCursor()

            if allowsChordKeyPicker {
                hairlineDivider

                Button {
                    coordinator.stopRecording(ifID: instance.id)
                    popoverState.isPresented.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Text("Pick")
                            .toolboxFont(.caption.weight(.medium))
                        Image(systemName: "chevron.down")
                            .toolboxFont(.system(size: 9, weight: .semibold))
                    }
                    .padding(.horizontal, 9)
                    .foregroundStyle(popoverState.isPresented ? readableAccent : .secondary)
                    .frame(height: 28)
                    .contentShape(Rectangle())
                    .menuRowHover(cornerRadius: 0, fillOpacity: 0.06, borderOpacity: 0)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityLabel("Pick shortcut chord and key")
                .help("Pick key or chord")
                .pointerCursor()
                .popover(isPresented: $popoverState.isPresented, arrowEdge: .bottom) {
                    shortcutPickerPopoverContent
                }
            }

            if hasResetButton, let defaultShortcut {
                hairlineDivider

                Button {
                    popoverState.isPresented = false
                    coordinator.stopRecording(ifID: instance.id)
                    onChange(defaultShortcut)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .toolboxFont(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 28)
                        .contentShape(Rectangle())
                        .menuRowHover(cornerRadius: 0, fillOpacity: 0.06, borderOpacity: 0)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityLabel("Reset shortcut to default")
                .help("Reset to default (\(defaultShortcut.displayString))")
                .pointerCursor()
            }

            if hasClearButton {
                hairlineDivider

                Button {
                    popoverState.isPresented = false
                    coordinator.stopRecording(ifID: instance.id)
                    onChange(.none)
                } label: {
                    Image(systemName: "xmark")
                        .toolboxFont(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 28)
                        .contentShape(Rectangle())
                        .menuRowHover(cornerRadius: 0, fillOpacity: 0.06, borderOpacity: 0)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityLabel("Clear shortcut")
                .help("Clear shortcut")
                .pointerCursor()
            }
        }
        .frame(height: 30)
        .background(
            activeIssue != nil ? Color.orange.opacity(0.09) : Color.primary.opacity(0.065),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    activeIssue != nil ? Color.orange.opacity(0.62) : Color.primary.opacity(0.14),
                    lineWidth: 1
                )
        )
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
            onChange: onChange,
            onStartRecording: {
                popoverState.isPresented = false
                DispatchQueue.main.async {
                    beginOrStopCapture()
                }
            },
            onDismiss: {
                popoverState.isPresented = false
            }
        )
    }
}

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
