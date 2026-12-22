import AppKit
import SwiftUI

/// One display's toast panel: its own stage model, panel, frame animator and hover state.
/// `HUDToast` keeps a presenter per connected display so a toast can appear on one screen
/// or, when Settings asks, on all of them at once.
@MainActor
final class HUDToastPresenter {
    let screenKey: String
    let model = HUDToastStageModel()
    var panel: PointerCursorNSPanel?
    var frameAnimator: HUDToastFrameAnimator?
    var islandAnchor: HUDToastIslandAnchor?
    /// Measured left wing width (including the ear) so the notch spacer stays aligned with the notch.
    var islandLeftWingWidth: CGFloat?
    /// The hover card's size, measured when the toast arrives so opening never stalls.
    var expandedIslandSize: CGSize?
    /// The static transparent NSPanel frame covering all animation states and shadow padding.
    var canvasFrame: NSRect = .zero
    /// The canvas the stage's offsets are measured in: the first one of this showing. Later
    /// canvases only add a shift, so a toast that's still moving isn't knocked off course.
    var stageCanvas: NSRect = .zero
    /// The settled toast frame in screen coordinates.
    var restingFrame: NSRect = .zero
    /// Placement used when animating non-Island entrances and dismissals.
    var placement: HUDToastPlacement = .standard
    var isHovered = false
    var expandTask: DispatchWorkItem?

    init(screenKey: String) {
        self.screenKey = screenKey
    }
}

/// Toolbox's system-wide toast: a small pill at the top of the screen you're working on that
/// confirms a shortcut, or a card with one button when there's something to do (a missing
/// permission). One at a time; a new toast morphs the current one instead of stacking.
/// Pills never take clicks; cards do, and pause while hovered.
@MainActor
final class HUDToast {
    static let shared = HUDToast()

    static let fixedHeight: CGFloat = 44
    static let minWidth: CGFloat = 200
    static let cardWidth: CGFloat = 380
    nonisolated static let cardCornerRadius: CGFloat = 14
    /// Top edge inset from the top of the screen's visible frame.
    static let topInset: CGFloat = 80
    static let screenHorizontalMargin: CGFloat = 16
    /// A short confirmation.
    static let defaultDuration: TimeInterval = 2.0
    /// Warnings, missing permissions and failures.
    static let attentionDuration: TimeInterval = 3.5
    static let secondsPerExtraWord: TimeInterval = 0.2
    static let actionMinimumDuration: TimeInterval = 6.0
    /// After the pointer leaves a card, it stays at least this long.
    static let hoverGrace: TimeInterval = 2.0
    /// The entrance drops the toast in from this far above its resting place.
    static let entranceDrop: CGFloat = 8

    private var presenters: [HUDToastPresenter] = []
    private var primaryPresenter: HUDToastPresenter?
    private var dismissTask: DispatchWorkItem?
    private var generation: UInt64 = 0
    private var dismissDeadline: Date?
    private var isHovered = false
    /// Hovering an island waits a moment before expanding, so passing by doesn't open it.
    static let hoverIntentDelay: TimeInterval = 0.3
    /// After the pointer leaves, the island waits this long before closing its card.
    static let hoverExitDelay: TimeInterval = 0.1
    /// The island's words fade while they ride with the shape, never before or after it.
    static let islandContentIn: TimeInterval = 0.26
    static let islandContentOut: TimeInterval = 0.2
    /// Non-island words fade in shortly after the circle begins widening.
    static let circleRevealDelay: TimeInterval = 0.06

    internal var panelForTesting: NSPanel? { primaryPresenter?.panel }
    internal var visiblePanelsForTesting: [NSPanel] {
        presenters.compactMap(\.panel).filter(\.isVisible)
    }
    internal var currentContentForTesting: HUDToastContent? { primaryPresenter?.model.content }
    internal func setIslandExpandedForTesting(_ expanded: Bool) {
        for presenter in presenters where presenter.panel?.isVisible == true {
            setIslandExpanded(expanded, for: presenter)
        }
    }

    private static var animates: Bool {
        !ToolboxMotion.isAutomatedRun && !PermissionsManager.isRunningInDiagnosticMode
    }

    private init() {}

    // MARK: Public API

    func show(
        title: String,
        subtitle: String? = nil,
        symbol: String? = nil,
        tone: HUDToastTone = .success,
        duration: TimeInterval? = nil,
        action: HUDToastAction? = nil
    ) {
        present(
            Self.content(title: title, subtitle: subtitle, symbol: symbol, tone: tone, action: action),
            duration: duration ?? Self.readingDuration(
                title: title, subtitle: subtitle, tone: tone, hasAction: action != nil
            )
        )
    }

    /// Shows a sample toast using the person's Settings, ignoring any Developer lab overrides.
    func showSettingsSample(
        title: String,
        symbol: String? = nil,
        tone: HUDToastTone = .success,
        duration: TimeInterval? = nil
    ) {
        let general = ConfigManager.shared.config.general
        let content = HUDToastContent(
            title: title,
            subtitle: nil,
            symbol: symbol ?? tone.defaultSymbol,
            tone: tone,
            isLoading: false,
            action: nil,
            style: general.toastStyle
        )
        present(
            content,
            duration: duration ?? Self.readingDuration(title: title, subtitle: nil, tone: tone, hasAction: false),
            placement: general.toastPlacement,
            pretendNoNotch: false
        )
    }

    /// A spinner toast for work in progress; replace it with `show` when the work ends.
    func showLoading(
        title: String,
        subtitle: String? = nil,
        tone: HUDToastTone = .info,
        maxDuration: TimeInterval = 10.0
    ) {
        present(
            Self.content(title: title, subtitle: subtitle, symbol: nil, tone: tone, isLoading: true),
            duration: maxDuration
        )
    }

    /// Static transparent canvas enclosing the island's collapsed, resting, and expanded
    /// frames plus shadow padding so animations never call `panel.setFrame`.
    static func islandCanvasFrame(
        anchor: HUDToastIslandAnchor,
        restingFrame: NSRect,
        expandedSize: CGSize?
    ) -> NSRect {
        var bounds = restingFrame
        if anchor.metrics.hasNotch { bounds = bounds.union(anchor.hiddenFrame(for: restingFrame)) }
        if let expandedSize {
            bounds = bounds.union(anchor.frame(forSize: expandedSize))
        }
        let hPad: CGFloat = 28
        let bottomPad: CGFloat = 28
        // The floating pill's canvas ends at the menu bar, so the pill slides out from behind it.
        let topPad: CGFloat = anchor.metrics.floating ? HUDToastIslandAnchor.floatingGap : 0
        let minX = max(anchor.screenFrame.minX, bounds.minX - hPad)
        let maxX = min(anchor.screenFrame.maxX, bounds.maxX + hPad)
        let minY = max(anchor.screenFrame.minY, bounds.minY - bottomPad)
        let maxY = min(anchor.screenFrame.maxY, bounds.maxY + topPad)
        return NSRect(x: minX.rounded(), y: minY.rounded(), width: (maxX - minX).rounded(), height: (maxY - minY).rounded())
    }

    /// Static transparent canvas enclosing a non-Island banner plus overshoot and shadow padding.
    static func bannerCanvasFrame(for restingFrame: NSRect, in screenFrame: CGRect) -> NSRect {
        let hPad: CGFloat = 36
        let vPad: CGFloat = 28
        let minX = max(screenFrame.minX, restingFrame.minX - hPad)
        let maxX = min(screenFrame.maxX, restingFrame.maxX + hPad)
        let minY = max(screenFrame.minY, restingFrame.minY - vPad)
        let maxY = min(screenFrame.maxY, restingFrame.maxY + vPad)
        return NSRect(x: minX.rounded(), y: minY.rounded(), width: (maxX - minX).rounded(), height: (maxY - minY).rounded())
    }

    /// Hides the toast with a smooth GPU-composited collapse (instantly in automated runs).
    func dismiss() {
        generation &+= 1
        cancelTimer()
        isHovered = false
        cancelAllExpands()
        let active = presenters.filter { $0.panel?.isVisible == true }
        guard !active.isEmpty else {
            for presenter in presenters {
                presenter.model.clear()
                presenter.isHovered = false
            }
            return
        }
        guard Self.animates else {
            active.forEach { hideNow($0) }
            return
        }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let ending = generation
        for presenter in active {
            let finish: () -> Void = { [weak self, weak presenter] in
                guard let self, let presenter, self.generation == ending else { return }
                self.hideNow(presenter)
            }
            presenter.panel?.ignoresMouseEvents = true
            presenter.isHovered = false

            if let anchor = presenter.islandAnchor {
                guard !reduceMotion else {
                    hideNow(presenter)
                    continue
                }
                // The opening played backwards, from the row or the open card.
                let expanded = presenter.model.isExpanded
                let current = expanded
                    ? presenter.expandedIslandSize.map { anchor.frame(forSize: $0) } ?? presenter.restingFrame
                    : presenter.restingFrame
                let hidden = HUDToastIslandPose.hidden(opensTo: current, anchor: anchor, expanded: expanded)
                presenter.model.applyStage(animation: HUDToastSpring.islandClose.animation) {
                    presenter.model.setContentVisible(false, fade: .easeOut(duration: Self.islandContentOut))
                    presenter.model.setIslandPose(hidden, in: presenter.stageCanvas)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + HUDToastSpring.islandCloseSettle) {
                    MainActor.assumeIsolated { finish() }
                }
                continue
            }

            if reduceMotion {
                presenter.model.setContentVisible(false, animation: ToolboxMotion.animation(ToolboxMotion.fast, reduceMotion: true))
                presenter.model.applyStage(animation: .easeIn(duration: ToolboxMotion.fast)) {
                    presenter.model.setStageGeometry(
                        size: presenter.restingFrame.size,
                        offsetX: presenter.restingFrame.midX - presenter.stageCanvas.midX,
                        offsetY: presenter.stageCanvas.midY - presenter.restingFrame.midY,
                        scale: 1,
                        opacity: 0
                    )
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + ToolboxMotion.fast) {
                    MainActor.assumeIsolated { finish() }
                }
                continue
            }

            let canvas = presenter.stageCanvas
            let rest = presenter.restingFrame
            let circle = Self.circleFrame(for: rest)
            let restOffsetX = rest.midX - canvas.midX
            let restOffsetY = canvas.midY - rest.midY
            let driftY: CGFloat = presenter.placement.entersFromBelow ? 8 : -8
            presenter.model.setContentVisible(false, animation: .easeOut(duration: 0.12))
            presenter.model.applyStage(animation: .spring(response: 0.32, dampingFraction: 0.92)) {
                presenter.model.setStageGeometry(
                    size: circle.size,
                    offsetX: restOffsetX,
                    offsetY: restOffsetY,
                    scale: 1,
                    opacity: 1
                )
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.19) { [weak self, weak presenter] in
                MainActor.assumeIsolated {
                    guard let self, let presenter, self.generation == ending else { return }
                    presenter.model.applyStage(animation: .easeIn(duration: 0.15)) {
                        presenter.model.setStageGeometry(
                            size: circle.size,
                            offsetX: restOffsetX,
                            offsetY: restOffsetY + driftY,
                            scale: 0.45,
                            opacity: 0
                        )
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) {
                MainActor.assumeIsolated { finish() }
            }
        }
    }

    /// The island on a screen without a notch becomes Glass when Settings says so.
    static func resolvedStyle(
        _ style: HUDToastStyle,
        anchor: HUDToastIslandAnchor?,
        fallback: HUDToastIslandFallback
    ) -> HUDToastStyle {
        guard style == .island, let anchor, !anchor.metrics.hasNotch, fallback == .glass else { return style }
        return .glass
    }

    /// Other apps' floating windows, in AppKit coordinates: what the island might open over.
    static func otherAppsFloatingWindows() -> [CGRect] {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return [] }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return SystemSettingsWindowLocator.liveWindows()
            .filter { $0.ownerPID != ownPID && $0.layer > 0 }
            .map { SystemSettingsWindowLocator.appKitFrame(fromCG: $0.bounds, primaryScreenHeight: primaryHeight) }
    }

    /// The largest circle a non-Island toast opens from or closes back into.
    static let maxCircleSide: CGFloat = 52

    /// A compact circle at the toast's top centre: where it opens from and closes back into.
    /// Pills use their full height; taller cards cap at `maxCircleSide` so the circle stays nimble.
    static func circleFrame(for frame: NSRect) -> NSRect {
        let side = min(frame.height, frame.width, maxCircleSide)
        return NSRect(
            x: (frame.midX - side / 2).rounded(),
            y: (frame.maxY - side).rounded(),
            width: side,
            height: side
        )
    }

    /// A slightly smaller dot centred inside `circle`, used for the appear and disappear beat.
    static func circleDotFrame(for circle: NSRect) -> NSRect {
        let side = max(16, (min(circle.width, circle.height) * 0.72).rounded())
        return NSRect(
            x: (circle.midX - side / 2).rounded(),
            y: (circle.midY - side / 2).rounded(),
            width: side,
            height: side
        )
    }

    /// Measures the resting island's left wing including the outer concave ear.
    static func measureIslandLeftWingWidth(_ content: HUDToastContent) -> CGFloat {
        let hosting = NSHostingView(
            rootView: HUDToastIslandBody.leadingWingView(content: content).toolboxDarkAppearance()
        )
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.layoutSubtreeIfNeeded()
        return ceil(hosting.fittingSize.width) + HUDToastIslandMetrics.ear
    }

    // MARK: Building and measuring

    static func content(
        title: String,
        subtitle: String? = nil,
        symbol: String? = nil,
        tone: HUDToastTone = .success,
        isLoading: Bool = false,
        action: HUDToastAction? = nil,
        style: HUDToastStyle? = nil
    ) -> HUDToastContent {
        HUDToastContent(
            title: title,
            subtitle: subtitle,
            symbol: symbol ?? tone.defaultSymbol,
            tone: tone,
            isLoading: isLoading,
            action: action,
            style: style ?? HUDToastLab.shared.effectiveStyle
        )
    }

    /// The toast as it looks once settled, for snapshots and tests.
    static func makeToastView(
        title: String,
        subtitle: String? = nil,
        symbol: String? = nil,
        tone: HUDToastTone = .success,
        fixedWidth: CGFloat? = nil,
        isLoading: Bool = false,
        action: HUDToastAction? = nil,
        style: HUDToastStyle? = nil
    ) -> some View {
        HUDToastStandalone(
            content: content(
                title: title, subtitle: subtitle, symbol: symbol, tone: tone, isLoading: isLoading, action: action,
                style: style
            ),
            fixedWidth: fixedWidth
        )
        .toolboxDarkAppearance()
    }

    static func measuredSize(
        title: String,
        subtitle: String? = nil,
        symbol: String? = nil,
        tone: HUDToastTone = .success,
        action: HUDToastAction? = nil,
        style: HUDToastStyle? = nil
    ) -> NSSize {
        measure(
            content(title: title, subtitle: subtitle, symbol: symbol, tone: tone, action: action, style: style),
            fixedWidth: nil
        )
    }

    private static func measure(_ content: HUDToastContent, fixedWidth: CGFloat?, expandedIsland: Bool = false) -> NSSize {
        let hosting = NSHostingView(
            rootView: HUDToastStandalone(content: content, fixedWidth: fixedWidth, expandedIsland: expandedIsland)
                .toolboxDarkAppearance()
        )
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        let minimum = content.layout == .card || content.style == .island ? 0 : (fixedWidth ?? minWidth)
        return NSSize(width: ceil(max(minimum, fitting.width)), height: ceil(fitting.height))
    }

    // MARK: Presenting

    private func present(
        _ incoming: HUDToastContent,
        duration: TimeInterval,
        placement explicitPlacement: HUDToastPlacement? = nil,
        pretendNoNotch explicitPretendNoNotch: Bool? = nil
    ) {
        generation &+= 1
        cancelTimer()
        cancelAllExpands()
        isHovered = false
        for presenter in presenters { presenter.isHovered = false }

        let placement = explicitPlacement ?? HUDToastLab.shared.effectivePlacement
        let pretendNoNotch = explicitPretendNoNotch ?? HUDToastLab.shared.pretendNoNotch
        let screens = Self.targetScreens()
        let targets = screens.map { screen in
            (screen: screen, presenter: presenter(for: screen), layout: Self.layout(
                incoming, for: screen, placement: placement, pretendNoNotch: pretendNoNotch
            ))
        }
        primaryPresenter = targets.first?.presenter
        let targetIDs = Set(targets.map { ObjectIdentifier($0.presenter) })
        for presenter in presenters where !targetIDs.contains(ObjectIdentifier(presenter)) {
            cancelExpand(presenter)
            if presenter.panel?.isVisible == true {
                hideNow(presenter)
            } else {
                presenter.model.clear()
            }
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let needsOccupants = Self.animates && !reduceMotion && targets.contains { $0.layout.anchor != nil }
        let floatingWindows = needsOccupants ? Self.otherAppsFloatingWindows() : []
        let showing = generation

        // Prepare and order all display panels synchronously before dispatching animations
        // so mirrored multi-display toasts launch on the exact same frame.
        var launchActions: [() -> Void] = []
        var announced: HUDToastContent?

        for target in targets {
            let screen = target.screen
            let presenter = target.presenter
            let content = target.layout.content
            let frame = target.layout.frame
            let anchor = target.layout.anchor
            let expandedSize = target.layout.expandedIslandSize
            let panel = ensurePanel(for: presenter)
            presenter.islandAnchor = anchor
            presenter.islandLeftWingWidth = target.layout.leftWingWidth
            presenter.expandedIslandSize = expandedSize
            presenter.restingFrame = frame
            presenter.placement = placement
            let wasVisible = panel.isVisible
            panel.ignoresMouseEvents = !Self.takesMouse(content)
            // Replacing a toast that's still up: its words fade first, then swap (below).
            let fadesOldWords = wasVisible && Self.animates && !reduceMotion
                && presenter.model.content?.style == content.style
            if !fadesOldWords { presenter.model.present(content) }

            if !Self.animates {
                presenter.frameAnimator?.stop()
                presenter.canvasFrame = frame
                presenter.stageCanvas = frame
                presenter.model.setContentVisible(true, animation: nil)
                presenter.model.applyStage(animation: nil) {
                    presenter.model.setIslandPose(.open(frame, anchor: anchor), in: frame)
                }
                panel.setFrame(frame, display: true)
                panel.alphaValue = 1
                panel.orderFrontRegardless()
            } else if wasVisible {
                let desiredCanvas = anchor.map {
                    Self.islandCanvasFrame(anchor: $0, restingFrame: frame, expandedSize: expandedSize)
                } ?? Self.bannerCanvasFrame(for: frame, in: screen.frame)
                let canvas = presenter.canvasFrame.contains(desiredCanvas) ? presenter.canvasFrame : desiredCanvas
                if canvas != presenter.canvasFrame {
                    presenter.canvasFrame = canvas
                    panel.setFrame(canvas, display: false)
                    let stage = presenter.stageCanvas
                    presenter.model.setCanvasShift(CGSize(
                        width: stage.midX - canvas.midX,
                        height: anchor != nil ? canvas.maxY - stage.maxY : canvas.midY - stage.midY
                    ))
                }
                let stage = presenter.stageCanvas
                panel.alphaValue = 1
                if !fadesOldWords { presenter.model.setContentVisible(true, animation: nil) }
                launchActions.append { [weak self, weak presenter] in
                    guard let self, let presenter, self.generation == showing else { return }
                    let spring = Animation.spring(response: 0.44, dampingFraction: 0.86)
                    presenter.model.applyStage(animation: reduceMotion ? nil : spring) {
                        if fadesOldWords {
                            presenter.model.setContentVisible(false, fade: .easeOut(duration: HUDToastStage.replaceGap))
                        }
                        if anchor != nil {
                            presenter.model.setIslandPose(.open(frame, anchor: anchor), in: stage)
                        } else {
                            presenter.model.setStageGeometry(
                                size: frame.size,
                                offsetX: frame.midX - stage.midX,
                                offsetY: stage.midY - frame.midY
                            )
                        }
                    }
                    guard fadesOldWords else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + HUDToastStage.replaceGap) { [weak self, weak presenter] in
                        MainActor.assumeIsolated {
                            guard let self, let presenter, self.generation == showing else { return }
                            presenter.model.present(content)
                            // One turn later, so the new words start hidden rather than fully drawn.
                            DispatchQueue.main.async { [weak self, weak presenter] in
                                MainActor.assumeIsolated {
                                    guard let self, let presenter, self.generation == showing else { return }
                                    presenter.model.setContentVisible(
                                        true, animation: .easeOut(duration: Self.islandContentIn)
                                    )
                                }
                            }
                        }
                    }
                }
            } else if let anchor {
                let canvas = Self.islandCanvasFrame(anchor: anchor, restingFrame: frame, expandedSize: expandedSize)
                presenter.canvasFrame = canvas
                presenter.stageCanvas = canvas
                panel.alphaValue = 1
                let open = HUDToastIslandPose.open(frame, anchor: anchor)
                if reduceMotion {
                    presenter.model.setContentVisible(true, animation: nil)
                    presenter.model.setIslandPose(open, in: canvas)
                    showIslandPanel(presenter, at: canvas)
                } else {
                    let hidden = HUDToastIslandPose.hidden(
                        opensTo: frame, anchor: anchor, covering: anchor.occupants(in: floatingWindows)
                    )
                    presenter.model.setContentVisible(false, animation: nil)
                    presenter.model.setIslandPose(hidden, in: canvas)
                    showIslandPanel(presenter, at: canvas)
                    launchActions.append { [weak self, weak presenter] in
                        guard let self, let presenter, self.generation == showing else { return }
                        presenter.model.applyStage(animation: HUDToastSpring.islandOpen.animation) {
                            presenter.model.setContentVisible(true, fade: .easeOut(duration: Self.islandContentIn))
                            presenter.model.setIslandPose(open, in: canvas)
                        }
                    }
                }
            } else {
                let canvas = Self.bannerCanvasFrame(for: frame, in: screen.frame)
                presenter.canvasFrame = canvas
                presenter.stageCanvas = canvas
                let restOffsetX = frame.midX - canvas.midX
                let restOffsetY = canvas.midY - frame.midY
                panel.alphaValue = 1
                if reduceMotion {
                    presenter.model.setContentVisible(true, animation: nil)
                    presenter.model.applyStage(animation: nil) {
                        presenter.model.setStageGeometry(
                            size: frame.size,
                            offsetX: restOffsetX,
                            offsetY: restOffsetY,
                            scale: 1,
                            opacity: 0
                        )
                    }
                    showIslandPanel(presenter, at: canvas)
                    launchActions.append { [weak self, weak presenter] in
                        guard let self, let presenter, self.generation == showing else { return }
                        presenter.model.applyStage(animation: .easeOut(duration: ToolboxMotion.fast)) {
                            presenter.model.setStageGeometry(
                                size: frame.size,
                                offsetX: restOffsetX,
                                offsetY: restOffsetY,
                                scale: 1,
                                opacity: 1
                            )
                        }
                    }
                } else {
                    let circle = Self.circleFrame(for: frame)
                    let driftY: CGFloat = placement.entersFromBelow ? 10 : -10
                    presenter.model.setContentVisible(false, animation: nil)
                    presenter.model.applyStage(animation: nil) {
                        presenter.model.setStageGeometry(
                            size: circle.size,
                            offsetX: restOffsetX,
                            offsetY: restOffsetY + driftY,
                            scale: 0.45,
                            opacity: 0
                        )
                    }
                    showIslandPanel(presenter, at: canvas)
                    launchActions.append { [weak self, weak presenter] in
                        guard let self, let presenter, self.generation == showing else { return }
                        // Overlapping beat 1 (circle bloom) -> beat 2 (horizontal expansion) carries
                        // momentum seamlessly so entrance reads as one fluid motion.
                        presenter.model.applyStage(animation: .spring(response: 0.26, dampingFraction: 0.78)) {
                            presenter.model.setStageGeometry(
                                size: circle.size,
                                offsetX: restOffsetX,
                                offsetY: restOffsetY,
                                scale: 1,
                                opacity: 1
                            )
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { [weak self, weak presenter] in
                            MainActor.assumeIsolated {
                                guard let self, let presenter, self.generation == showing else { return }
                                presenter.model.applyStage(animation: .spring(response: 0.44, dampingFraction: 0.78)) {
                                    presenter.model.setStageGeometry(
                                        size: frame.size,
                                        offsetX: restOffsetX,
                                        offsetY: restOffsetY,
                                        scale: 1,
                                        opacity: 1
                                    )
                                }
                            }
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.17) { [weak self, weak presenter] in
                            MainActor.assumeIsolated {
                                guard let self, let presenter, self.generation == showing else { return }
                                presenter.model.setContentVisible(true, animation: .easeOut(duration: 0.22))
                            }
                        }
                    }
                }
            }
            if announced == nil { announced = content }
        }

        if !launchActions.isEmpty {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    for action in launchActions { action() }
                }
            }
        }
        if let announced { announce(announced) }
        scheduleDismiss(after: duration)
    }

    /// The screens a toast goes to: the one you're working on, or every connected screen
    /// when Settings asks. The working screen comes first.
    static func targetScreenOrder<Screen: Equatable>(
        active: Screen?,
        screens: [Screen],
        allDisplays: Bool
    ) -> [Screen] {
        if allDisplays {
            guard let active else { return screens }
            return [active] + screens.filter { $0 != active }
        }
        if let active { return [active] }
        return Array(screens.prefix(1))
    }

    private static func targetScreens() -> [NSScreen] {
        let active = liveScreen()
        let screens = active == nil ? [] : NSScreen.screens
        return targetScreenOrder(
            active: active,
            screens: screens,
            allDisplays: ConfigManager.shared.config.general.toastAllDisplays
        )
    }

    /// One screen's copy of the toast: its style falls back per screen, its island wraps that
    /// screen's notch (if any), and its frame sits within that screen's visible area.
    private static func layout(
        _ incoming: HUDToastContent,
        for screen: NSScreen,
        placement: HUDToastPlacement,
        pretendNoNotch: Bool
    ) -> (
        content: HUDToastContent,
        frame: NSRect,
        anchor: HUDToastIslandAnchor?,
        leftWingWidth: CGFloat?,
        expandedIslandSize: CGSize?
    ) {
        var content = incoming
        var anchor: HUDToastIslandAnchor?
        if content.style == .island {
            let fallback = HUDToastLab.shared.effectiveIslandFallback
            anchor = HUDToastIslandAnchor.make(
                for: screen,
                withoutNotch: fallback,
                pretendNoNotch: pretendNoNotch
            )
            content.style = resolvedStyle(.island, anchor: anchor, fallback: fallback)
        }
        if content.style == .island, let anchor {
            content.island = anchor.metrics
            content.size = measure(content, fixedWidth: nil)
            let leftWingWidth: CGFloat? = anchor.metrics.hasNotch ? measureIslandLeftWingWidth(content) : nil
            let expanded = HUDToastIslandBody.canExpand(content)
                ? measure(content, fixedWidth: nil, expandedIsland: true)
                : nil
            return (content, anchor.frame(forSize: content.size, leftWingWidth: leftWingWidth), anchor, leftWingWidth, expanded)
        }
        if content.style == .island {
            content.island = .noNotch
            content.size = measure(content, fixedWidth: nil)
            let expanded = HUDToastIslandBody.canExpand(content)
                ? measure(content, fixedWidth: nil, expandedIsland: true)
                : nil
            return (content, NSRect(origin: .zero, size: content.size), nil, nil, expanded)
        }
        var size = measure(content, fixedWidth: nil)
        var frame = placement.frame(forSize: size, inVisibleFrame: screen.visibleFrame)
        if frame.width < size.width {
            // Narrow screen: re-measure at the clamped width (a card grows taller).
            size = measure(content, fixedWidth: frame.width)
            frame = placement.frame(forSize: size, inVisibleFrame: screen.visibleFrame)
        }
        content.size = frame.size
        return (content, frame, nil, nil, nil)
    }

    private static func screenKey(for screen: NSScreen) -> String {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return number.map { "display-\($0.uint32Value)" } ?? "frame-\(screen.frame)"
    }

    private func presenter(for screen: NSScreen) -> HUDToastPresenter {
        let key = Self.screenKey(for: screen)
        if let existing = presenters.first(where: { $0.screenKey == key }) { return existing }
        let presenter = HUDToastPresenter(screenKey: key)
        presenter.model.onAction = { [weak self] in self?.runAction() }
        presenter.model.onClose = { [weak self] in self?.dismiss() }
        presenter.model.onHoverChanged = { [weak self, weak presenter] hovering in
            guard let self, let presenter else { return }
            self.hoverChanged(presenter, hovering: hovering)
        }
        presenters.append(presenter)
        return presenter
    }

    /// Draws the island at `frame` before ordering the panel in, so its very first
    /// composited frame is the black shape rather than a transparent backing store.
    private func showIslandPanel(_ presenter: HUDToastPresenter, at frame: NSRect) {
        guard let panel = presenter.panel else { return }
        panel.setFrame(frame, display: false)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.contentView?.displayIfNeeded()
        panel.orderFrontRegardless()
    }

    /// The island panel's size for its expanded card or resting row.
    static func islandTargetSize(
        for content: HUDToastContent,
        expanded: Bool,
        cachedExpandedSize: CGSize?
    ) -> CGSize {
        if expanded {
            return cachedExpandedSize ?? measure(content, fixedWidth: nil, expandedIsland: true)
        }
        return content.size != .zero ? content.size : measure(content, fixedWidth: nil, expandedIsland: false)
    }

    /// Opens the island's hover card, or closes it back to the row in one unified spring.
    private func setIslandExpanded(_ expanded: Bool, for presenter: HUDToastPresenter) {
        guard let panel = presenter.panel, panel.isVisible, let anchor = presenter.islandAnchor,
              let content = presenter.model.content,
              HUDToastIslandBody.canExpand(content), presenter.model.isExpanded != expanded else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let size = Self.islandTargetSize(
            for: content,
            expanded: expanded,
            cachedExpandedSize: presenter.expandedIslandSize
        )
        let target = anchor.frame(forSize: size, leftWingWidth: expanded ? nil : presenter.islandLeftWingWidth)
        let pose = HUDToastIslandPose.open(target, anchor: anchor, expanded: expanded)
        guard Self.animates else {
            presenter.canvasFrame = target
            presenter.stageCanvas = target
            panel.setFrame(target, display: true)
            presenter.model.applyStage(animation: nil) {
                presenter.model.setExpanded(expanded, animation: nil)
                presenter.model.setIslandPose(pose, in: target)
            }
            return
        }
        let spring = expanded ? HUDToastSpring.expand : HUDToastSpring.collapse
        let animation: Animation? = reduceMotion
            ? nil
            : .spring(response: spring.response, dampingFraction: spring.dampingFraction)
        presenter.model.applyStage(animation: animation) {
            presenter.model.setExpanded(expanded, animation: nil)
            presenter.model.setIslandPose(pose, in: presenter.stageCanvas)
        }
    }

    private func cancelExpand(_ presenter: HUDToastPresenter) {
        presenter.expandTask?.cancel()
        presenter.expandTask = nil
    }

    private func cancelAllExpands() {
        for presenter in presenters { cancelExpand(presenter) }
    }

    /// Cards take clicks; so does an island with more to show (hover opens it).
    static func takesMouse(_ content: HUDToastContent) -> Bool {
        content.action != nil || (content.style == .island && HUDToastIslandBody.canExpand(content))
    }

    private func hideNow(_ presenter: HUDToastPresenter) {
        cancelExpand(presenter)
        presenter.frameAnimator?.stop()
        presenter.panel?.orderOut(nil)
        presenter.panel?.alphaValue = 1
        presenter.panel?.ignoresMouseEvents = true
        presenter.islandAnchor = nil
        presenter.islandLeftWingWidth = nil
        presenter.expandedIslandSize = nil
        presenter.canvasFrame = .zero
        presenter.stageCanvas = .zero
        presenter.restingFrame = .zero
        presenter.isHovered = false
        presenter.model.clear()
    }

    private func ensurePanel(for presenter: HUDToastPresenter) -> PointerCursorNSPanel {
        if let panel = presenter.panel { return panel }
        let hosting = PointerCursorHostingView(rootView: HUDToastStage(model: presenter.model).toolboxDarkAppearance())
        // The controller sizes the panel; the content must not resize it mid-animation.
        hosting.sizingOptions = []
        let panel = PointerCursorNSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.minWidth, height: Self.fixedHeight),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.title = "Toolbox notification"
        ToolboxTheme.applyDarkAppearance(to: panel)
        panel.contentView = hosting
        presenter.frameAnimator = HUDToastFrameAnimator(window: panel)
        presenter.panel = panel
        return panel
    }

    // MARK: Timing, hover and actions

    private func scheduleDismiss(after duration: TimeInterval) {
        cancelTimer()
        let delay = max(0.05, duration)
        dismissDeadline = Date().addingTimeInterval(delay)
        let scheduled = generation
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == scheduled, !self.isHovered else { return }
                self.dismiss()
            }
        }
        dismissTask = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelTimer() {
        dismissTask?.cancel()
        dismissTask = nil
    }

    /// Cards pause while the pointer is on them, then stay at least `hoverGrace` after it leaves.
    private func hoverChanged(_ presenter: HUDToastPresenter, hovering: Bool) {
        guard let content = presenter.model.content, Self.takesMouse(content),
              presenter.panel?.isVisible == true else { return }
        presenter.isHovered = hovering
        isHovered = presenters.contains { $0.isHovered }
        if content.style == .island {
            cancelExpand(presenter)
            if hovering {
                let work = DispatchWorkItem { [weak self, weak presenter] in
                    MainActor.assumeIsolated {
                        guard let self, let presenter, presenter.isHovered else { return }
                        self.setIslandExpanded(true, for: presenter)
                    }
                }
                presenter.expandTask = work
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.hoverIntentDelay, execute: work)
            } else {
                let work = DispatchWorkItem { [weak self, weak presenter] in
                    MainActor.assumeIsolated {
                        guard let self, let presenter, !presenter.isHovered else { return }
                        self.setIslandExpanded(false, for: presenter)
                    }
                }
                presenter.expandTask = work
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.hoverExitDelay, execute: work)
            }
        }
        if hovering {
            cancelTimer()
        } else {
            let remaining = dismissDeadline.map { $0.timeIntervalSinceNow } ?? 0
            scheduleDismiss(after: max(remaining, Self.hoverGrace))
        }
    }

    private func runAction() {
        guard let action = primaryPresenter?.model.content?.action else { return }
        dismiss()
        action.perform()
    }

    /// Toasts sit in a panel VoiceOver doesn't visit, so read them out.
    private func announce(_ content: HUDToastContent) {
        guard Self.animates, !content.announcement.isEmpty else { return }
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: content.announcement,
                .priority: (content.tone.needsAttention ? NSAccessibilityPriorityLevel.high : .medium).rawValue
            ]
        )
    }
}
