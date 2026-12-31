import AppKit
import ApplicationServices
import SwiftUI

@MainActor
final class DockMinimizeModule: ToolboxModule, ObservableObject {
    let id = "dock_minimize"
    let name = "Dock Click to Minimize"
    let tagline = "Hide the active app with a click on its Dock icon."
    let aboutSummary = "Brings Windows taskbar click behavior to the macOS Dock without cluttering the minimized window tray. Clicking the active app's Dock icon makes its windows disappear completely and focuses the window underneath. Clicking the icon again brings its windows right back to the front. You can also send the app behind, or minimize all its windows or just the front one."
    let featureTips = [
        "Makes windows disappear cleanly without adding thumbnails to the right side of the Dock.",
        "Clicking the Dock icon again (or pressing ⌘ Tab) brings the app's windows right back to the front.",
        "Hold ⌘, ⌥, ⌃, or ⇧ while clicking to keep macOS's native modifier behaviors."
    ]
    let symbolName = "dock.rectangle"
    let accentColor = Color.blue
    let category: ModuleCategory = .windowAndDock
    let requiresAccessibility = true
    let accessibilityReason = "Needed to inspect which Dock icon was clicked and hide, minimize, or restore the app's windows."

    @Published private(set) var isRunning = false
    @Published private(set) var lastError: String?

    nonisolated private static let axTimeoutSeconds = DockClickTap.axTimeoutSeconds
    /// Upper bound for a single `inspectWindows` pass so an unresponsive or
    /// many-window app cannot stall the action queue or backlog Dock clicks.
    nonisolated private static let inspectTimeBudget: TimeInterval = 0.25
    private static let minimizeActivationGraceInterval: TimeInterval = 0.35
    private static let hiddenUnderlyingSkipInterval: TimeInterval = 0.5
    /// Pointer travel (in points) beyond which a Dock-icon press is treated as a
    /// drag to reposition the icon rather than a click. Kept small so we yield to
    /// the Dock's own drag handling before the icon has moved far.
    nonisolated static let dragThreshold: CGFloat = 4
    private static let exposeNotifications = [
        "AXExposeShowAllWindows",
        "AXExposeShowFrontWindows",
        "AXExposeShowDesktop",
        "AXExposeExit"
    ]

    private struct WeakWindow {
        weak var window: NSWindow?
    }

    struct WindowInspection: @unchecked Sendable {
        var openWindows: [AXUIElement] = []
        var minimizableOpenWindows: [AXUIElement] = []
        var minimizedWindows: [AXUIElement] = []
        var hasActiveFullscreen = false
    }

    private struct SelfWindowInspection {
        var openWindows: [NSWindow] = []
        var minimizedWindows: [NSWindow] = []
        var hasActiveFullscreen = false
    }

    /// The action to take for a Dock click, decided on the main actor once the click is
    /// over and `DockClickTap` has already let go of the event.
    enum DockClickAction {
        case unhideAndFocus
        case restore
        case hideApp
        case sendToBack
        case minimizeAll
        case minimizeFrontWindow
    }

    let hotKeyName = "dock_minimize.toggle"

    private let clickTap: DockClickTap
    private var config = DockMinimizeConfig() {
        didSet { clickTap.setConfig(config) }
    }
    private var activationObserver: NSObjectProtocol?
    private var dockLaunchObserver: NSObjectProtocol?
    private var exposeObserver: AXObserver?
    private var exposeDockElement: AXUIElement?
    private var isExposeActive = false {
        didSet { clickTap.setExposeActive(isExposeActive) }
    }
    private var recentApps: [NSRunningApplication] = []
    private var minimizedByDockClick: [pid_t: [AXUIElement]] = [:]
    private var minimizedSelfByDockClick: [WeakWindow] = []
    private var lastMinimizeTime: [pid_t: Date] = [:]
    private var hiddenByDockClick: Set<pid_t> = [] {
        didSet { clickTap.setHiddenPIDs(hiddenByDockClick) }
    }
    private var recentlyHiddenAt: [pid_t: Date] = [:]
    private let dockCacheQueue = DispatchQueue(label: "toolbox.dockminimize.dock-item-cache", qos: .utility)
    private let dockActionQueue = DispatchQueue(label: "toolbox.dockminimize.dock-click-action", qos: .userInteractive)
    private var dockCacheTimer: DispatchSourceTimer?
    private var appChangeObservers: [NSObjectProtocol] = []

    init(clickTap: DockClickTap = DockClickTap()) {
        self.clickTap = clickTap
        if let front = NSWorkspace.shared.frontmostApplication, front.activationPolicy == .regular {
            recentApps.append(front)
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated {
                self?.recordActivatedApp(app)
            }
        }
        // Both run on the tap thread, which must never wait for the main thread.
        // External-app window inspection runs on `dockActionQueue` so a slow target
        // app never blocks Toolbox's main thread, and superseded/stale clicks are
        // dropped instead of replaying in a burst.
        clickTap.onClick = { [weak self] click in
            self?.enqueueDockClick(click)
        }
        clickTap.onNeedsDockItems = { [weak self] delay in
            self?.scheduleDockItemCacheRefresh(delay: delay)
        }
    }

    private func recordActivatedApp(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular else { return }
        recentApps.removeAll { $0.isTerminated || $0.processIdentifier == app.processIdentifier }
        recentApps.insert(app, at: 0)
        if recentApps.count > 12 {
            recentApps.removeLast(recentApps.count - 12)
        }

        if minimizedByDockClick.count > 16 || recentlyHiddenAt.count > 16 {
            let trackedPIDs = Set(minimizedByDockClick.keys).union(recentlyHiddenAt.keys).union(hiddenByDockClick)
            for trackedPID in trackedPIDs where NSRunningApplication(processIdentifier: trackedPID) == nil {
                minimizedByDockClick.removeValue(forKey: trackedPID)
                lastMinimizeTime.removeValue(forKey: trackedPID)
                recentlyHiddenAt.removeValue(forKey: trackedPID)
                hiddenByDockClick.remove(trackedPID)
            }
        }

        let pid = app.processIdentifier
        if let hiddenAt = recentlyHiddenAt[pid], Date().timeIntervalSince(hiddenAt) >= Self.minimizeActivationGraceInterval {
            recentlyHiddenAt.removeValue(forKey: pid)
            hiddenByDockClick.remove(pid)
        } else if recentlyHiddenAt[pid] == nil {
            hiddenByDockClick.remove(pid)
        }

        if let lastMin = lastMinimizeTime[pid], Date().timeIntervalSince(lastMin) < Self.minimizeActivationGraceInterval {
            return
        }
        guard isRunning,
              config.actionMode == .minimizeAll || config.actionMode == .minimizeFrontWindow else {
            return
        }
        if let bundleID = app.bundleIdentifier, config.excludedBundleIDs.contains(bundleID) {
            return
        }

        let isSelf = pid == ProcessInfo.processInfo.processIdentifier
        let hasTrackedWindows = isSelf ? !minimizedSelfByDockClick.isEmpty : (minimizedByDockClick[pid] != nil)
        guard hasTrackedWindows else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            MainActor.assumeIsolated {
                self?.restoreMinimizedOnActivationIfNeeded(app)
            }
        }
    }

    private func restoreMinimizedOnActivationIfNeeded(_ app: NSRunningApplication) {
        guard isRunning,
              !app.isTerminated,
              config.actionMode == .minimizeAll || config.actionMode == .minimizeFrontWindow,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
            return
        }

        let pid = app.processIdentifier
        if let lastMin = lastMinimizeTime[pid], Date().timeIntervalSince(lastMin) < Self.minimizeActivationGraceInterval {
            return
        }

        if pid == ProcessInfo.processInfo.processIdentifier {
            let inspection = inspectSelfWindows()
            if inspection.openWindows.isEmpty && !inspection.minimizedWindows.isEmpty && !minimizedSelfByDockClick.isEmpty {
                _ = restoreSelfWindows(minimizedWindows: inspection.minimizedWindows, replacing: nil)
            } else if config.actionMode == .minimizeAll && !inspection.openWindows.isEmpty {
                minimizedSelfByDockClick.removeAll()
            }
            return
        }

        let inspection = inspectWindows(of: pid)
        if inspection.openWindows.isEmpty && !inspection.minimizedWindows.isEmpty && minimizedByDockClick[pid] != nil {
            _ = restoreWindows(of: app, minimizedWindows: inspection.minimizedWindows, replacing: nil)
        } else if config.actionMode == .minimizeAll && !inspection.openWindows.isEmpty {
            minimizedByDockClick.removeValue(forKey: pid)
        }
    }

    func isEnabled(in config: ToolboxConfig) -> Bool {
        config.dockMinimize.enabled
    }

    func setEnabled(_ enabled: Bool, in config: inout ToolboxConfig) {
        config.dockMinimize.enabled = enabled
    }

    func shortcutText(in config: ToolboxConfig) -> String? {
        config.dockMinimize.shortcut.isEmpty ? nil : config.dockMinimize.shortcut.displayString
    }

    func reload(with fullConfig: ToolboxConfig) {
        self.config = fullConfig.dockMinimize
        if fullConfig.general.appEnabled && config.enabled && PermissionsManager.isProcessTrusted() {
            if !isRunning { start() }
        } else {
            if isRunning { stop() }
        }
        syncHotKey(appEnabled: fullConfig.general.appEnabled)
    }

    private func syncHotKey(appEnabled: Bool) {
        if appEnabled && !config.shortcut.isEmpty {
            HotKeyManager.shared.register(name: hotKeyName, shortcut: config.shortcut) { [weak self] in
                self?.toggleEnabledFromHotKey()
            }
        } else {
            HotKeyManager.shared.unregister(name: hotKeyName)
        }
    }

    private func toggleEnabledFromHotKey() {
        let next = !ConfigManager.shared.config.dockMinimize.enabled
        ConfigManager.shared.config.dockMinimize.enabled = next
        HUDToast.shared.show(
            title: next ? "Dock Minimize On" : "Dock Minimize Off",
            symbol: "dock.rectangle",
            tone: next ? .info : .neutral
        )
    }

    func start() {
        guard !isRunning else { return }
        guard PermissionsManager.isProcessTrusted() else {
            lastError = "Waiting for Accessibility permission."
            return
        }

        guard clickTap.install() else {
            lastError = "Failed to install CGEventTap (toggle Accessibility off/on in System Settings if you upgraded from an unsigned build)."
            NSLog("Toolbox: \(lastError ?? "")")
            return
        }

        self.lastError = nil
        self.isRunning = true

        installExposeObserver()
        if dockLaunchObserver == nil {
            dockLaunchObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == "com.apple.dock" else { return }
                MainActor.assumeIsolated {
                    if self?.isRunning == true {
                        self?.installExposeObserver()
                        self?.resetDockItemCache()
                    }
                }
            }
        }
        startDockItemCacheMaintenance()
    }

    func stop() {
        HotKeyManager.shared.unregister(name: hotKeyName)
        clickTap.uninstall()
        if let observer = dockLaunchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            dockLaunchObserver = nil
        }
        stopDockItemCacheMaintenance()
        teardownExposeObserver()
        isExposeActive = false
        minimizedByDockClick.removeAll()
        minimizedSelfByDockClick.removeAll()
        lastMinimizeTime.removeAll()
        hiddenByDockClick.removeAll()
        recentlyHiddenAt.removeAll()
        isRunning = false
    }

    func makeSettingsView() -> AnyView {
        AnyView(DockMinimizeSettingsView(module: self))
    }

    /// Fast screen-edge geometry filter so non-Dock clicks skip Accessibility IPC.
    nonisolated static func isPointNearDockEdge(_ point: CGPoint, inDisplayBounds bounds: CGRect) -> Bool {
        let menuBarHeight: CGFloat = 24
        if point.y - bounds.minY < menuBarHeight {
            return false
        }
        let edgeBand: CGFloat = 160
        let nearBottom = (bounds.maxY - point.y) <= edgeBand
        let nearLeft = (point.x - bounds.minX) <= edgeBand
        let nearRight = (bounds.maxX - point.x) <= edgeBand
        return nearBottom || nearLeft || nearRight
    }

    /// Returns `true` when pointer travel between mouse-down and mouse-up stayed
    /// within `dragThreshold`, meaning the gesture was a click rather than a Dock
    /// icon drag.
    nonisolated static func shouldExecuteDockClick(downLocation: CGPoint, upLocation: CGPoint, maxTravel: CGFloat) -> Bool {
        let upTravel = hypot(upLocation.x - downLocation.x, upLocation.y - downLocation.y)
        return max(maxTravel, upTravel) <= dragThreshold
    }

    nonisolated static func isPointNearDockEdge(_ point: CGPoint) -> Bool {
        var displayCount: UInt32 = 0
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetActiveDisplayList(16, &displays, &displayCount) == .success, displayCount > 0 else {
            return true
        }
        for display in displays.prefix(Int(displayCount)) {
            let bounds = CGDisplayBounds(display)
            if bounds.contains(point) {
                return isPointNearDockEdge(point, inDisplayBounds: bounds)
            }
        }
        return true
    }

    private func installExposeObserver() {
        teardownExposeObserver()
        guard PermissionsManager.isProcessTrusted(),
              let dockPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier else {
            return
        }

        let dockElement = applicationElement(for: dockPID)

        var obs: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, userInfo in
            guard let userInfo else { return }
            let module = Unmanaged<DockMinimizeModule>.fromOpaque(userInfo).takeUnretainedValue()
            let name = notification as String
            MainActor.assumeIsolated {
                module.handleExposeNotification(name)
            }
        }
        guard AXObserverCreate(dockPID, callback, &obs) == .success, let observer = obs else {
            return
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        for name in Self.exposeNotifications {
            _ = AXObserverAddNotification(observer, dockElement, name as CFString, selfPtr)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)

        self.exposeObserver = observer
        self.exposeDockElement = dockElement
        self.isExposeActive = false
    }

    private func teardownExposeObserver() {
        if let observer = exposeObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        exposeObserver = nil
        exposeDockElement = nil
        isExposeActive = false
    }

    private func handleExposeNotification(_ name: String) {
        switch name {
        case "AXExposeShowAllWindows", "AXExposeShowFrontWindows", "AXExposeShowDesktop":
            isExposeActive = true
        default:
            isExposeActive = false
        }
    }

    /// Runs off the tap thread and off the main thread. Drops superseded or stale clicks
    /// so a slow target app or momentary stall can never build up a backlog of Dock clicks.
    nonisolated private func enqueueDockClick(_ click: DockClickTap.Click) {
        dockActionQueue.async { [weak self] in
            guard let self else { return }
            guard self.clickTap.isActionable(click) else { return }

            let pid = click.app.processIdentifier
            let precomputedInspection: WindowInspection?
            if pid == ProcessInfo.processInfo.processIdentifier {
                precomputedInspection = nil
            } else {
                let mode = self.clickTap.currentActionMode
                let needsMinimizable = (mode == .minimizeAll || mode == .minimizeFrontWindow)
                precomputedInspection = Self.inspectWindowsOffMain(
                    of: pid,
                    checkMinimizable: needsMinimizable,
                    timeBudget: Self.inspectTimeBudget
                )
                guard self.clickTap.isActionable(click) else { return }
            }

            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.performDockClick(click, precomputedInspection: precomputedInspection)
                }
            }
        }
    }

    /// Acts on a finished Dock click. The tap has already swallowed it, and any slow
    /// external-app window inspection has already happened on `dockActionQueue`.
    private func performDockClick(_ click: DockClickTap.Click, precomputedInspection: WindowInspection? = nil) {
        guard clickTap.isActionable(click) else { return }
        guard isRunning else {
            passClickToDock(click)
            return
        }
        let app = click.app
        let pid = app.processIdentifier
        let frontmost = NSWorkspace.shared.frontmostApplication
        let isFrontmost = frontmost?.processIdentifier == pid

        let handled: Bool
        if pid == ProcessInfo.processInfo.processIdentifier {
            guard let action = decideSelfDockClick(app, frontmost: frontmost, isFrontmost: isFrontmost) else {
                passClickToDock(click)
                return
            }
            handled = executeSelfDockClick(action, app: app, frontmost: frontmost)
        } else {
            let inspection = precomputedInspection ?? inspectWindows(of: pid)
            guard let action = decideExternalAppDockClick(
                app,
                frontmost: frontmost,
                isFrontmost: isFrontmost,
                inspection: inspection
            ) else {
                passClickToDock(click)
                return
            }
            handled = executeExternalAppDockClick(action, app: app, frontmost: frontmost, inspection: inspection)
        }

        if handled {
            let appLabel = app.localizedName ?? app.bundleIdentifier ?? "PID \(pid)"
            DeveloperEventLog.shared.record(
                .dock,
                "Handled dock click on \(appLabel)",
                detail: "mode: \(config.actionMode.rawValue) · wasFrontmost: \(isFrontmost)"
            )
        }
    }

    /// Nothing for us to do (fullscreen app, not frontmost, no windows to restore, ...), so
    /// the Dock gets its click back. If too much has happened since to replay it safely,
    /// open the app directly, which is what the Dock would have done.
    private func passClickToDock(_ click: DockClickTap.Click) {
        if clickTap.canReplay(click) {
            clickTap.replay(click)
        } else if let url = click.app.bundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func decideSelfDockClick(
        _ selfApp: NSRunningApplication,
        frontmost: NSRunningApplication?,
        isFrontmost: Bool
    ) -> DockClickAction? {
        let pid = selfApp.processIdentifier
        let inspection = inspectSelfWindows()
        if inspection.hasActiveFullscreen {
            return nil
        }

        if isAppHidden(selfApp) {
            if !inspection.openWindows.isEmpty || !inspection.minimizedWindows.isEmpty || hiddenByDockClick.contains(pid) {
                return .unhideAndFocus
            }
            return nil
        }

        if config.actionMode != .sendToBack,
           inspection.openWindows.isEmpty,
           !inspection.minimizedWindows.isEmpty {
            return .restore
        }

        guard isFrontmost, !inspection.openWindows.isEmpty else {
            return nil
        }

        switch config.actionMode {
        case .hideApp: return .hideApp
        case .sendToBack: return .sendToBack
        case .minimizeAll: return .minimizeAll
        case .minimizeFrontWindow: return .minimizeFrontWindow
        }
    }

    private func executeSelfDockClick(
        _ action: DockClickAction,
        app: NSRunningApplication,
        frontmost: NSRunningApplication?
    ) -> Bool {
        let pid = app.processIdentifier
        let inspection = inspectSelfWindows()

        switch action {
        case .unhideAndFocus:
            return unhideAndFocusApp(app, replacing: frontmost)
        case .restore:
            return restoreSelfWindows(minimizedWindows: inspection.minimizedWindows, replacing: frontmost)
        case .hideApp:
            let nextApp = preferredUnderlyingApp(excludingPID: pid)
            return hideApp(app, focusingNext: nextApp)
        case .sendToBack:
            return sendBehindPreviousApp(app)
        case .minimizeAll:
            guard !inspection.openWindows.isEmpty else { return false }
            let nextApp = preferredUnderlyingApp(excludingPID: pid)
            minimizedSelfByDockClick = inspection.openWindows.map { WeakWindow(window: $0) }
            lastMinimizeTime[pid] = Date()
            for window in inspection.openWindows {
                window.miniaturize(nil)
            }
            if let nextApp {
                _ = focusTargetApp(nextApp, replacing: app)
            }
            return true
        case .minimizeFrontWindow:
            guard let targetWin = inspection.openWindows.first else { return false }
            let nextApp = inspection.openWindows.count == 1 ? preferredUnderlyingApp(excludingPID: pid) : nil
            minimizedSelfByDockClick.append(WeakWindow(window: targetWin))
            lastMinimizeTime[pid] = Date()
            targetWin.miniaturize(nil)
            if inspection.openWindows.count == 1 {
                if let nextApp {
                    _ = focusTargetApp(nextApp, replacing: app)
                }
            } else if inspection.openWindows.count > 1 {
                inspection.openWindows[1].makeKeyAndOrderFront(nil)
            }
            return true
        }
    }

    private func decideExternalAppDockClick(
        _ clickedApp: NSRunningApplication,
        frontmost: NSRunningApplication?,
        isFrontmost: Bool,
        inspection: WindowInspection
    ) -> DockClickAction? {
        let pid = clickedApp.processIdentifier
        return Self.decideExternalClickAction(
            actionMode: config.actionMode,
            isFrontmost: isFrontmost,
            isHidden: isAppHidden(clickedApp),
            inspection: inspection,
            hasLayerZeroWindow: hasOnScreenLayerZeroWindow(pid: pid),
            wasHiddenByDockClick: hiddenByDockClick.contains(pid)
        )
    }

    /// Pure decision core for external-app Dock clicks (no Accessibility IPC), so
    /// the click-vs-action matrix is unit-testable from SelfTestRunner.
    static func decideExternalClickAction(
        actionMode: DockActionMode,
        isFrontmost: Bool,
        isHidden: Bool,
        inspection: WindowInspection,
        hasLayerZeroWindow: Bool,
        wasHiddenByDockClick: Bool
    ) -> DockClickAction? {
        if inspection.hasActiveFullscreen {
            return nil
        }

        // Step A: Hidden app clicked -> bring its windows straight back to the front.
        if isHidden {
            if !inspection.openWindows.isEmpty || !inspection.minimizedWindows.isEmpty || wasHiddenByDockClick {
                return .unhideAndFocus
            }
            return nil
        }

        // Step B: All windows minimized in Dock tray -> restore and focus.
        if actionMode != .sendToBack,
           inspection.openWindows.isEmpty,
           !inspection.minimizedWindows.isEmpty {
            return .restore
        }

        // Step C: Active frontmost app clicked -> hide, send behind, or minimize.
        guard isFrontmost else {
            return nil
        }

        switch actionMode {
        case .hideApp:
            guard !inspection.openWindows.isEmpty || hasLayerZeroWindow else {
                return nil
            }
            return .hideApp
        case .sendToBack:
            guard !inspection.openWindows.isEmpty || hasLayerZeroWindow else {
                return nil
            }
            return .sendToBack
        case .minimizeAll:
            guard !inspection.minimizableOpenWindows.isEmpty else { return nil }
            return .minimizeAll
        case .minimizeFrontWindow:
            guard !inspection.minimizableOpenWindows.isEmpty else { return nil }
            return .minimizeFrontWindow
        }
    }

    private func executeExternalAppDockClick(
        _ action: DockClickAction,
        app: NSRunningApplication,
        frontmost: NSRunningApplication?,
        inspection: WindowInspection
    ) -> Bool {
        let pid = app.processIdentifier

        switch action {
        case .unhideAndFocus:
            return unhideAndFocusApp(app, replacing: frontmost, precomputedInspection: inspection)
        case .restore:
            return restoreWindows(of: app, minimizedWindows: inspection.minimizedWindows, replacing: frontmost)
        case .hideApp:
            guard !inspection.openWindows.isEmpty || hasOnScreenLayerZeroWindow(pid: pid) else {
                return false
            }
            let nextApp = preferredUnderlyingApp(excludingPID: pid)
            return hideApp(app, focusingNext: nextApp)
        case .sendToBack:
            guard !inspection.openWindows.isEmpty || hasOnScreenLayerZeroWindow(pid: pid) else {
                return false
            }
            return sendBehindPreviousApp(app)
        case .minimizeAll:
            let targets = inspection.minimizableOpenWindows
            guard !targets.isEmpty else { return false }
            let nextApp = preferredUnderlyingApp(excludingPID: pid)
            var didMinimizeAny = false
            for window in targets {
                AXUIElementSetMessagingTimeout(window, Self.axTimeoutSeconds)
                if AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success {
                    didMinimizeAny = true
                }
            }
            guard didMinimizeAny else {
                return false
            }
            minimizedByDockClick[pid] = targets
            lastMinimizeTime[pid] = Date()
            if let nextApp {
                _ = focusTargetApp(nextApp, replacing: app)
            }
            return true
        case .minimizeFrontWindow:
            let targets = inspection.minimizableOpenWindows
            guard let targetWin = targets.first else { return false }
            let nextApp = targets.count == 1 ? preferredUnderlyingApp(excludingPID: pid) : nil
            AXUIElementSetMessagingTimeout(targetWin, Self.axTimeoutSeconds)
            guard AXUIElementSetAttributeValue(targetWin, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success else {
                return false
            }
            minimizedByDockClick[pid, default: []].append(targetWin)
            lastMinimizeTime[pid] = Date()
            if targets.count == 1 {
                if let nextApp {
                    _ = focusTargetApp(nextApp, replacing: app)
                }
            } else if targets.count > 1 {
                raiseAndMakeMain(targets[1])
            }
            return true
        }
    }

    private func applicationElement(for pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, Self.axTimeoutSeconds)
        return element
    }

    private func unhideProcess(_ app: NSRunningApplication) {
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            NSApp.unhideWithoutActivation()
            _ = app.unhide()
            return
        }
        let appAX = applicationElement(for: app.processIdentifier)
        _ = AXUIElementSetAttributeValue(appAX, kAXHiddenAttribute as CFString, kCFBooleanFalse)
        _ = app.unhide()
    }

    private func raiseAndMakeMain(_ window: AXUIElement) {
        AXUIElementSetMessagingTimeout(window, Self.axTimeoutSeconds)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    }

    private func isAppHidden(_ app: NSRunningApplication) -> Bool {
        if app.isHidden {
            return true
        }
        let pid = app.processIdentifier
        if pid == ProcessInfo.processInfo.processIdentifier {
            return NSApp.isHidden
        }
        let appAX = applicationElement(for: pid)
        var hiddenVal: AnyObject?
        if AXUIElementCopyAttributeValue(appAX, kAXHiddenAttribute as CFString, &hiddenVal) == .success,
           let hidden = hiddenVal as? Bool {
            return hidden
        }
        return false
    }

    private func resolveHideFocusTarget(
        for app: NSRunningApplication,
        preferredNext: NSRunningApplication?
    ) -> NSRunningApplication? {
        if let preferredNext {
            return preferredNext
        }
        // When no other window is visible on screen, focus windowless Finder (Desktop)
        // before hiding so macOS does not refuse to hide the last unhidden app.
        guard app.bundleIdentifier != "com.apple.finder",
              let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first,
              !finder.isTerminated,
              !hasOpenNonMinimizedWindow(pid: finder.processIdentifier) else {
            return nil
        }
        if isAppHidden(finder) {
            unhideProcess(finder)
        }
        return finder
    }

    private func hideApp(_ app: NSRunningApplication, focusingNext nextApp: NSRunningApplication?) -> Bool {
        let pid = app.processIdentifier
        if let targetToFocus = resolveHideFocusTarget(for: app, preferredNext: nextApp) {
            _ = focusTargetApp(targetToFocus, replacing: app)
        }

        if pid == ProcessInfo.processInfo.processIdentifier {
            NSApp.hide(nil)
            _ = app.hide()
            recentlyHiddenAt[pid] = Date()
            hiddenByDockClick.insert(pid)
            return true
        }

        let appAX = applicationElement(for: pid)
        let axErr = AXUIElementSetAttributeValue(appAX, kAXHiddenAttribute as CFString, kCFBooleanTrue)
        let nsHid = app.hide()
        let hidden = (axErr == .success) || nsHid || isAppHidden(app)
        if hidden {
            recentlyHiddenAt[pid] = Date()
            hiddenByDockClick.insert(pid)
        }
        return hidden
    }

    private func unhideAndFocusApp(
        _ app: NSRunningApplication,
        replacing frontmost: NSRunningApplication?,
        precomputedInspection: WindowInspection? = nil
    ) -> Bool {
        let pid = app.processIdentifier
        recentlyHiddenAt.removeValue(forKey: pid)
        hiddenByDockClick.remove(pid)
        unhideProcess(app)

        if pid == ProcessInfo.processInfo.processIdentifier {
            MainWindowController.shared.stackGuard.bringBackIfPutAway()
            let inspection = inspectSelfWindows()
            if inspection.openWindows.isEmpty && !inspection.minimizedWindows.isEmpty {
                _ = restoreSelfWindows(minimizedWindows: inspection.minimizedWindows, replacing: frontmost)
            } else {
                _ = focusTargetApp(app, replacing: frontmost)
                inspection.openWindows.first?.makeKeyAndOrderFront(nil)
            }
            return true
        }

        let inspection = precomputedInspection ?? inspectWindows(of: pid)
        var deminiaturizedTop: AXUIElement?
        if inspection.openWindows.isEmpty && !inspection.minimizedWindows.isEmpty {
            minimizedByDockClick.removeValue(forKey: pid)
            deminiaturizedTop = inspection.minimizedWindows.first
            for window in inspection.minimizedWindows.reversed() {
                AXUIElementSetMessagingTimeout(window, Self.axTimeoutSeconds)
                _ = AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
        }

        _ = focusTargetApp(app, replacing: frontmost)

        if let topWin = inspection.openWindows.first ?? deminiaturizedTop {
            raiseAndMakeMain(topWin)
        }
        return true
    }

    private func restoreWindows(
        of app: NSRunningApplication,
        minimizedWindows: [AXUIElement],
        replacing frontmost: NSRunningApplication?
    ) -> Bool {
        let pid = app.processIdentifier
        recentlyHiddenAt.removeValue(forKey: pid)
        hiddenByDockClick.remove(pid)
        if isAppHidden(app) {
            unhideProcess(app)
        }

        var didRestoreAny = false
        var topWindow: AXUIElement?

        switch config.actionMode {
        case .minimizeAll, .hideApp:
            let tracked = minimizedByDockClick.removeValue(forKey: pid) ?? []
            let trackedStillMinimized = tracked.filter { candidate in
                minimizedWindows.contains { CFEqual($0, candidate) }
            }
            let toRestore = trackedStillMinimized.isEmpty ? minimizedWindows : trackedStillMinimized
            topWindow = toRestore.first

            for window in toRestore.reversed() {
                AXUIElementSetMessagingTimeout(window, Self.axTimeoutSeconds)
                if AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success {
                    didRestoreAny = true
                }
            }
        case .minimizeFrontWindow:
            var tracked = minimizedByDockClick[pid] ?? []
            var popped: AXUIElement?
            while let candidate = tracked.popLast() {
                if let matched = minimizedWindows.first(where: { CFEqual($0, candidate) }) {
                    popped = matched
                    break
                }
            }
            if tracked.isEmpty {
                minimizedByDockClick.removeValue(forKey: pid)
            } else {
                minimizedByDockClick[pid] = tracked
            }

            if let target = popped ?? minimizedWindows.first {
                topWindow = target
                AXUIElementSetMessagingTimeout(target, Self.axTimeoutSeconds)
                if AXUIElementSetAttributeValue(target, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success {
                    didRestoreAny = true
                }
            }
        case .sendToBack:
            return false
        }

        if didRestoreAny {
            if let frontmost, frontmost.processIdentifier != pid {
                _ = focusTargetApp(app, replacing: frontmost)
            } else if NSWorkspace.shared.frontmostApplication?.processIdentifier != pid {
                _ = focusTargetApp(app, replacing: NSWorkspace.shared.frontmostApplication)
            }
            if let topWindow {
                raiseAndMakeMain(topWindow)
            }
        }
        return didRestoreAny
    }

    private func restoreSelfWindows(minimizedWindows: [NSWindow], replacing frontmost: NSRunningApplication?) -> Bool {
        let selfApp = NSRunningApplication.current
        let pid = selfApp.processIdentifier
        recentlyHiddenAt.removeValue(forKey: pid)
        hiddenByDockClick.remove(pid)
        if isAppHidden(selfApp) {
            unhideProcess(selfApp)
        }

        var topWindow: NSWindow?
        switch config.actionMode {
        case .minimizeAll, .hideApp:
            let tracked = minimizedSelfByDockClick.compactMap(\.window).filter { win in
                minimizedWindows.contains { $0 === win }
            }
            minimizedSelfByDockClick.removeAll()
            let toRestore = tracked.isEmpty ? minimizedWindows : tracked
            topWindow = toRestore.first
            for window in toRestore.reversed() {
                window.deminiaturize(nil)
            }
        case .minimizeFrontWindow:
            var popped: NSWindow?
            while let entry = minimizedSelfByDockClick.popLast() {
                if let win = entry.window, minimizedWindows.contains(where: { $0 === win }) {
                    popped = win
                    break
                }
            }
            if let target = popped ?? minimizedWindows.first {
                topWindow = target
                target.deminiaturize(nil)
            }
        case .sendToBack:
            return false
        }

        guard let topWindow else { return false }
        if frontmost?.processIdentifier != pid {
            _ = focusTargetApp(selfApp, replacing: frontmost)
        }
        topWindow.makeKeyAndOrderFront(nil)
        return true
    }

    // MARK: - Dock icon geometry cache

    /// Starts (or restarts) the background maintenance of the Dock icon snapshot:
    /// an initial rebuild plus a 5 s periodic rebuild and app launch/quit
    /// observers. All Accessibility work runs on `dockCacheQueue`, never on the
    /// main thread or the tap thread.
    private func startDockItemCacheMaintenance() {
        stopDockItemCacheMaintenance()
        scheduleDockItemCacheRefresh()

        let timer = DispatchSource.makeTimerSource(queue: dockCacheQueue)
        timer.schedule(deadline: .now() + 5, repeating: 5)
        timer.setEventHandler { [weak self] in
            self?.rebuildDockItemCache()
        }
        timer.resume()
        dockCacheTimer = timer

        let center = NSWorkspace.shared.notificationCenter
        appChangeObservers = [
            center.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let app, app.activationPolicy == .regular else { return }
                MainActor.assumeIsolated {
                    self?.scheduleDockItemCacheRefresh()
                }
            },
            center.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let app, app.activationPolicy == .regular else { return }
                MainActor.assumeIsolated {
                    self?.scheduleDockItemCacheRefresh()
                }
            }
        ]
    }

    private func stopDockItemCacheMaintenance() {
        dockCacheTimer?.cancel()
        dockCacheTimer = nil
        for observer in appChangeObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        appChangeObservers = []
    }

    nonisolated private func scheduleDockItemCacheRefresh(delay: TimeInterval = 0) {
        dockCacheQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.rebuildDockItemCache()
        }
    }

    private func resetDockItemCache() {
        clickTap.setDockItems([], dockPID: nil)
        scheduleDockItemCacheRefresh()
    }

    /// Runs on `dockCacheQueue`. Rebuilds the full Dock icon snapshot and hands it to the
    /// tap. The serial queue keeps builds from overlapping; if the Dock is unreachable the
    /// first call times out and the build aborts cheaply, so a hung Dock cannot build up a
    /// storm of scans.
    nonisolated private func rebuildDockItemCache() {
        guard let dockPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier else {
            clickTap.setDockItems([], dockPID: nil)
            return
        }
        let items = buildDockItemSnapshot(dockPID: dockPID, axTimeout: DockClickTap.axTimeoutSeconds)
        // An empty scan means the Dock did not answer in time: keep the last good snapshot.
        guard !items.isEmpty else { return }
        clickTap.setDockItems(items, dockPID: dockPID)
    }

    private func inspectWindows(of pid: pid_t) -> WindowInspection {
        let needsMinimizable = (config.actionMode == .minimizeAll || config.actionMode == .minimizeFrontWindow)
        return Self.inspectWindowsOffMain(
            of: pid,
            checkMinimizable: needsMinimizable,
            timeBudget: Self.inspectTimeBudget
        )
    }

    nonisolated private static func inspectWindowsOffMain(
        of pid: pid_t,
        checkMinimizable: Bool,
        timeBudget: TimeInterval
    ) -> WindowInspection {
        let deadline = ProcessInfo.processInfo.systemUptime + timeBudget
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)

        var focusedValue: AnyObject?
        let focusedStatus = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedValue)
        let focusedWindow: AXUIElement?
        if focusedStatus == .success,
           let rawFocused = focusedValue,
           CFGetTypeID(rawFocused) == AXUIElementGetTypeID() {
            focusedWindow = (rawFocused as! AXUIElement)
        } else {
            focusedWindow = nil
        }

        if focusedStatus == .cannotComplete || focusedStatus == .apiDisabled {
            return WindowInspection()
        }

        var isFocusedFullscreen = false
        if let focusedWindow, ProcessInfo.processInfo.systemUptime < deadline,
           DockClickTap.isWindowFullscreen(focusedWindow) {
            isFocusedFullscreen = true
        }

        guard ProcessInfo.processInfo.systemUptime < deadline else {
            return WindowInspection(hasActiveFullscreen: isFocusedFullscreen)
        }

        var windowsValue: AnyObject?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue) == .success,
              let windows = windowsValue as? [AXUIElement] else {
            return WindowInspection(hasActiveFullscreen: isFocusedFullscreen)
        }

        var openWindows: [AXUIElement] = []
        var minimizableOpenWindows: [AXUIElement] = []
        var minimizedWindows: [AXUIElement] = []
        var anyFullscreen = isFocusedFullscreen

        for window in windows {
            if ProcessInfo.processInfo.systemUptime >= deadline {
                break
            }
            AXUIElementSetMessagingTimeout(window, axTimeoutSeconds)
            if DockClickTap.isWindowFullscreen(window) {
                anyFullscreen = true
                continue
            }

            var subroleValue: AnyObject?
            AXUIElementCopyAttributeValue(window, kAXSubroleAttribute as CFString, &subroleValue)
            let subrole = subroleValue as? String
            guard subrole == (kAXStandardWindowSubrole as String) || subrole == (kAXDialogSubrole as String) else {
                continue
            }

            var minimizedValue: AnyObject?
            AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimizedValue)
            let isMinimized = (minimizedValue as? Bool) ?? false

            let isMinimizable: Bool
            if checkMinimizable && !isMinimized {
                var settable = DarwinBoolean(false)
                isMinimizable = AXUIElementIsAttributeSettable(window, kAXMinimizedAttribute as CFString, &settable) == .success && settable.boolValue
            } else {
                isMinimizable = false
            }

            if isMinimized {
                minimizedWindows.append(window)
            } else {
                let isFocused = focusedWindow.map { CFEqual(window, $0) } ?? false
                if isFocused {
                    openWindows.insert(window, at: 0)
                    if isMinimizable {
                        minimizableOpenWindows.insert(window, at: 0)
                    }
                } else {
                    openWindows.append(window)
                    if isMinimizable {
                        minimizableOpenWindows.append(window)
                    }
                }
            }
        }

        let hasActiveFullscreen = isFocusedFullscreen || (anyFullscreen && openWindows.isEmpty && minimizedWindows.isEmpty)
        return WindowInspection(
            openWindows: openWindows,
            minimizableOpenWindows: minimizableOpenWindows,
            minimizedWindows: minimizedWindows,
            hasActiveFullscreen: hasActiveFullscreen
        )
    }

    private func inspectSelfWindows() -> SelfWindowInspection {
        let windows = NSApp.windows.filter {
            $0.level == .normal &&
            $0.styleMask.contains(.titled) &&
            $0.styleMask.contains(.miniaturizable) &&
            !$0.isSheet
        }

        let keyWindow = NSApp.keyWindow
        let isKeyFullscreen = keyWindow?.styleMask.contains(.fullScreen) ?? false
        var openWindows: [NSWindow] = []
        var minimizedWindows: [NSWindow] = []
        var anyFullscreen = isKeyFullscreen

        for window in windows {
            if window.styleMask.contains(.fullScreen) {
                anyFullscreen = true
                continue
            }
            if window.isMiniaturized {
                minimizedWindows.append(window)
            } else if window.isVisible {
                if window === keyWindow {
                    openWindows.insert(window, at: 0)
                } else {
                    openWindows.append(window)
                }
            }
        }

        let hasActiveFullscreen = isKeyFullscreen || (anyFullscreen && openWindows.isEmpty && minimizedWindows.isEmpty)
        return SelfWindowInspection(
            openWindows: openWindows,
            minimizedWindows: minimizedWindows,
            hasActiveFullscreen: hasActiveFullscreen
        )
    }

    private func onScreenLayerZeroPIDs() -> [pid_t] {
        DockClickTap.onScreenLayerZeroPIDs()
    }

    struct WindowStackEntry: Identifiable, Sendable {
        var id: pid_t { pid }
        let pid: pid_t
        let appName: String
        let bundleIdentifier: String?
        let isFrontmost: Bool
        let isHidden: Bool
    }

    /// Returns deduplicated regular apps ordered front-to-back using the live CoreGraphics layer-0 stack.
    func liveWindowStackSnapshot() -> [WindowStackEntry] {
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var seen = Set<pid_t>()
        var result: [WindowStackEntry] = []

        for pid in onScreenLayerZeroPIDs() {
            guard seen.insert(pid).inserted,
                  let app = NSRunningApplication(processIdentifier: pid),
                  app.activationPolicy == .regular,
                  !app.isTerminated else {
                continue
            }
            result.append(WindowStackEntry(
                pid: pid,
                appName: app.localizedName ?? "PID \(pid)",
                bundleIdentifier: app.bundleIdentifier,
                isFrontmost: pid == frontPID,
                isHidden: app.isHidden
            ))
        }
        return result
    }

    private func hasOnScreenLayerZeroWindow(pid: pid_t) -> Bool {
        onScreenLayerZeroPIDs().contains(pid)
    }

    /// The app to focus after hiding or sending back `pid`. Never Toolbox itself: its Dashboard
    /// may be sitting on another display, and focusing Toolbox would pull it forward.
    private func preferredUnderlyingApp(excludingPID pid: pid_t) -> NSRunningApplication? {
        if let target = topmostVisibleAppBehind(frontmostPID: pid) {
            return target
        }

        let selfPID = ProcessInfo.processInfo.processIdentifier
        for candidate in recentApps where
            !candidate.isTerminated &&
            !candidate.isHidden &&
            candidate.processIdentifier != pid &&
            candidate.processIdentifier != selfPID &&
            hasOpenNonMinimizedWindow(pid: candidate.processIdentifier) {
            if let hiddenAt = recentlyHiddenAt[candidate.processIdentifier],
               Date().timeIntervalSince(hiddenAt) < Self.hiddenUnderlyingSkipInterval {
                continue
            }
            return candidate
        }
        return nil
    }

    private func sendBehindPreviousApp(_ frontmost: NSRunningApplication) -> Bool {
        // 1. Prefer the live front-to-back on-screen window stack so fast clicks or
        //    non-focused interactions always target the actual window directly behind `frontmost`
        //    without accidentally reopening a closed-window app (like System Settings).
        if let target = preferredUnderlyingApp(excludingPID: frontmost.processIdentifier) {
            return focusTargetApp(target, replacing: frontmost)
        }

        // 2. Nothing visible underneath on this Space: hide cleanly instead of opening another app.
        return hideApp(frontmost, focusingNext: nil)
    }

    private func topmostVisibleAppBehind(frontmostPID: pid_t) -> NSRunningApplication? {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        for ownerPID in onScreenLayerZeroPIDs() {
            guard ownerPID != frontmostPID,
                  ownerPID != selfPID,
                  let app = NSRunningApplication(processIdentifier: ownerPID),
                  app.activationPolicy == .regular,
                  !app.isTerminated,
                  !app.isHidden else {
                continue
            }

            if let hiddenAt = recentlyHiddenAt[ownerPID], Date().timeIntervalSince(hiddenAt) < Self.hiddenUnderlyingSkipInterval {
                continue
            }

            return app
        }
        return nil
    }

    private func hasOpenNonMinimizedWindow(pid: pid_t) -> Bool {
        if pid == ProcessInfo.processInfo.processIdentifier {
            return !inspectSelfWindows().openWindows.isEmpty
        }
        return !inspectWindows(of: pid).openWindows.isEmpty || hasOnScreenLayerZeroWindow(pid: pid)
    }

    private func focusTargetApp(_ target: NSRunningApplication, replacing frontmost: NSRunningApplication?) -> Bool {
        if let frontmost, frontmost.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            NSApp.yieldActivation(to: target)
        }

        if target.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            NSApp.activate(ignoringOtherApps: true)
            return true
        }

        // Set AX frontmost directly so focus transfers even when Toolbox itself is not the active app
        // (macOS cooperative activation otherwise ignores background app `activate()` calls).
        let targetAX = applicationElement(for: target.processIdentifier)
        let axResult = AXUIElementSetAttributeValue(targetAX, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        let activated = target.activate()
        return axResult == .success || activated
    }
}

/// Background scan backing `DockMinimizeModule`'s Dock icon geometry cache.
/// Free function so it can run on a utility queue without touching main-actor
/// state. Returns every `AXApplicationDockItem` with its frame and identity.
/// If the first call (children) fails — Dock not running or hung — it aborts
/// cheaply so a sick Dock cannot queue up a storm of full scans.
fileprivate func buildDockItemSnapshot(
    dockPID: pid_t,
    axTimeout: Float
) -> [DockClickTap.DockItem] {
    let dockElement = AXUIElementCreateApplication(dockPID)
    AXUIElementSetMessagingTimeout(dockElement, axTimeout)

    var childrenVal: AnyObject?
    guard AXUIElementCopyAttributeValue(dockElement, kAXChildrenAttribute as CFString, &childrenVal) == .success,
          let children = childrenVal as? [AXUIElement] else {
        return []
    }

    var entries: [DockClickTap.DockItem] = []
    for list in children {
        AXUIElementSetMessagingTimeout(list, axTimeout)
        var itemsVal: AnyObject?
        guard AXUIElementCopyAttributeValue(list, kAXChildrenAttribute as CFString, &itemsVal) == .success,
              let items = itemsVal as? [AXUIElement] else {
            continue
        }
        for item in items {
            AXUIElementSetMessagingTimeout(item, axTimeout)
            var subroleVal: AnyObject?
            AXUIElementCopyAttributeValue(item, kAXSubroleAttribute as CFString, &subroleVal)
            guard (subroleVal as? String) == "AXApplicationDockItem" else { continue }

            var posVal: AnyObject?
            var sizeVal: AnyObject?
            guard AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &posVal) == .success,
                  AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &sizeVal) == .success,
                  let posAX = posVal, CFGetTypeID(posAX) == AXValueGetTypeID(),
                  let sizeAX = sizeVal, CFGetTypeID(sizeAX) == AXValueGetTypeID() else {
                continue
            }
            var origin = CGPoint.zero
            var size = CGSize.zero
            AXValueGetValue(posAX as! AXValue, .cgPoint, &origin)
            AXValueGetValue(sizeAX as! AXValue, .cgSize, &size)

            var bundleID: String?
            var bundleURLPath: String?
            var urlValue: AnyObject?
            if AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &urlValue) == .success,
               let url = urlValue as? URL {
                bundleURLPath = url.standardizedFileURL.path
                if let bundle = Bundle(url: url) {
                    bundleID = bundle.bundleIdentifier
                }
            }
            var titleValue: AnyObject?
            AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &titleValue)

            entries.append(DockClickTap.DockItem(
                bundleID: bundleID,
                bundleURLPath: bundleURLPath,
                title: titleValue as? String,
                frame: CGRect(origin: origin, size: size)
            ))
        }
    }
    return entries
}
