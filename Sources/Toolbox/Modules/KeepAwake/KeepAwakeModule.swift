import AppKit
import CoreGraphics
import IOKit.pwr_mgt
import SwiftUI

struct MacPowerSleepInfo: Equatable, Sendable {
    var activeDisplaySleepMinutes: Int?
    var acDisplaySleepMinutes: Int?
    var batteryDisplaySleepMinutes: Int?

    var summaryText: String {
        if let active = activeDisplaySleepMinutes {
            if active == 0 {
                return "Display sleep is currently set to Never (0m)"
            }
            var details: [String] = ["Current: \(active)m"]
            if let ac = acDisplaySleepMinutes { details.append("Plugged In: \(ac == 0 ? "Never" : "\(ac)m")") }
            if let bat = batteryDisplaySleepMinutes { details.append("Battery: \(bat == 0 ? "Never" : "\(bat)m")") }
            return details.joined(separator: " · ")
        }
        return "Could not read macOS display sleep settings"
    }
}

enum KeepAwakeSessionKind: Equatable, Sendable {
    case temp
    case persistent
}

@MainActor
final class KeepAwakeModule: ToolboxModule, ObservableObject {
    let id = "keep_awake"
    let name = "Keep Awake"
    let tagline = "Reads your Mac's display sleep timer and nudges or holds an assertion just in time."
    let aboutSummary = "Keeps your Mac awake during long builds, downloads, or presentations. Smart Mouse Jiggle reads your Mac's actual display sleep timeout via pmset and gently nudges the cursor 1px just before the screen would turn off, never interfering while you're actively working. Persistent mode re-arms the timer after each wake; the Temp Timer starts a temporary session."
    let featureTips = [
        "Use 'Smart Mouse Jiggle' if corporate screen-lock policies or Slack/Teams ignore standard sleep assertions.",
        "Use 'Power Assertion' when you want zero cursor movement while preventing idle sleep.",
        "Timed sessions reset while you're actively working, like macOS display sleep. They expire after the chosen duration of inactivity, and always last at least the chosen duration from activation.",
        "Persistent mode keeps your Mac awake for the set duration after each wake. When the timer expires, the Mac can sleep; the timer restarts when you wake the Mac.",
        "Temp Timer and Persistent Keep Awake use separate durations and controls.",
        "Arm Persistent Keep Awake with the switch in the header, dashboard, or menu bar.",
        "Toggle the temp timer anytime with your shortcut or from the Status Bar menu."
    ]
    let symbolName = "bolt.circle"
    let accentColor = Color.orange
    let category: ModuleCategory = .system
    let requiresAccessibility = false
    // Persistent module: the toggle in the dashboard, menu bar, and module header
    // arms persistent mode (`persistentEnabled`) — the Mac stays awake for the set
    // duration after each wake, then can sleep, and the timer restarts on wake.
    // The temp timer (button, shortcut, quick-start, or launch) stays on demand.
    let supportsEnableToggle = true
    let accessibilityReason = "No Accessibility permission required."

    @Published private(set) var activeSessionKind: KeepAwakeSessionKind? = nil
    /// Running == a session is active (temp session or persistent-mode session).
    var isAwakeActive: Bool { activeSessionKind != nil }
    var isRunning: Bool { isAwakeActive }
    /// True only while a session started by the Temp Timer control (button, shortcut,
    /// quick-start chips, custom duration, or launch) is running. A session started by
    /// arming Persistent Keep Awake is `.persistent`, so Temp Timer surfaces read this
    /// instead of `isAwakeActive`.
    var isTempSessionActive: Bool { activeSessionKind == .temp }
    @Published private(set) var activePresetMinutes: Int?
    @Published private(set) var expiresAt: Date?
    /// Whole seconds remaining in the timed session (nil when indefinite/inactive).
    @Published private(set) var remainingSeconds: Int?
    @Published private(set) var powerInfo = MacPowerSleepInfo()
    @Published private(set) var currentIdleSeconds: Int = 0
    @Published private(set) var nextJiggleInSeconds: Int?
    @Published private(set) var jiggleCount: Int = 0
    /// Mirrors `config.persistentEnabled` as a published value so SwiftUI surfaces
    /// (menu bar, status badge) re-render when the user toggles persistent mode.
    @Published private(set) var persistentEnabled: Bool = false

    let hotKeyName = "keep_awake.toggle"
    static let toggleCooldownSeconds: TimeInterval = 0.4
    private var config = KeepAwakeConfig()
    private var assertionID: IOPMAssertionID = 0
    private var hasAssertion = false
    private var tickTimer: Timer?
    private var powerInfoRefreshTimer: Timer?
    private var armedWatchTimer: Timer?
    private var lastKnownActivity: Date = .distantPast
    /// When the current session was activated; the session always lasts at least the
    /// chosen duration from this moment, regardless of machine idle time.
    private var activationDate: Date = .distantPast
    private var lastSyntheticJiggleAt: Date = .distantPast
    private var armedReturnWatchSince: Date?
    private var armedReturnLastSyntheticJiggleAt: Date = .distantPast
    private var lastDisplayedStatusMinutes: Int?
    private var lastToggleUptime: TimeInterval = -.greatestFiniteMagnitude
    private var isRefreshingPowerInfo = false
    private var hotKeyArmed = false
    private var didHandleInitialLaunch = false
    private var workspaceWakeObservers: [NSObjectProtocol] = []
    private var screenUnlockObserver: NSObjectProtocol?
    private var lastPersistentEnabled: Bool = false
    private var lastAppEnabled: Bool = true
    /// Set when the user explicitly ends the session (button/shortcut) while
    /// persistent mode is armed — prevents a later config reload from re-arming.
    private var userDisarmedSession = false

    /// Whether the user armed persistent mode (Mac stays awake for the set duration
    /// after each wake; the timer restarts when the Mac wakes).
    var isPersistentModeEnabled: Bool { persistentEnabled }

    /// True while a persistent-mode session is running (session activated by arming
    /// persistent mode, including the re-arm after a system wake).
    var isPersistentSessionActive: Bool { activeSessionKind == .persistent }

    /// Re-arm or refresh the persistent session after system wake, display wake, or screen unlock.
    /// No-op when persistent mode is off, Toolbox is paused, or a temp session is active.
    func handleSystemWake(now: Date = Date()) {
        guard config.persistentEnabled, lastAppEnabled, activeSessionKind != .temp else { return }
        if activeSessionKind == .persistent && now.timeIntervalSince(activationDate) < 2.0 {
            return
        }
        userDisarmedSession = false
        stopArmedReturnWatch()
        activate(minutes: config.persistentDurationMinutes, kind: .persistent)
    }

    func isEnabled(in config: ToolboxConfig) -> Bool {
        config.keepAwake.persistentEnabled
    }

    func setEnabled(_ enabled: Bool, in config: inout ToolboxConfig) {
        config.keepAwake.persistentEnabled = enabled
    }

    func shortcutText(in config: ToolboxConfig) -> String? {
        config.keepAwake.shortcut.isEmpty ? nil : config.keepAwake.shortcut.displayString
    }

    func statusText(in config: ToolboxConfig, accessibilityGranted: Bool) -> String {
        if !config.general.appEnabled { return "Paused" }
        if isAwakeActive {
            if let expiresAt {
                let mins = max(1, Int(ceil(expiresAt.timeIntervalSinceNow / 60)))
                return "Awake (\(mins)m)"
            }
            return "Awake (∞)"
        }
        if config.keepAwake.persistentEnabled {
            let mins = config.keepAwake.persistentDurationMinutes
            let label = mins > 0 ? "\(mins)m" : "∞"
            return "Armed (\(label))"
        }
        return "Off"
    }

    func reload(with fullConfig: ToolboxConfig) {
        self.config = fullConfig.keepAwake
        persistentEnabled = config.persistentEnabled
        refreshMacSleepSettings()

        // Persistent module: always armed (shortcut + session); the persistent
        // toggle is armed via the dashboard/menu bar/header toggle.
        let wasPaused = !lastAppEnabled
        lastAppEnabled = fullConfig.general.appEnabled
        if !hotKeyArmed { start() } else { registerHotKey() }
        // Transition table for reload(with:):
        // 1. Initial launch:
        //    - persistentEnabled == true -> start .persistent
        //    - else if activeOnLaunch    -> start .temp
        // 2. Subsequent reloads:
        //    - armChanged (persistentEnabled flipped):
        //      - false -> end .persistent session only (leave any running .temp session untouched)
        //      - true  -> start .persistent unless a .temp session is already running
        //    - !armChanged && wasPaused && persistentEnabled && activeSessionKind == nil && !userDisarmedSession:
        //      - app resumed from pause with persistent mode armed -> start .persistent
        //    - else if isAwakeActive:
        //      - re-apply strategy changes live without altering session kind
        if !didHandleInitialLaunch {
            didHandleInitialLaunch = true
            lastPersistentEnabled = config.persistentEnabled
            userDisarmedSession = false
            if config.persistentEnabled {
                activate(minutes: config.persistentDurationMinutes, kind: .persistent)
            } else if config.activeOnLaunch {
                activate(minutes: config.defaultDurationMinutes, kind: .temp)
            }
        } else {
            let armChanged = config.persistentEnabled != lastPersistentEnabled
            if armChanged {
                lastPersistentEnabled = config.persistentEnabled
                userDisarmedSession = false
                if config.persistentEnabled {
                    stopArmedReturnWatch()
                    if activeSessionKind != .temp {
                        activate(minutes: config.persistentDurationMinutes, kind: .persistent)
                    }
                } else {
                    stopArmedReturnWatch()
                    if activeSessionKind == .persistent {
                        deactivate()
                    }
                }
            } else if wasPaused && config.persistentEnabled && activeSessionKind == nil && !userDisarmedSession {
                activate(minutes: config.persistentDurationMinutes, kind: .persistent)
            } else if isAwakeActive {
                if activeSessionKind == .persistent && activePresetMinutes != config.persistentDurationMinutes {
                    activate(minutes: config.persistentDurationMinutes, kind: .persistent)
                } else {
                    applyActiveStrategy()
                }
            }
        }
    }

    func start() {
        guard !hotKeyArmed else { return }
        registerHotKey()
        registerWakeObserver()
        refreshMacSleepSettings()
        hotKeyArmed = true
    }

    private func registerWakeObserver() {
        guard workspaceWakeObservers.isEmpty && screenUnlockObserver == nil else { return }
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let workspaceEvents: [NSNotification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification
        ]
        workspaceWakeObservers = workspaceEvents.map { name in
            workspaceCenter.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleSystemWake()
                }
            }
        }
        screenUnlockObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleSystemWake()
            }
        }
    }

    func stop() {
        HotKeyManager.shared.unregister(name: hotKeyName)
        hotKeyArmed = false
        lastAppEnabled = false
        for observer in workspaceWakeObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceWakeObservers.removeAll()
        if let screenUnlockObserver {
            DistributedNotificationCenter.default().removeObserver(screenUnlockObserver)
            self.screenUnlockObserver = nil
        }
        deactivate()
    }

    func toggle(showToast: Bool = true) {
        _ = toggleWithCooldown(showToast: showToast)
    }

    @discardableResult
    func toggleWithCooldown(
        showToast: Bool = true,
        nowUptime: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Bool {
        if nowUptime - lastToggleUptime < Self.toggleCooldownSeconds {
            return false
        }
        if !isTempSessionActive && !ConfigManager.shared.config.general.appEnabled {
            return false
        }
        lastToggleUptime = nowUptime
        if activeSessionKind == .temp {
            deactivate()
            if config.persistentEnabled { userDisarmedSession = true }
            if showToast {
                HUDToast.shared.show(title: "Temp Timer Off", symbol: "timer.circle", tint: .secondary)
            }
        } else {
            userDisarmedSession = false
            activate(minutes: config.defaultDurationMinutes, kind: .temp)
            if showToast {
                let dur = config.defaultDurationMinutes > 0 ? "\(config.defaultDurationMinutes)m" : "∞"
                HUDToast.shared.show(title: "Temp Timer On (\(dur))", symbol: "timer.circle.fill", tint: .orange)
            }
        }
        return true
    }

    func activate(minutes: Int, kind: KeepAwakeSessionKind = .temp) {
        deactivate()
        userDisarmedSession = false
        refreshMacSleepSettings()

        let now = Date()
        activeSessionKind = kind
        activePresetMinutes = minutes
        jiggleCount = 0
        // Treat activation as a fresh start: the session always lasts at least `minutes`.
        lastKnownActivity = now
        activationDate = now
        if minutes > 0 {
            expiresAt = now.addingTimeInterval(TimeInterval(minutes * 60))
            lastDisplayedStatusMinutes = minutes
            remainingSeconds = minutes * 60
        } else {
            expiresAt = nil
            lastDisplayedStatusMinutes = nil
            remainingSeconds = nil
        }

        applyActiveStrategy()
        startPowerInfoRefreshTimer()
        ModuleRegistry.shared.notifyChanged()
    }

    func deactivate() {
        tickTimer?.invalidate()
        tickTimer = nil
        powerInfoRefreshTimer?.invalidate()
        powerInfoRefreshTimer = nil
        stopArmedReturnWatch()
        lastKnownActivity = .distantPast
        activationDate = .distantPast
        lastSyntheticJiggleAt = .distantPast
        lastDisplayedStatusMinutes = nil
        expiresAt = nil
        remainingSeconds = nil
        activePresetMinutes = nil
        nextJiggleInSeconds = nil
        currentIdleSeconds = 0

        releaseAssertion()
        if activeSessionKind != nil {
            activeSessionKind = nil
            ModuleRegistry.shared.notifyChanged()
        }
    }

    nonisolated static func shouldRearmOnUserActivity(
        watchSince: Date,
        now: Date,
        idleSeconds: TimeInterval,
        lastSyntheticJiggleAt: Date,
        syntheticGraceSeconds: TimeInterval = 1.5
    ) -> Bool {
        let measuredActivity = now.addingTimeInterval(-idleSeconds)
        if measuredActivity <= lastSyntheticJiggleAt.addingTimeInterval(syntheticGraceSeconds) {
            return false
        }
        return measuredActivity > watchSince
    }

    private func startArmedReturnWatch(since: Date, lastSyntheticJiggleAt: Date) {
        stopArmedReturnWatch()
        armedReturnWatchSince = since
        armedReturnLastSyntheticJiggleAt = lastSyntheticJiggleAt
        armedWatchTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleArmedReturnTick()
            }
        }
    }

    private func stopArmedReturnWatch() {
        armedWatchTimer?.invalidate()
        armedWatchTimer = nil
        armedReturnWatchSince = nil
        armedReturnLastSyntheticJiggleAt = .distantPast
    }

    func handleArmedReturnTick(now: Date = Date(), idleSeconds: TimeInterval? = nil) {
        guard config.persistentEnabled,
              lastAppEnabled,
              activeSessionKind == nil,
              !userDisarmedSession,
              let watchSince = armedReturnWatchSince
        else { return }

        let measuredIdle = idleSeconds ?? Self.userIdleSeconds()
        if Self.shouldRearmOnUserActivity(
            watchSince: watchSince,
            now: now,
            idleSeconds: measuredIdle,
            lastSyntheticJiggleAt: armedReturnLastSyntheticJiggleAt
        ) {
            stopArmedReturnWatch()
            activate(minutes: config.persistentDurationMinutes, kind: .persistent)
        }
    }

    nonisolated static func updatedLastKnownActivity(
        currentLastKnownActivity: Date,
        now: Date,
        idleSeconds: TimeInterval,
        lastSyntheticJiggleAt: Date,
        syntheticGraceSeconds: TimeInterval = 1.5
    ) -> Date {
        let measuredActivity = now.addingTimeInterval(-idleSeconds)
        if measuredActivity <= lastSyntheticJiggleAt.addingTimeInterval(syntheticGraceSeconds) {
            return currentLastKnownActivity
        }
        return max(currentLastKnownActivity, measuredActivity)
    }

    /// Single 1s tick driving the active session: idle readout, the activity-aware
    /// countdown, and (for jiggle strategies) the nudge timer. Published values are
    /// only reassigned when they actually change, so SwiftUI only re-renders on real
    /// change; expiry itself fires on the exact deadline.
    private func tickActiveSession() {
        guard isAwakeActive else { return }
        let now = Date()
        let idle = Self.userIdleSeconds()
        let idleInt = Int(idle)
        if idleInt != currentIdleSeconds {
            currentIdleSeconds = idleInt
        }

        // Activity-aware countdown: while the machine is being used, the deadline
        // is pushed out to `minutes` after the last activity (same behavior as macOS
        // display sleep). Only after `minutes` of inactivity does the session expire.
        if let minutes = activePresetMinutes, minutes > 0 {
            lastKnownActivity = Self.updatedLastKnownActivity(
                currentLastKnownActivity: lastKnownActivity,
                now: now,
                idleSeconds: idle,
                lastSyntheticJiggleAt: lastSyntheticJiggleAt
            )
            // A session lasts at least `minutes` from activation: never let the
            // measured idle time pull the deadline into the past, or the session
            // would expire immediately on a machine that has been idle since boot.
            let earliestExpiry = activationDate.addingTimeInterval(TimeInterval(minutes * 60))
            let deadline = max(lastKnownActivity.addingTimeInterval(TimeInterval(minutes * 60)), earliestExpiry)
            let displayedRemaining = max(1, Int(ceil(deadline.timeIntervalSince(now) / 60)))
            if displayedRemaining != lastDisplayedStatusMinutes || expiresAt == nil {
                lastDisplayedStatusMinutes = displayedRemaining
                expiresAt = deadline
                ModuleRegistry.shared.notifyChanged()
            }
            let remaining = max(0, Int(ceil(deadline.timeIntervalSince(now))))
            if remaining != remainingSeconds {
                remainingSeconds = remaining
            }
            if now >= deadline {
                let shouldWatchForReturn = config.persistentEnabled && lastAppEnabled && !userDisarmedSession
                let expiredAt = now
                let lastJiggle = lastSyntheticJiggleAt
                deactivate()
                if shouldWatchForReturn {
                    startArmedReturnWatch(since: expiredAt, lastSyntheticJiggleAt: lastJiggle)
                }
                return
            }
        }

        // Smart Mouse Jiggle: show the nudge countdown and fire the nudge just
        // before macOS display sleep.
        if usesJiggleStrategy {
            let thresholdSeconds = effectiveJiggleThresholdSeconds()
            let remaining = max(0, Int(ceil(Double(thresholdSeconds) - idle)))
            if remaining != nextJiggleInSeconds {
                nextJiggleInSeconds = remaining
            }
            if idle >= Double(thresholdSeconds) {
                performTinyMouseJiggle()
                lastSyntheticJiggleAt = Date()
                jiggleCount += 1
                DeveloperEventLog.shared.record(.keepAwake, "Smart mouse jiggle triggered", detail: "count: \(jiggleCount)")
            }
        }
    }

    private var usesJiggleStrategy: Bool {
        config.strategy == .smartMouseJiggle || config.strategy == .both
    }

    private func syncTickTimer() {
        tickTimer?.invalidate()
        tickTimer = nil
        let needsTimer = isAwakeActive && ((activePresetMinutes ?? 0) > 0 || usesJiggleStrategy)
        guard needsTimer else { return }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickActiveSession()
            }
        }
        // Populate the display immediately instead of waiting one interval.
        tickActiveSession()
    }

    private func startPowerInfoRefreshTimer() {
        powerInfoRefreshTimer?.invalidate()
        powerInfoRefreshTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshMacSleepSettings()
            }
        }
    }

    func refreshMacSleepSettings() {
        guard !isRefreshingPowerInfo else { return }
        isRefreshingPowerInfo = true
        Task.detached(priority: .utility) {
            let currentOut = Self.runPmset(["-g"])
            let customOut = Self.runPmset(["-g", "custom"])
            let parsed = Self.parsePmset(currentOutput: currentOut, customOutput: customOut)
            await MainActor.run {
                self.powerInfo = parsed
                self.isRefreshingPowerInfo = false
            }
        }
    }

    nonisolated static func parsePmset(currentOutput: String, customOutput: String) -> MacPowerSleepInfo {
        var info = MacPowerSleepInfo()

        for line in currentOutput.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("displaysleep"),
               let val = extractLeadingInt(from: trimmed.dropFirst("displaysleep".count)) {
                info.activeDisplaySleepMinutes = val
            }
        }

        enum Section { case none, battery, ac }
        var section: Section = .none
        for line in customOutput.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Battery Power:") {
                section = .battery
            } else if trimmed.hasPrefix("AC Power:") {
                section = .ac
            } else if trimmed.hasPrefix("displaysleep"),
                      let val = extractLeadingInt(from: trimmed.dropFirst("displaysleep".count)) {
                switch section {
                case .battery: info.batteryDisplaySleepMinutes = val
                case .ac: info.acDisplaySleepMinutes = val
                case .none: break
                }
            }
        }
        return info
    }

    private nonisolated static func extractLeadingInt(from slice: Substring) -> Int? {
        let parts = slice.trimmingCharacters(in: .whitespaces).split(whereSeparator: { !$0.isNumber })
        guard let first = parts.first else { return nil }
        return Int(first)
    }

    private nonisolated static func runPmset(_ args: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            try? pipe.fileHandleForWriting.close()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }

    func makeSettingsView() -> AnyView {
        AnyView(KeepAwakeSettingsView(module: self))
    }

    private func applyActiveStrategy() {
        releaseAssertion()

        switch config.strategy {
        case .powerAssertion:
            acquireAssertion()
            nextJiggleInSeconds = nil
        case .smartMouseJiggle:
            nextJiggleInSeconds = nil
        case .both:
            acquireAssertion()
        }
        syncTickTimer()
    }

    private func acquireAssertion() {
        let assertionType: CFString = config.preventDisplaySleep
            ? kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
            : kIOPMAssertionTypePreventUserIdleSystemSleep as CFString

        var id: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            assertionType,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Toolbox Keep Awake" as CFString,
            &id
        )

        if status == kIOReturnSuccess {
            assertionID = id
            hasAssertion = true
            DeveloperEventLog.shared.record(
                .keepAwake,
                "IOPMAssertion acquired",
                detail: config.preventDisplaySleep ? "PreventUserIdleDisplaySleep" : "PreventUserIdleSystemSleep"
            )
        } else {
            NSLog("Toolbox: IOPMAssertionCreateWithName failed with \(status)")
        }
    }

    private func releaseAssertion() {
        if hasAssertion {
            IOPMAssertionRelease(assertionID)
            hasAssertion = false
            assertionID = 0
            DeveloperEventLog.shared.record(.keepAwake, "IOPMAssertion released")
        }
    }

    func effectiveJiggleThresholdSeconds() -> Int {
        let lead = max(5, config.jiggleLeadSeconds)
        if let mins = powerInfo.activeDisplaySleepMinutes, mins > 0 {
            let sleepSecs = mins * 60
            return max(15, sleepSecs - lead)
        }
        return max(15, config.fallbackJiggleIntervalSeconds)
    }

    private nonisolated static func userIdleSeconds() -> TimeInterval {
        let eventTypes: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]
        let times = eventTypes.map {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0)
        }
        return times.min() ?? 0
    }

    private func performTinyMouseJiggle() {
        guard let currentPos = CGEvent(source: nil)?.location else { return }
        let nudged = CGPoint(x: currentPos.x + 1, y: currentPos.y)
        let source = CGEventSource(stateID: .hidSystemState)
        CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: nudged, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: currentPos, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    private func registerHotKey() {
        HotKeyManager.shared.register(name: hotKeyName, shortcut: config.shortcut) { [weak self] in
            self?.toggle()
        }
    }
}
