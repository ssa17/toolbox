import AppKit
import ApplicationServices
import Foundation

/// The left-click filter behind Dock Click to Minimize.
///
/// An active tap makes macOS hold every left press, drag and release, in every app, until
/// the callback returns. If the callback is stuck for about a second macOS disables the tap
/// and drops the events queued behind it, including the release, so the button stays down.
/// The tap therefore runs on its own thread and never waits for the main thread: clicks that
/// miss a Dock icon are decided from an in-memory snapshot, and finished Dock clicks are
/// handed to `onClick` after the callback has let go of the event.
final class DockClickTap: @unchecked Sendable {
    struct DockItem: Sendable {
        let bundleID: String?
        let bundleURLPath: String?
        let title: String?
        let frame: CGRect
    }

    /// A finished click on a Dock icon. The Dock has not seen any of it.
    struct Click: Sendable {
        let app: NSRunningApplication
        let downLocation: CGPoint
        let upLocation: CGPoint
        let downFlags: CGEventFlags
        let upFlags: CGEventFlags
        let clickCount: Int64
        let pressID: UInt64
        let dockClickID: UInt64
        let releasedAt: TimeInterval
    }

    /// System lookups, replaceable so self-tests never touch the Dock or post real clicks.
    /// All of them run on the tap thread, and only for presses that land on a Dock icon.
    /// None of them may make Accessibility IPC calls to target apps.
    struct Environment: Sendable {
        var dockPID: @Sendable () -> pid_t? = {
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
        }
        var isNearDockEdge: @Sendable (CGPoint) -> Bool = { DockMinimizeModule.isPointNearDockEdge($0) }
        var runningApp: @Sendable (DockItem) -> NSRunningApplication? = { DockClickTap.runningApp(for: $0) }
        var frontmostPID: @Sendable () -> pid_t? = {
            NSWorkspace.shared.frontmostApplication?.processIdentifier
        }
        var isAppHidden: @Sendable (NSRunningApplication) -> Bool = { $0.isHidden }
        var hasOnScreenWindow: @Sendable (pid_t) -> Bool = { DockClickTap.hasOnScreenLayerZeroWindow(pid: $0) }
        var postMouse: @Sendable (CGEventType, CGPoint, CGEventFlags, Int64) -> Void = {
            DockClickTap.postSyntheticMouseEvent(type: $0, location: $1, flags: $2, clickCount: $3)
        }
    }

    typealias TapFactory = @Sendable (CGEventMask, CGEventTapCallBack, UnsafeMutableRawPointer) -> CFMachPort?

    private struct HeldPress {
        let app: NSRunningApplication
        let downLocation: CGPoint
        let flags: CGEventFlags
        let clickCount: Int64
        var maxTravel: CGFloat = 0
    }

    private enum PressState {
        /// No Dock press in progress: events pass straight through.
        case idle
        /// A Dock icon is pressed and the Dock has not been told yet.
        case held(HeldPress)
        /// The press became a drag and was replayed, so the Dock owns the rest of it.
        case handedToDock
    }

    static let axTimeoutSeconds: Float = 0.1
    /// Marks events replayed to the Dock so our own tap passes them straight through.
    private static let syntheticEventTag: Int64 = 0x5442444D
    /// Older clicks are not replayed: the pointer has moved on.
    private static let replayWindow: TimeInterval = 0.5
    /// Clicks older than this are dropped instead of firing as a delayed burst.
    static let maxActionAge: TimeInterval = 0.75

    private let lifecycleLock = NSLock()
    private let stateLock = NSLock()
    private let environment: Environment

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var backgroundRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var tapExitSemaphore: DispatchSemaphore?

    private var config = DockMinimizeConfig()
    private var isExposeActive = false
    private var hiddenPIDs: Set<pid_t> = []
    private var dockItems: [DockItem] = []
    private var dockItemsPID: pid_t?
    private var dockItemsUpdatedAt: TimeInterval = 0
    private var pressState: PressState = .idle
    private var latestPressID: UInt64 = 0
    private var latestDockClickID: UInt64 = 0

    /// Called on the tap thread. Must hand off and return immediately.
    var onClick: (@Sendable (Click) -> Void)?
    /// Called on the tap thread when the icon snapshot should be rebuilt after a delay.
    var onNeedsDockItems: (@Sendable (TimeInterval) -> Void)?

    init(environment: Environment = Environment()) {
        self.environment = environment
    }

    deinit {
        uninstall()
    }

    // MARK: - Lifecycle

    @discardableResult
    func install(makeTap: @escaping TapFactory = DockClickTap.makeSessionTap) -> Bool {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }

        uninstallLocked()

        let readySem = DispatchSemaphore(value: 0)
        let exitSem = DispatchSemaphore(value: 0)
        let startState = EventTapStartState()

        let thread = Thread { [weak self] in
            guard let self else {
                readySem.signal()
                exitSem.signal()
                return
            }

            let mask = CGEventMask(
                (1 << CGEventType.leftMouseDown.rawValue) |
                (1 << CGEventType.leftMouseDragged.rawValue) |
                (1 << CGEventType.leftMouseUp.rawValue)
            )
            let callback: CGEventTapCallBack = { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let owner = Unmanaged<DockClickTap>.fromOpaque(userInfo).takeUnretainedValue()
                return owner.handle(type: type, event: event)
            }
            guard let newTap = makeTap(mask, callback, Unmanaged.passUnretained(self).toOpaque()) else {
                readySem.signal()
                exitSem.signal()
                return
            }

            let rl = CFRunLoopGetCurrent()
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0)
            CFRunLoopAddSource(rl, source, .commonModes)
            CGEvent.tapEnable(tap: newTap, enable: true)

            self.withLock {
                self.tap = newTap
                self.runLoopSource = source
                self.backgroundRunLoop = rl
            }

            guard startState.markSucceededIfNotTimedOut() else {
                CGEvent.tapEnable(tap: newTap, enable: false)
                CFRunLoopRemoveSource(rl, source, .commonModes)
                CFMachPortInvalidate(newTap)
                self.withLock {
                    if self.tapThread === Thread.current {
                        self.tap = nil
                        self.runLoopSource = nil
                        self.backgroundRunLoop = nil
                    }
                }
                readySem.signal()
                exitSem.signal()
                return
            }

            readySem.signal()
            CFRunLoopRun()
            exitSem.signal()
        }
        thread.name = "app.toolbox.dock-click-tap"
        thread.qualityOfService = .userInteractive

        withLock {
            self.tapThread = thread
            self.tapExitSemaphore = exitSem
        }
        thread.start()
        let didSucceed = EventTapStartState.awaitStartup(semaphore: readySem, startState: startState)

        if !didSucceed {
            _ = exitSem.wait(timeout: .now() + 0.5)
            withLock {
                self.tapThread = nil
                self.tapExitSemaphore = nil
            }
        }
        return didSucceed
    }

    func uninstall() {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        uninstallLocked()
    }

    private func uninstallLocked() {
        let (currentTap, currentSource, currentRL, currentThread, exitSem) = withLock {
            let values = (tap, runLoopSource, backgroundRunLoop, tapThread, tapExitSemaphore)
            tap = nil
            runLoopSource = nil
            backgroundRunLoop = nil
            tapThread = nil
            tapExitSemaphore = nil
            pressState = .idle
            dockItems = []
            dockItemsPID = nil
            return values
        }

        if let currentTap {
            CGEvent.tapEnable(tap: currentTap, enable: false)
            if let currentRL, let currentSource {
                CFRunLoopRemoveSource(currentRL, currentSource, .commonModes)
            }
            CFMachPortInvalidate(currentTap)
        }
        if let currentRL {
            CFRunLoopStop(currentRL)
        }
        if let exitSem, Thread.current !== currentThread {
            _ = exitSem.wait(timeout: .now() + 1.0)
        }
    }

    @Sendable static func makeSessionTap(
        mask: CGEventMask,
        callback: CGEventTapCallBack,
        userInfo: UnsafeMutableRawPointer
    ) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: userInfo
        )
    }

    var isInstalled: Bool {
        withLock { tap != nil }
    }

    internal var runsOnDedicatedBackgroundRunLoopForTesting: Bool {
        withLock {
            guard let rl = backgroundRunLoop, let thread = tapThread else { return false }
            return !thread.isMainThread && rl !== CFRunLoopGetMain()
        }
    }

    // MARK: - Snapshot (set from the main thread and the Dock cache queue)

    func setConfig(_ newConfig: DockMinimizeConfig) {
        withLock { config = newConfig }
    }

    func setExposeActive(_ active: Bool) {
        withLock { isExposeActive = active }
    }

    func setHiddenPIDs(_ pids: Set<pid_t>) {
        withLock { hiddenPIDs = pids }
    }

    var currentActionMode: DockActionMode {
        withLock { config.actionMode }
    }

    func setDockItems(_ items: [DockItem], dockPID: pid_t?) {
        withLock {
            dockItems = items
            dockItemsPID = dockPID
            dockItemsUpdatedAt = ProcessInfo.processInfo.systemUptime
        }
    }

    /// Whether `click` is still the latest Dock click and fresh enough to act on.
    /// Prevents a stalled inspection or busy main thread from playing a backlog of clicks.
    func isActionable(_ click: Click, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        withLock { click.dockClickID == latestDockClickID } && (now - click.releasedAt) <= Self.maxActionAge
    }

    /// Whether replaying `click` is safe. A late replay would pull the pointer back to the
    /// Dock, and its release could end a press the user has since started somewhere else.
    func canReplay(_ click: Click, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        withLock { click.pressID == latestPressID } && now - click.releasedAt <= Self.replayWindow
    }

    /// Gives the Dock a click we held back but have no action for.
    func replay(_ click: Click) {
        environment.postMouse(.leftMouseDown, click.downLocation, click.downFlags, click.clickCount)
        environment.postMouse(.leftMouseUp, click.upLocation, click.upFlags, click.clickCount)
    }

    // MARK: - Event handling (tap thread)

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            withLock { pressState = .idle }
            if PermissionsManager.shouldRearmEventTap(for: type), let current = withLock({ tap }) {
                CGEvent.tapEnable(tap: current, enable: true)
            } else {
                Task { @MainActor in
                    PermissionsManager.shared.refresh()
                }
            }
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticEventTag {
            return Unmanaged.passUnretained(event)
        }
        let consumed = shouldConsume(
            type: type,
            location: event.location,
            flags: event.flags,
            clickCount: event.getIntegerValueField(.mouseEventClickState)
        )
        return consumed ? nil : Unmanaged.passUnretained(event)
    }

    /// Returns `true` to hold the event back from every app. Must never wait for the main thread.
    func shouldConsume(type: CGEventType, location: CGPoint, flags: CGEventFlags, clickCount: Int64) -> Bool {
        switch type {
        case .leftMouseDown:
            return handleDown(location: location, flags: flags, clickCount: clickCount)
        case .leftMouseDragged:
            return handleDragged(location: location, flags: flags)
        case .leftMouseUp:
            return handleUp(location: location, flags: flags)
        default:
            return false
        }
    }

    private func handleDown(location: CGPoint, flags: CGEventFlags, clickCount: Int64) -> Bool {
        let (hit, itemsPID, itemsAge, config, exposeActive, hiddenPIDs) = withLock {
            pressState = .idle
            latestPressID &+= 1
            return (
                dockItems.first { $0.frame.contains(location) },
                dockItemsPID,
                ProcessInfo.processInfo.systemUptime - dockItemsUpdatedAt,
                self.config,
                isExposeActive,
                self.hiddenPIDs
            )
        }

        guard let hit else {
            // A just-launched app's icon may be missing from an old snapshot.
            if itemsAge > 10, environment.isNearDockEdge(location) {
                onNeedsDockItems?(0)
            }
            return false
        }

        if exposeActive || (config.clickMode == .doubleClick && clickCount < 2) {
            return false
        }
        if config.ignoreModifiedClicks,
           !flags.isDisjoint(with: [.maskCommand, .maskAlternate, .maskControl, .maskShift]) {
            return false
        }
        guard environment.isNearDockEdge(location) else { return false }

        guard environment.dockPID() == itemsPID else {
            onNeedsDockItems?(0)
            return false
        }
        if itemsAge > 5 {
            onNeedsDockItems?(0)
        }

        func isExcluded(_ bundleID: String?) -> Bool {
            guard let bundleID else { return false }
            return config.excludedBundleIDs.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
        }
        guard !isExcluded(hit.bundleID),
              let app = environment.runningApp(hit),
              !app.isTerminated,
              app.activationPolicy == .regular,
              !isExcluded(app.bundleIdentifier) else {
            return false
        }

        // Fast-path pass-through: normal app-switching clicks on a non-frontmost, non-hidden
        // app with a visible window never need Toolbox's intervention. Let the Dock handle
        // them natively with zero latency and zero Accessibility IPC.
        let pid = app.processIdentifier
        let isFrontmost = (environment.frontmostPID() == pid)
        let isHidden = environment.isAppHidden(app) || hiddenPIDs.contains(pid)
        if !isFrontmost && !isHidden {
            if config.actionMode == .sendToBack || environment.hasOnScreenWindow(pid) {
                return false
            }
        }

        // Hold the press until it is clearly a click (act on release) or a drag (replay it).
        withLock {
            pressState = .held(HeldPress(app: app, downLocation: location, flags: flags, clickCount: clickCount))
        }
        return true
    }

    private func handleDragged(location: CGPoint, flags: CGEventFlags) -> Bool {
        guard case .held(var press) = withLock({ pressState }) else { return false }

        press.maxTravel = max(
            press.maxTravel,
            hypot(location.x - press.downLocation.x, location.y - press.downLocation.y)
        )
        // Still jitter: keep holding so the Dock does not start its long-press timer.
        if press.maxTravel <= DockMinimizeModule.dragThreshold {
            withLock { pressState = .held(press) }
            return true
        }

        // The user is moving the icon. Replay the press so the Dock takes over, then
        // refresh the snapshot once the icon has landed.
        withLock { pressState = .handedToDock }
        onNeedsDockItems?(2)
        environment.postMouse(.leftMouseDown, press.downLocation, press.flags, press.clickCount)
        environment.postMouse(.leftMouseDragged, location, flags, press.clickCount)
        return true
    }

    private func handleUp(location: CGPoint, flags: CGEventFlags) -> Bool {
        let (state, pressID, dockClickID) = withLock {
            let current = pressState
            pressState = .idle
            if case .held = current {
                latestDockClickID &+= 1
            }
            return (current, latestPressID, latestDockClickID)
        }
        guard case .held(let press) = state else { return false }

        let click = Click(
            app: press.app,
            downLocation: press.downLocation,
            upLocation: location,
            downFlags: press.flags,
            upFlags: flags,
            clickCount: press.clickCount,
            pressID: pressID,
            dockClickID: dockClickID,
            releasedAt: ProcessInfo.processInfo.systemUptime
        )
        // A fast flick can pass the drag threshold without any drag event in between.
        if DockMinimizeModule.shouldExecuteDockClick(
            downLocation: press.downLocation,
            upLocation: location,
            maxTravel: press.maxTravel
        ) {
            onClick?(click)
        } else {
            replay(click)
        }
        return true
    }

    private func withLock<T>(_ body: () -> T) -> T {
        stateLock.lock()
        defer { stateLock.unlock() }
        return body()
    }

    // MARK: - System lookups

    private static func postSyntheticMouseEvent(
        type: CGEventType,
        location: CGPoint,
        flags: CGEventFlags,
        clickCount: Int64
    ) {
        guard let event = CGEvent(
            mouseEventSource: nil,
            mouseType: type,
            mouseCursorPosition: location,
            mouseButton: .left
        ) else { return }
        event.flags = flags
        event.setIntegerValueField(.mouseEventClickState, value: clickCount)
        event.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
        event.post(tap: .cghidEventTap)
    }

    private static func runningApp(for item: DockItem) -> NSRunningApplication? {
        let candidates = NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && $0.activationPolicy == .regular
        }
        let frontmost = NSWorkspace.shared.frontmostApplication
        let activeFrontmost = (frontmost?.activationPolicy == .regular && frontmost?.isTerminated == false) ? frontmost : nil

        func firstMatching(_ predicate: (NSRunningApplication) -> Bool) -> NSRunningApplication? {
            if let activeFrontmost, predicate(activeFrontmost) {
                return activeFrontmost
            }
            return candidates.first(where: predicate)
        }

        if let path = item.bundleURLPath,
           let match = firstMatching({ $0.bundleURL?.standardizedFileURL.path == path }) {
            return match
        }
        if let bundleID = item.bundleID,
           let match = firstMatching({ $0.bundleIdentifier == bundleID }) {
            return match
        }
        if let title = item.title,
           let match = firstMatching({ $0.localizedName == title }) {
            return match
        }
        return nil
    }

    static func onScreenLayerZeroPIDs() -> [pid_t] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        var pids: [pid_t] = []
        for entry in windowList {
            guard ((entry[kCGWindowLayer as String] as? Int) ?? -1) == 0,
                  ((entry[kCGWindowAlpha as String] as? Double) ?? 0) > 0,
                  let boundsDict = entry[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width >= 50, bounds.height >= 50,
                  let ownerPID = entry[kCGWindowOwnerPID as String] as? pid_t else {
                continue
            }
            pids.append(ownerPID)
        }
        return pids
    }

    static func hasOnScreenLayerZeroWindow(pid: pid_t) -> Bool {
        onScreenLayerZeroPIDs().contains(pid)
    }

    static func isWindowFullscreen(_ window: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(window, axTimeoutSeconds)
        var fullscreenValue: AnyObject?
        if AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &fullscreenValue) == .success,
           let isFullscreen = fullscreenValue as? Bool {
            return isFullscreen
        }
        return false
    }
}
