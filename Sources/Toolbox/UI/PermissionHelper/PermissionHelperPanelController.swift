import AppKit
import SwiftUI

/// Shows the permission drag card under System Settings' app list while a privacy pane is
/// open and the permission is still off (`docs/feature-specs/permission_drag_guide.md`).
///
/// `PermissionsManager.openSystemSettings` calls `show(_:)` for every privacy pane it opens,
/// so every "Open Settings" / "Grant Access" path gets the card without per-call wiring.
@MainActor
final class PermissionHelperPanelController: ObservableObject {
    static let shared = PermissionHelperPanelController()

    /// Geometry check rate while tracking System Settings.
    static let tickInterval: TimeInterval = 0.18
    /// Live grant re-check rate while the card is up.
    static let grantProbeInterval: TimeInterval = 1.0
    /// How long the check stays up after the grant.
    static let grantedLinger: TimeInterval = 1.8
    /// The card rises this far into place when it first appears.
    static let entranceRise: CGFloat = 10

    // Published for the Developer › Permissions page.
    @Published private(set) var activeKind: ModulePermissionNeed.Kind?
    @Published private(set) var activePhase: PermissionHelperPhase?
    @Published private(set) var isCardOnScreen = false
    /// Developer preview: shows the card even though the permission is already on.
    @Published private(set) var isPreview = false

    private var panel: PointerCursorNSPanel?
    private var hosting: PointerCursorHostingView<PermissionHelperView>?
    private var model: PermissionHelperModel?
    private var tracker: PermissionHelperTracker?
    private var timer: Timer?
    private var lastGrantProbeAt: Date = .distantPast
    private var closeWorkItem: DispatchWorkItem?
    private var previewGranted = false
    private var entranceEndsAt: Date = .distantPast
    private var fadeGeneration = 0

    private init() {}

    /// The permission the card is tracking, if any.
    var trackedKind: ModulePermissionNeed.Kind? { activeKind }

    func show(_ kind: ModulePermissionNeed.Kind) {
        guard !PermissionsManager.isRunningInDiagnosticMode else { return }
        guard !PermissionsManager.shared.isGranted(kind) else { return }
        start(kind, preview: false)
    }

    /// Developer Tools: opens the pane and shows the card whatever the grant state, so its
    /// placement can be checked on a Mac where every permission is already on.
    func preview(_ kind: ModulePermissionNeed.Kind) {
        guard !PermissionsManager.isRunningInDiagnosticMode else { return }
        switch kind {
        case .accessibility: PermissionsManager.shared.openAccessibilitySettings()
        case .inputMonitoring: PermissionsManager.shared.openInputMonitoringSettingsPanel()
        case .screenRecording: ScreenCapturePermission.openSystemSettings()
        }
        start(kind, preview: true)
    }

    /// Developer Tools: plays the granted state on the card being previewed.
    func previewGrant() {
        guard isPreview, tracker != nil else { return }
        previewGranted = true
        tick()
    }

    func close() {
        timer?.invalidate()
        timer = nil
        closeWorkItem?.cancel()
        closeWorkItem = nil
        tracker = nil
        isPreview = false
        previewGranted = false
        hidePanel(fading: true)
        activeKind = nil
        activePhase = nil
    }

    private func start(_ kind: ModulePermissionNeed.Kind, preview: Bool) {
        isPreview = preview
        previewGranted = false
        closeWorkItem?.cancel()
        closeWorkItem = nil
        let model = ensureModel(kind: kind)
        model.kind = kind
        model.phase = .waitingForSettings
        tracker = PermissionHelperTracker(startedAt: Date())
        lastGrantProbeAt = .distantPast
        activeKind = kind
        activePhase = .waitingForSettings
        hidePanel()
        startTimer()
        tick()
    }

    // MARK: Tracking

    private func startTimer() {
        guard timer == nil else { return }
        let newTimer = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // .common so the card keeps following Settings during a drag session.
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func tick() {
        guard var tracker, let model else { return }
        let granted = isPreview ? previewGranted : PermissionsManager.shared.isGranted(model.kind)
        let decision = tracker.step(
            settings: SystemSettingsWindowLocator.current(),
            settingsRunning: SystemSettingsWindowLocator.isSettingsRunning,
            granted: granted,
            now: Date()
        )
        self.tracker = tracker
        syncPhase(tracker.phase)

        switch decision {
        case .wait, .keep:
            break
        case .follow(let settingsFrame):
            place(nextTo: settingsFrame)
        case .hide:
            hidePanel()
        case .close:
            close()
            return
        }

        if tracker.phase == .granted {
            scheduleCloseAfterGrant()
        } else if tracker.phase != .waitingForSettings, !isPreview {
            probeGrantIfDue(for: model.kind)
        }
    }

    private func syncPhase(_ phase: PermissionHelperPhase) {
        if model?.phase != phase { model?.phase = phase }
        if activePhase != phase { activePhase = phase }
    }

    /// The 1 Hz permission poll can't see some live grants (Input Monitoring and Screen
    /// Recording are cached per process), so ask the uncached probes while the card is up.
    private func probeGrantIfDue(for kind: ModulePermissionNeed.Kind, force: Bool = false) {
        let now = Date()
        guard force || now.timeIntervalSince(lastGrantProbeAt) >= Self.grantProbeInterval else { return }
        lastGrantProbeAt = now
        let permissions = PermissionsManager.shared
        switch kind {
        case .accessibility: permissions.refreshInBackground()
        case .inputMonitoring: permissions.probeInputMonitoringUncachedAsync()
        case .screenRecording: permissions.probeScreenRecording()
        }
    }

    private func scheduleCloseAfterGrant() {
        guard closeWorkItem == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.close() }
        }
        closeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.grantedLinger, execute: work)
    }

    // MARK: Panel

    private func place(nextTo settingsFrame: CGRect) {
        let panel = ensurePanel()
        let screens = NSScreen.screens.map { (frame: $0.frame, visibleFrame: $0.visibleFrame) }
        guard let visible = SystemSettingsWindowLocator.visibleFrame(containing: settingsFrame, screens: screens) else {
            return
        }
        let frame = PermissionHelperPlacement.cardFrame(
            settingsFrame: settingsFrame,
            cardSize: panel.frame.size,
            visibleFrame: visible
        )
        guard !panel.isVisible else {
            // Let the entrance finish; a tick mid-rise would snap it into place.
            guard Date() >= entranceEndsAt else { return }
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            return
        }

        // Entrance: rise a few points while fading in (fade only with Reduce Motion).
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrame(reduceMotion ? frame : frame.offsetBy(dx: 0, dy: -Self.entranceRise), display: false)
        fadeGeneration += 1
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        setOnScreen(true)
        let duration = reduceMotion ? ToolboxMotion.fast : ToolboxMotion.normal
        entranceEndsAt = Date().addingTimeInterval(duration)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = ToolboxMotion.easeOutTimingFunction
            panel.animator().alphaValue = 1
            if !reduceMotion { panel.animator().setFrame(frame, display: true) }
        }
    }

    /// Hides the card. Closing fades it out quickly; hiding behind another window is instant,
    /// since that window already covers it. A newer show or hide cancels a fade in progress.
    private func hidePanel(fading: Bool = false) {
        fadeGeneration += 1
        setOnScreen(false)
        guard let panel, panel.isVisible else { return }
        guard fading, !ToolboxMotion.isAutomatedRun else {
            panel.orderOut(nil)
            panel.alphaValue = 1
            return
        }
        let generation = fadeGeneration
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = ToolboxMotion.fast
            context.timingFunction = ToolboxMotion.easeOutTimingFunction
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak panel] in
            MainActor.assumeIsolated {
                guard let self, let panel, self.fadeGeneration == generation else { return }
                panel.orderOut(nil)
                panel.alphaValue = 1
            }
        })
    }

    private func setOnScreen(_ onScreen: Bool) {
        if model?.isOnScreen != onScreen { model?.isOnScreen = onScreen }
        if isCardOnScreen != onScreen { isCardOnScreen = onScreen }
    }

    private func ensureModel(kind: ModulePermissionNeed.Kind) -> PermissionHelperModel {
        if let model { return model }
        let model = PermissionHelperModel(kind: kind)
        model.onClose = { [weak self] in self?.close() }
        model.onDragBegan = { [weak self] in self?.dragBegan() }
        model.onDragEnded = { [weak self] in self?.dragEnded() }
        model.onRevealInFinder = { [weak model] in
            guard let model else { return }
            NSWorkspace.shared.activateFileViewerSelecting([model.bundleURL])
        }
        self.model = model
        return model
    }

    private func dragBegan() {
        tracker?.beginDrag()
        if let tracker { syncPhase(tracker.phase) }
    }

    private func dragEnded() {
        tracker?.endDrag()
        if let tracker { syncPhase(tracker.phase) }
        // A drop into the list can turn the switch on right away.
        if let kind = model?.kind, !isPreview {
            probeGrantIfDue(for: kind, force: true)
        }
        tick()
    }

    private func ensurePanel() -> PointerCursorNSPanel {
        if let panel { return panel }
        guard let model else { fatalError("PermissionHelperPanelController: model must exist before the panel") }

        let hosting = PointerCursorHostingView(rootView: PermissionHelperView(model: model))
        // The controller sizes the panel once; state changes must not resize the window.
        hosting.sizingOptions = []
        let size = Self.measuredCardSize(model: model)
        hosting.frame = NSRect(origin: .zero, size: size)

        let panel = PointerCursorNSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.title = "Toolbox permission helper"
        ToolboxTheme.applyDarkAppearance(to: panel)
        panel.contentView = hosting

        self.panel = panel
        self.hosting = hosting
        return panel
    }

    /// The card's size; both states share it (the main row has a fixed height).
    static func measuredCardSize(model: PermissionHelperModel) -> NSSize {
        let probe = PermissionHelperModel(kind: model.kind, phase: .showing, bundleURL: model.bundleURL)
        let measuring = NSHostingView(rootView: PermissionHelperView(model: probe))
        let fitting = measuring.fittingSize
        return NSSize(width: ceil(max(fitting.width, PermissionHelperView.width)), height: ceil(fitting.height))
    }

    // MARK: Testing

    internal var panelForTesting: NSPanel? { panel }
    internal var modelForTesting: PermissionHelperModel? { model }
}
