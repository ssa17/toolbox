import AppKit
import CoreGraphics

/// Keeps an open Dashboard where it sits in the window stack whenever Toolbox activates for some
/// other window (Image Studio, the Screenshot Editor, the update dialog, ...).
///
/// macOS raises an app's windows when it activates, and since macOS 14 that activation lands
/// asynchronously, after the caller has returned. With several displays it also raises the app's
/// window on the other display, so a Dashboard parked behind other apps on an extended display
/// jumped forward whenever Image Studio opened. Per-window `orderBack` calls ran too early to stop
/// that, so the rule lives here, in one place: the Dashboard comes forward only when it is the
/// window being focused (an explicit open, Cmd-Tab or the Dock back to it, or a click on it).
///
/// The same rule covers closing: when a tool window goes away while Toolbox is active, AppKit
/// promotes the Dashboard to key and raises it. Tool windows record a `FocusOrigin` when they open
/// and call `handOffFocus(hiding:origin:)` right before they hide, which keeps the Dashboard out of
/// the way and sends focus back where the user came from.
///
/// Popovers that take the keyboard without activating Toolbox (Clipboard, Port Killer) are covered
/// separately: AppKit makes the Dashboard the main window behind them but posts no activation
/// notification, so they open and close inside `keepDashboardInPlace(during:)`.
///
/// Hiding Toolbox (Cmd-H, or a Dock click with Dock Click to Minimize) puts the Dashboard away for
/// real. macOS restores every window it hid as soon as anything unhides the app, so a shortcut that
/// opened Image Studio or a popover used to bring the Dashboard back too. Put away, it returns only
/// when the user asks for it: the Dock, the menu bar, or switching to the hidden app.
@MainActor
final class DashboardStackGuard {
    /// Where the user was when a tool window opened.
    struct FocusOrigin: Equatable {
        /// The Dashboard was the focused window, so closing the tool goes back to it.
        var fromDashboard: Bool
        /// The app outside Toolbox the user was in; `nil` when they came from a Toolbox window.
        var returnApp: NSRunningApplication?

        static let dashboard = FocusOrigin(fromDashboard: true, returnApp: nil)
    }

    /// What to do with focus when a tool window hides.
    enum HandOff: Equatable {
        /// Leave it to AppKit: the user is (or was) in the Dashboard, or the window isn't focused.
        case none
        /// Another Toolbox tool window takes focus; the Dashboard is kept out of the way.
        case stayInToolbox
        /// Give focus back to this app.
        case returnTo(pid: pid_t)
        /// Nowhere known to return to: let macOS pick the next app.
        case deactivate
    }

    enum StackPosition: Equatable {
        /// Minimized, closed, or on another Space: nothing to protect.
        case offScreen
        /// No other app's window was above it.
        case top
        /// Directly below this window of another app.
        case below(windowNumber: Int)
    }

    /// A second restore pass in case the window server applies the raise after `didBecomeActive`.
    static let settlePassDelay: TimeInterval = 0.25
    /// Fallback for lifting a focus-promotion suspension if Toolbox never resigns active.
    static let focusPromotionSuspensionTimeout: TimeInterval = 1.0

    private weak var window: NSWindow?
    private var snapshot: StackPosition?
    private var generation = 0
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var suspensionGeneration = 0
    private var isHandOffSuspended = false
    private var holds: Set<UUID> = []
    /// `show()` was called while Toolbox was inactive: the activation it starts must not be undone.
    /// Expires so a show whose activation never arrives can't swallow a later, unrelated one.
    private var explicitShowPendingUntil: Date?
    static let explicitShowActivationWindow: TimeInterval = 1.0
    private var wasPutAway = false
    private var unhidAt: Date?
    /// Unhiding and activating arrive separately, in either order, when the user switches to Toolbox.
    static let unhideActivationWindow: TimeInterval = 1.0
    /// The last normal (non-panel) window that was key, to tell whose a modal panel is.
    private weak var lastKeyWindow: NSWindow?
    /// The last app the user activated outside Toolbox, for tool windows opened from another Toolbox window.
    private(set) var lastOutsideApp: NSRunningApplication?
    private static var ownPID: pid_t { ProcessInfo.processInfo.processIdentifier }

    func install(for window: NSWindow) {
        self.window = window
        guard observers.isEmpty, !PermissionsManager.isRunningInDiagnosticMode else { return }
        let center = NotificationCenter.default
        // Handlers must run synchronously: the snapshot has to be taken before AppKit raises windows.
        observers.append(center.addObserver(forName: NSApplication.willBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appWillBecomeActive() }
        })
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appDidBecomeActive() }
        })
        observers.append(center.addObserver(forName: NSApplication.willHideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.putAway() }
        })
        observers.append(center.addObserver(forName: NSApplication.didUnhideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.unhidAt = Date()
                if NSApp.isActive { self?.bringBackIfSwitchedTo() }
            }
        })
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
            // Delivered on the main queue, so handing the window to the main actor is safe.
            nonisolated(unsafe) let object = note.object
            MainActor.assumeIsolated {
                guard let key = object as? NSWindow, !(key is NSPanel) else { return }
                self?.lastKeyWindow = key
            }
        })
        observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.liftFocusPromotionSuspension() }
        })
        workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let app, app.processIdentifier != Self.ownPID else { return }
                self?.lastOutsideApp = app
            }
        })
    }

    /// Called by `MainWindowController.show(...)`: an explicit open always wins.
    func noteExplicitShow() {
        generation &+= 1
        snapshot = nil
        wasPutAway = false
        // The activation may land after this call; don't snapshot (and later undo) it.
        explicitShowPendingUntil = NSApp.isActive ? nil : Date().addingTimeInterval(Self.explicitShowActivationWindow)
        holds.removeAll()
        liftFocusPromotionSuspension()
    }

    /// A deliberate click on the Dashboard always lets it take focus, even mid hand-off.
    func noteDeliberateClick() {
        // Also cancel a pending settle pass so it can't push the Dashboard back after the click.
        generation &+= 1
        snapshot = nil
        holds.removeAll()
        liftFocusPromotionSuspension()
    }

    // MARK: - Hiding Toolbox

    /// The Dashboard was open when Toolbox hid and hasn't been asked for since.
    var isPutAway: Bool { wasPutAway && window?.isVisible == false }

    private func putAway() {
        guard let window, window.isVisible, !window.isMiniaturized,
              // A sheet or a full-screen Space would be orphaned; those hide with the app instead.
              window.attachedSheet == nil, !window.styleMask.contains(.fullScreen) else { return }
        wasPutAway = true
        window.orderOut(nil)
    }

    /// The user asked for Toolbox itself (a Dock click, Cmd-Tab): put the Dashboard back where it was.
    func bringBackIfPutAway() {
        guard isPutAway, let window else { return }
        noteExplicitShow()
        window.makeKeyAndOrderFront(nil)
    }

    private func bringBackIfSwitchedTo() {
        let justUnhid = NSApp.isHidden
            || (unhidAt.map { Date().timeIntervalSince($0) <= Self.unhideActivationWindow } ?? false)
        guard Self.isSwitchToToolbox(
            justUnhid: justUnhid,
            hasOtherWindow: frontmostToolWindow() != nil || NSApp.keyWindow != nil || NSApp.modalWindow != nil,
            runningPanelForAnotherApp: !holds.isEmpty
        ) else { return }
        bringBackIfPutAway()
    }

    // MARK: - Popovers

    /// Runs `change` (a non-activating key popover opening or closing) and puts the Dashboard back
    /// where it was, right away and once more after the window server settles. Does nothing extra
    /// when the user is in Toolbox itself, where going back to the Dashboard is right.
    func keepDashboardInPlace(during change: () -> Void) {
        guard !PermissionsManager.isRunningInDiagnosticMode,
              let window,
              Self.shouldKeepInPlace(
                  dashboardVisible: window.isVisible && !window.isMiniaturized,
                  frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                  ownPID: Self.ownPID
              ) else {
            change()
            return
        }
        generation &+= 1
        let pass = generation
        // A restore still pending (a quick open and close) knows the original position; the live
        // one may already be the raised one.
        let position = snapshot ?? Self.stackPosition(of: window.windowNumber, ownerPID: Self.ownPID, in: Self.liveWindowList())
        snapshot = position

        // Closing the key popover lets AppKit pick a new key window, which happens inside `change`.
        let hold = holdFocusPromotion()
        change()
        releaseFocusPromotionHold(hold)

        restoreIfNeeded(position, afterPopover: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settlePassDelay) { [weak self] in
            guard let self, self.generation == pass else { return }
            self.restoreIfNeeded(position, afterPopover: true)
            self.snapshot = nil
        }
    }

    // MARK: - Tool window focus hand-off

    /// Call when a tool window opens (before Toolbox activates for it) and keep the result.
    func captureFocusOrigin() -> FocusOrigin {
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != Self.ownPID {
            return FocusOrigin(fromDashboard: false, returnApp: front)
        }
        let dashboardFocused = window.map { NSApp.isActive && Self.isFocused($0, keyWindow: NSApp.keyWindow) } ?? false
        return FocusOrigin(fromDashboard: dashboardFocused, returnApp: nil)
    }

    /// Call right before a tool window hides or closes (or, with `nil`, right after a system panel
    /// it ran has closed). Keeps AppKit from promoting and raising the Dashboard in its place and
    /// sends focus back to where the user came from.
    func handOffFocus(hiding toolWindow: NSWindow?, origin: FocusOrigin) {
        guard !PermissionsManager.isRunningInDiagnosticMode else { return }
        let dashboard = window
        let decision = Self.handOffDecision(
            appIsActive: NSApp.isActive,
            fromDashboard: origin.fromDashboard,
            dashboardFocused: dashboard.map { Self.isFocused($0, keyWindow: NSApp.keyWindow) } ?? false,
            toolWindowIsKey: toolWindow.map { NSApp.keyWindow === $0 } ?? true,
            returnAppPID: Self.livePID(of: origin.returnApp),
            otherToolWindowVisible: NSApp.windows.contains { Self.isToolWindow($0, excluding: toolWindow, dashboard: dashboard) },
            lastOutsidePID: Self.livePID(of: lastOutsideApp)
        )
        switch decision {
        case .none:
            return
        case .stayInToolbox:
            suspendFocusPromotion()
        case .returnTo(let pid):
            suspendFocusPromotion()
            if let app = NSRunningApplication(processIdentifier: pid) {
                NSApp.yieldActivation(to: app)
                app.activate()
            }
        case .deactivate:
            suspendFocusPromotion()
            NSApp.deactivate()
        }
    }

    /// While a system panel opened for another app is up (a save panel), the Dashboard can't be
    /// promoted when it closes, because that close happens inside AppKit. Release with
    /// `releaseFocusPromotionHold(_:)` once the panel's completion has run.
    func holdFocusPromotion() -> UUID {
        let id = UUID()
        holds.insert(id)
        syncFocusPromotionRefusal()
        return id
    }

    func releaseFocusPromotionHold(_ id: UUID) {
        holds.remove(id)
        syncFocusPromotionRefusal()
    }

    /// Until Toolbox resigns active (or a moment passes), the Dashboard can't be promoted to key,
    /// so AppKit leaves it where it is instead of raising it in a closing window's place.
    func suspendFocusPromotion() {
        guard let window, window.isVisible else { return }
        isHandOffSuspended = true
        syncFocusPromotionRefusal()
        suspensionGeneration &+= 1
        let pass = suspensionGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.focusPromotionSuspensionTimeout) { [weak self] in
            guard let self, self.suspensionGeneration == pass else { return }
            self.liftFocusPromotionSuspension()
        }
    }

    private func liftFocusPromotionSuspension() {
        suspensionGeneration &+= 1
        isHandOffSuspended = false
        syncFocusPromotionRefusal()
    }

    private func syncFocusPromotionRefusal() {
        (window as? ToolboxWindow)?.refusesFocusPromotion = isHandOffSuspended || !holds.isEmpty
    }

    /// The frontmost open tool window (Image Studio, a Screenshot Editor, ...), if any.
    func frontmostToolWindow() -> NSWindow? {
        NSApp.orderedWindows.first { Self.isToolWindow($0, excluding: nil, dashboard: window) }
    }

    private static func livePID(of app: NSRunningApplication?) -> pid_t? {
        guard let app, !app.isTerminated, app.processIdentifier != ownPID else { return nil }
        return app.processIdentifier
    }

    /// A Toolbox tool window (Image Studio, a Screenshot Editor, the update dialog) on screen (this
    /// Space, or visible on another display) that AppKit can hand focus to instead of the Dashboard.
    /// Panels, HUDs, sheets and windows on hidden Spaces don't count. The one shared definition.
    static func isToolWindow(_ candidate: NSWindow, excluding toolWindow: NSWindow? = nil, dashboard: NSWindow?) -> Bool {
        candidate !== toolWindow
            && candidate !== dashboard
            && !(candidate is NSPanel)
            && candidate.sheetParent == nil
            && candidate.isVisible
            && !candidate.isMiniaturized
            // On this Space, or visible on another display's current Space ("Displays have
            // separate Spaces"), in case AppKit reports only the main display's Space as active.
            && (candidate.isOnActiveSpace || candidate.occlusionState.contains(.visible))
            && candidate.styleMask.contains(.titled)
            && candidate.canBecomeKey
    }

    private func appWillBecomeActive() {
        generation &+= 1
        let isExplicitShow = explicitShowPendingUntil.map { Date() <= $0 } ?? false
        explicitShowPendingUntil = nil
        guard !isExplicitShow, let window, window.isVisible, !window.isMiniaturized else {
            snapshot = nil
            return
        }
        // Keep a position that's still being restored: a popover may have raised the Dashboard already.
        snapshot = snapshot ?? Self.stackPosition(
            of: window.windowNumber,
            ownerPID: Self.ownPID,
            in: Self.liveWindowList()
        )
    }

    private func appDidBecomeActive() {
        bringBackIfSwitchedTo()
        guard let snapshot else { return }
        let pass = generation
        restoreIfNeeded(snapshot)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settlePassDelay) { [weak self] in
            guard let self, self.generation == pass else { return }
            self.restoreIfNeeded(snapshot)
            self.snapshot = nil
        }
    }

    private func restoreIfNeeded(_ snapshot: StackPosition, afterPopover: Bool = false) {
        guard let window else { return }
        // Behind a popover the Dashboard can look focused while another app is still in front.
        // Only the user really being in Toolbox counts then.
        let focusCounts = !afterPopover
            || NSWorkspace.shared.frontmostApplication?.processIdentifier == Self.ownPID
        guard let target = Self.restoreTarget(
            snapshot: snapshot,
            dashboardVisible: window.isVisible && !window.isMiniaturized,
            // A modal open/save panel or alert has no sheet parent: it's the Dashboard's when the
            // Dashboard was the window you were in, and no panel is being run for another app.
            dashboardFocused: focusCounts && (Self.isFocused(window, keyWindow: NSApp.keyWindow)
                || Self.modalBelongsToDashboard(
                    hasModal: NSApp.modalWindow != nil,
                    runningPanelForAnotherApp: !holds.isEmpty,
                    lastKeyWasDashboard: lastKeyWindow.map { Self.isFocused(window, keyWindow: $0) } ?? false
                )),
            userIsClickingDashboard: Self.isUserClicking(window)
        ) else { return }
        guard Self.isAhead(window.windowNumber, of: target, in: Self.liveWindowList()) else { return }
        window.order(.below, relativeTo: target)
    }

    // MARK: - Pure decision logic (covered by self-tests)

    /// Where `windowNumber` sits in a front-to-back `CGWindowListCopyWindowInfo` list, relative to
    /// the nearest normal-level window of another process above it. Toolbox's own windows are
    /// skipped because they move during activation.
    nonisolated static func stackPosition(
        of windowNumber: Int,
        ownerPID: pid_t,
        in windowList: [[String: Any]]
    ) -> StackPosition {
        var nearestOtherAbove: Int?
        for entry in windowList where (entry[kCGWindowLayer as String] as? Int) == 0 {
            guard let number = entry[kCGWindowNumber as String] as? Int else { continue }
            if number == windowNumber {
                return nearestOtherAbove.map { .below(windowNumber: $0) } ?? .top
            }
            if let pid = entry[kCGWindowOwnerPID as String] as? pid_t, pid != ownerPID {
                nearestOtherAbove = number
            }
        }
        return .offScreen
    }

    /// Whether `windowNumber` is in front of `anchor`. False when either is off screen, and when the
    /// window is already behind the anchor: a restore may push the Dashboard back, never raise it.
    nonisolated static func isAhead(_ windowNumber: Int, of anchor: Int, in windowList: [[String: Any]]) -> Bool {
        let numbers = windowList.compactMap { $0[kCGWindowNumber as String] as? Int }
        guard let position = numbers.firstIndex(of: windowNumber),
              let anchorPosition = numbers.firstIndex(of: anchor) else { return false }
        return position < anchorPosition
    }

    /// Whether a popover needs the Dashboard held in place: only over another app. In Toolbox
    /// itself, closing the popover should go back to the Dashboard.
    nonisolated static func shouldKeepInPlace(dashboardVisible: Bool, frontmostPID: pid_t?, ownPID: pid_t) -> Bool {
        guard dashboardVisible, let frontmostPID else { return false }
        return frontmostPID != ownPID
    }

    /// Where focus goes when a tool window hides (see `HandOff`).
    nonisolated static func handOffDecision(
        appIsActive: Bool,
        fromDashboard: Bool,
        dashboardFocused: Bool,
        toolWindowIsKey: Bool,
        returnAppPID: pid_t?,
        otherToolWindowVisible: Bool,
        lastOutsidePID: pid_t?
    ) -> HandOff {
        // AppKit only promotes a window while Toolbox is active, and only when the key window leaves.
        guard appIsActive, toolWindowIsKey else { return .none }
        // Opened from the Dashboard, or the user is in it now: AppKit going back to it is right.
        guard !fromDashboard, !dashboardFocused else { return .none }
        if let returnAppPID { return .returnTo(pid: returnAppPID) }
        // Opened from another Toolbox tool window: let that window take focus again.
        if otherToolWindowVisible { return .stayInToolbox }
        if let lastOutsidePID { return .returnTo(pid: lastOutsidePID) }
        return .deactivate
    }

    /// Whether an app-modal panel (no sheet parent) belongs to the Dashboard, so it stays with it.
    nonisolated static func modalBelongsToDashboard(
        hasModal: Bool,
        runningPanelForAnotherApp: Bool,
        lastKeyWasDashboard: Bool
    ) -> Bool {
        hasModal && !runningPanelForAnotherApp && lastKeyWasDashboard
    }

    /// Whether a hidden Toolbox became active because the user switched to it (Cmd-Tab). When a
    /// shortcut unhides it, the window or panel it opened is already there.
    nonisolated static func isSwitchToToolbox(
        justUnhid: Bool,
        hasOtherWindow: Bool,
        runningPanelForAnotherApp: Bool
    ) -> Bool {
        justUnhid && !hasOtherWindow && !runningPanelForAnotherApp
    }

    /// The window to put the Dashboard back under, or `nil` to leave it alone.
    nonisolated static func restoreTarget(
        snapshot: StackPosition,
        dashboardVisible: Bool,
        dashboardFocused: Bool,
        userIsClickingDashboard: Bool
    ) -> Int? {
        guard dashboardVisible, !dashboardFocused, !userIsClickingDashboard else { return nil }
        guard case .below(let windowNumber) = snapshot else { return nil }
        return windowNumber
    }

    /// True when the key window is the Dashboard or a sheet/child window of it.
    static func isFocused(_ dashboard: NSWindow, keyWindow: NSWindow?) -> Bool {
        var current = keyWindow
        while let candidate = current {
            if candidate === dashboard { return true }
            current = candidate.sheetParent ?? candidate.parent
        }
        return false
    }

    private static func isUserClicking(_ dashboard: NSWindow) -> Bool {
        guard NSEvent.pressedMouseButtons & 1 != 0 else { return false }
        return NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == dashboard.windowNumber
    }

    private static func liveWindowList() -> [[String: Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    }
}
