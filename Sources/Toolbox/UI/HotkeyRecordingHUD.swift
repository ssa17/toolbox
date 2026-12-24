import AppKit
import SwiftUI

// MARK: - Floating Large Recording HUD

@MainActor
final class HotkeyRecordingHUDController: ObservableObject {
    static let shared = HotkeyRecordingHUDController()
    /// Tall enough for a 3-line conflict prompt plus the card's shadow.
    static let panelSize = NSSize(width: 520, height: 170)
    /// Gap between the panel's edge and the recorder. The panel's transparent margin adds the
    /// rest, so a 2-line card sits about 31pt from the recorder.
    private static let anchorGap: CGFloat = 3

    enum Phase: Equatable {
        case hidden
        case recording
        case saved(tokens: [String], pressed: Bool)
    }

    @Published var phase: Phase = .hidden
    @Published var accentColor: Color = ToolboxTheme.accentBlue
    @Published var shakeOffset: CGFloat = 0

    private var panel: NSPanel?
    private var activeRecorderID: String?
    private var generation: UInt64 = 0
    private var shakeGeneration: UInt64 = 0

    private init() {}

    private var reduceMotionEnabled: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func triggerShake(amplitude: CGFloat = 6) {
        guard !reduceMotionEnabled else {
            resetShake()
            return
        }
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

    func show(recorderID: String, anchorFrameOnScreen: CGRect?, accentColor: Color) {
        generation &+= 1
        resetShake()
        activeRecorderID = recorderID
        self.accentColor = accentColor

        let hudPanel = ensurePanel()
        let frame = targetFrame(for: anchorFrameOnScreen)
        hudPanel.setFrame(frame, display: true)
        hudPanel.orderFrontRegardless()

        if reduceMotionEnabled {
            phase = .recording
        } else {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                phase = .recording
            }
        }
    }

    func dismissWithSave(recorderID: String, shortcut: ShortcutSpec) {
        guard activeRecorderID == recorderID else { return }
        resetShake()
        if reduceMotionEnabled || shortcut.isEmpty {
            dismiss(recorderID: recorderID)
            return
        }

        generation &+= 1
        let gen = generation
        let tokens = shortcut.tokens

        phase = .saved(tokens: tokens, pressed: false)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) { [weak self] in
            guard let self, self.generation == gen else { return }
            self.phase = .saved(tokens: tokens, pressed: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.165) { [weak self] in
            guard let self, self.generation == gen else { return }
            self.phase = .saved(tokens: tokens, pressed: false)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.620) { [weak self] in
            guard let self, self.generation == gen else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                self.phase = .hidden
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.820) { [weak self] in
            guard let self, self.generation == gen else { return }
            self.activeRecorderID = nil
            self.panel?.orderOut(nil)
        }
    }

    func dismiss(recorderID: String? = nil) {
        if let recorderID, activeRecorderID != recorderID {
            return
        }
        if case .saved = phase, recorderID != nil {
            return
        }

        generation &+= 1
        let gen = generation
        resetShake()
        activeRecorderID = nil

        if reduceMotionEnabled {
            phase = .hidden
            panel?.orderOut(nil)
        } else {
            withAnimation(.easeOut(duration: 0.14)) {
                phase = .hidden
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                guard let self, self.generation == gen else { return }
                self.panel?.orderOut(nil)
            }
        }
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }
        let p = ToolboxFloatingPanel(
            contentRect: NSRect(origin: .zero, size: Self.panelSize),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        p.isReleasedWhenClosed = false
        p.isFloatingPanel = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        ToolboxTheme.applyDarkAppearance(to: p)

        let hosting = NSHostingView(rootView: HotkeyRecordingHUDView().toolboxDarkAppearance())
        hosting.frame = NSRect(origin: .zero, size: Self.panelSize)
        hosting.autoresizingMask = [.width, .height]
        p.contentView = hosting

        self.panel = p
        return p
    }

    private func targetFrame(for anchorFrameOnScreen: CGRect?) -> NSRect {
        let size = Self.panelSize
        let screen = screenContaining(anchorFrameOnScreen) ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else {
            return NSRect(origin: .zero, size: size)
        }

        guard let anchor = anchorFrameOnScreen else {
            let x = round(visible.midX - size.width / 2)
            let y = round(visible.maxY - size.height - 80)
            return NSRect(x: x, y: y, width: size.width, height: size.height)
        }

        // Center horizontally over the compact recorder, clamped with 16pt screen margin.
        let idealX = round(anchor.midX - size.width / 2)
        let minX = visible.minX + 16
        let maxX = max(minX, visible.maxX - size.width - 16)
        let x = min(max(idealX, minX), maxX)

        // Sit above the compact recorder; flip below it if near the top edge.
        let aboveY = round(anchor.maxY + Self.anchorGap)
        let belowY = round(anchor.minY - size.height - Self.anchorGap)
        let y: CGFloat
        if aboveY + size.height <= visible.maxY - 12 {
            y = aboveY
        } else {
            y = max(visible.minY + 12, belowY)
        }

        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func screenContaining(_ rect: CGRect?) -> NSScreen? {
        guard let rect else { return nil }
        let center = NSPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(center) }
    }
}

private struct HUDContentSnapshot: Equatable {
    var heldModifiers: [KeyModifier] = []
    var rejectedTokens: [String] = []
    var bareKeyHint: String? = nil
    var rejectionKind: ShortcutRecorderCoordinator.RejectionKind? = nil
}

private struct SavedHUDContent: Equatable {
    var tokens: [String]
    var pressed: Bool
}

struct HotkeyRecordingHUDView: View {
    @ObservedObject private var hud = HotkeyRecordingHUDController.shared
    @ObservedObject private var coordinator = ShortcutRecorderCoordinator.shared
    @StateObject private var frozenContent = KeyCapStateBox(HUDContentSnapshot())
    @StateObject private var frozenSaved = KeyCapStateBox<SavedHUDContent?>(nil)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isVisible: Bool {
        hud.phase != .hidden
    }

    private var liveContent: HUDContentSnapshot {
        HUDContentSnapshot(
            heldModifiers: coordinator.heldModifiers,
            rejectedTokens: coordinator.rejectedTokens,
            bareKeyHint: coordinator.bareKeyHint,
            rejectionKind: coordinator.rejectionKind
        )
    }

    private var displayContent: HUDContentSnapshot {
        hud.phase == .recording ? liveContent : frozenContent.value
    }

    /// While a hidden HUD is fading out, show the last saved card (if saving)
    /// or the last recording card, never an empty "Press shortcut..." state.
    private var displayPhase: HotkeyRecordingHUDController.Phase {
        if case .hidden = hud.phase, let saved = frozenSaved.value {
            return .saved(tokens: saved.tokens, pressed: saved.pressed)
        }
        return hud.phase
    }

    private var isSaved: Bool {
        if case .saved = displayPhase { return true }
        return false
    }

    private var isRejected: Bool {
        !displayContent.rejectedTokens.isEmpty
    }

    private var isConflictHint: Bool {
        displayContent.rejectionKind == .conflict || displayContent.rejectionKind == .needsConfirmation
    }

    private var borderColor: Color {
        if isSaved {
            return Color.green.opacity(0.75)
        }
        if isRejected {
            return Color.toolboxWarning.opacity(0.78)
        }
        return Color.white.opacity(0.16)
    }

    var body: some View {
        ZStack {
            if isVisible {
                VStack(spacing: 10) {
                    hudKeyContent
                    hudCaption
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 18)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(.ultraThinMaterial)
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(white: 0.10).opacity(0.92))
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.46), radius: 22, x: 0, y: 10)
                .offset(x: hud.shakeOffset)
                .transition(
                    reduceMotion
                        ? .identity
                        : .scale(scale: 0.90).combined(with: .opacity).combined(with: .offset(y: 6))
                )
                // Only animate live recording updates. Scoping to .recording keeps the
                // recording -> saved swap atomic instead of crossfading through an empty card.
                // Rejection changes are handled in place by the single KeyCapRow below.
                .animation(
                    reduceMotion || hud.phase != .recording
                        ? nil
                        : .spring(response: 0.25, dampingFraction: 0.78),
                    value: coordinator.heldModifiers
                )
            }
        }
        .frame(
            width: HotkeyRecordingHUDController.panelSize.width,
            height: HotkeyRecordingHUDController.panelSize.height
        )
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78), value: isVisible)
        .onChange(of: liveContent) { _, next in
            guard hud.phase == .recording else { return }
            frozenContent.value = next
        }
        .onChange(of: hud.phase) { _, phase in
            switch phase {
            case .recording:
                frozenSaved.value = nil
                frozenContent.value = liveContent
            case .saved(let tokens, let pressed):
                frozenSaved.value = SavedHUDContent(tokens: tokens, pressed: pressed)
            case .hidden:
                break
            }
        }
    }

    @ViewBuilder
    private var hudKeyContent: some View {
        switch displayPhase {
        case .saved(let tokens, let pressed):
            KeyCapRow(
                tokens: tokens,
                size: .large,
                allPressed: pressed,
                tone: .saved
            )
        case .recording, .hidden:
            if !displayContent.rejectedTokens.isEmpty || !displayContent.heldModifiers.isEmpty {
                let isRejected = !displayContent.rejectedTokens.isEmpty
                KeyCapRow(
                    tokens: isRejected
                        ? displayContent.rejectedTokens
                        : displayContent.heldModifiers.map(\.symbol),
                    size: .large,
                    allPressed: true,
                    tone: isRejected ? .rejected : .active(hud.accentColor),
                    showsGhost: !isRejected
                )
            } else {
                HStack(spacing: 12) {
                    GhostKeyCap(size: .large)
                    Text("Press shortcut...")
                        .toolboxFont(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.90))
                }
            }
        }
    }

    @ViewBuilder
    private var hudCaption: some View {
        switch displayPhase {
        case .saved:
            Label("Saved", systemImage: "checkmark.circle.fill")
                .toolboxFont(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(ToolboxTheme.readableAccentText(for: .green))
        case .recording, .hidden:
            if let message = displayContent.bareKeyHint, !message.isEmpty {
                // Match the recording caption width so long conflict/reserved hints wrap
                // instead of growing the HUD card past its normal size. Three lines fit the
                // longest prompts (several owners, or Window Switcher's refusal).
                Label(message, systemImage: isConflictHint ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    .toolboxFont(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: .toolboxWarning))
                    .lineLimit(3)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 283)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !displayContent.heldModifiers.isEmpty {
                Text("Press any key to save · Release modifiers to cancel")
                    .toolboxFont(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.68))
            } else {
                Text("Hold modifiers + key · ⌫ alone clears · Esc cancels")
                    .toolboxFont(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.68))
            }
        }
    }
}
