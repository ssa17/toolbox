import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import os

enum CallActionKind: String, Equatable, Sendable {
    case mic
    case video

    var label: String {
        switch self {
        case .mic: return "Mic"
        case .video: return "Video"
        }
    }
}

struct RunningCallAppSnapshot: Equatable, Sendable {
    let bundleIdentifier: String
    let pid: pid_t
    let windowTitles: [String]
    let hasActiveCallControl: Bool?
    let hasActiveAudioInput: Bool

    init(
        bundleIdentifier: String,
        pid: pid_t,
        windowTitles: [String],
        hasActiveCallControl: Bool? = nil,
        hasActiveAudioInput: Bool = false
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.pid = pid
        self.windowTitles = windowTitles
        self.hasActiveCallControl = hasActiveCallControl
        self.hasActiveAudioInput = hasActiveAudioInput
    }

    /// The app is in a call as far as Toolbox can tell: it captures the mic, owns the call session,
    /// or showed call buttons that `CallSessionEvidence` accepted.
    var hasCallEvidence: Bool { hasActiveAudioInput || hasActiveCallControl == true }
}

enum CallRemapDecision: Equatable, Sendable {
    case passThrough
    case passThroughWithHardwareSync(action: CallActionKind)
    case globalHardwareOnly(action: CallActionKind)
    case remap(
        action: CallActionKind,
        targetApp: CallAppShortcutMapping,
        targetPID: pid_t?,
        targetShortcut: ShortcutSpec,
        requiresBriefFocusRestore: Bool
    )
}

enum AXMenuTriggerOutcome: Equatable, Sendable {
    case pressed
    case menuItemDisabled
    case notFound
}

struct SimulatedCallContext: Equatable, Sendable {
    let frontmostBundleID: String?
    let frontmostPID: pid_t?
    let frontmostWindowTitle: String?
    let runningApps: [RunningCallAppSnapshot]
    let simulateAccessibilityGranted: Bool
    let osMuteShortcut: ShortcutSpec
}

/// Context-aware background `CGEventTap` that translates the user's unified
/// Mic / Video shortcuts into each enabled call app's native shortcut without
/// interfering with other applications.
final class CallShortcutRemapper: @unchecked Sendable {
    static let syntheticEventTag: Int64 = 0x544C4258 // 'TLBX'

    private static let enhancedAccessibilityBundleIDs: Set<String> = ["com.microsoft.teams2"]
    nonisolated private static let enhancedAccessibilityPIDs = OSAllocatedUnfairLock<[pid_t: String]>(initialState: [:])

    private let lifecycleLock = NSLock()
    private let stateLock = NSLock()
    private let dispatchQueue = DispatchQueue(label: "app.toolbox.call-shortcut-dispatch", qos: .userInteractive)
    private let contextRefreshQueue = DispatchQueue(label: "app.toolbox.call-context-refresh", qos: .utility)

    private var isActive = false
    private var micShortcut: ShortcutSpec = .none
    private var videoShortcut: ShortcutSpec = .none
    private var overrideScope: CallOverrideScope = .everywhere
    private var mappings: [CallAppShortcutMapping] = CallAppShortcutMapping.defaults

    private var frontmostBundleID: String?
    private var frontmostPID: pid_t?
    private var frontmostWindowTitle: String?
    private var mruAppPIDs: [pid_t] = []
    private var runningSnapshots: [RunningCallAppSnapshot] = []
    private var isCallActivityActive: Bool = false
    private var callSessionOwnerPID: pid_t?
    private var isCameraActive: Bool = false
    private var simulatedContext: SimulatedCallContext?
    private var suppressedKeyUps: Set<UInt16> = []

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var backgroundRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var tapExitSemaphore: DispatchSemaphore?

    private var workspaceObservers: [NSObjectProtocol] = []
    private var windowTitleRefreshTimer: Timer?
    private var workspaceObserverGeneration: UInt64 = 0

    /// Action, target app, its native shortcut, whether it was delivered, the app's mute state read
    /// just before relaying (`nil` if unknown), and the target's PID.
    var onRemapTriggered: (@Sendable (CallActionKind, CallAppShortcutMapping, ShortcutSpec, Bool, Bool?, Bool?, pid_t?) -> Void)?
    var onGlobalActionTriggered: (@Sendable (CallActionKind, Bool) -> Void)?
    var onNativeAppMicShortcutPressed: (@Sendable (CallAppShortcutMapping, pid_t) -> Void)?
    var onSimulatedActionTriggered: (@Sendable (CallActionKind, Bool) -> Void)?

    deinit {
        uninstall()
    }

    var isInstalled: Bool {
        withLock { tap != nil }
    }

    func updateConfiguration(
        micShortcut: ShortcutSpec,
        videoShortcut: ShortcutSpec,
        overrideScope: CallOverrideScope,
        mappings: [CallAppShortcutMapping]
    ) {
        withLock {
            self.micShortcut = micShortcut
            self.videoShortcut = videoShortcut
            self.overrideScope = overrideScope
            self.mappings = mappings
        }
        refreshApplicationContextAsync()
    }

    func updateSimulatedContext(_ context: SimulatedCallContext?) {
        withLock {
            self.simulatedContext = context
        }
    }

    func updateCallActivity(_ active: Bool) {
        let changed = withLock { () -> Bool in
            let didChange = (self.isCallActivityActive != active)
            self.isCallActivityActive = active
            return didChange
        }
        if changed {
            refreshApplicationContextAsync()
        }
    }

    /// Which app owns the live call session and whether the camera is on, so routing applies the
    /// same call-evidence rules as the floating pill.
    func updateCallSessionEvidence(ownerPID: pid_t?, isCameraActive: Bool) {
        let changed = withLock { () -> Bool in
            let didChange = self.callSessionOwnerPID != ownerPID || self.isCameraActive != isCameraActive
            self.callSessionOwnerPID = ownerPID
            self.isCameraActive = isCameraActive
            return didChange
        }
        if changed {
            refreshApplicationContextAsync()
        }
    }

    func refreshContextIfInstalled() {
        if isInstalled {
            refreshApplicationContextAsync()
        }
    }

    @discardableResult
    func install() -> Bool {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }

        uninstallLocked()
        withLock { isActive = true }
        installWorkspaceObserversOnMain()
        refreshApplicationContextAsync()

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
                (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            )
            let selfPtr = Unmanaged.passUnretained(self).toOpaque()
            guard let newTap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let owner = Unmanaged<CallShortcutRemapper>.fromOpaque(userInfo).takeUnretainedValue()
                    return owner.handle(type: type, event: event)
                },
                userInfo: selfPtr
            ) else {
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
        thread.name = "app.toolbox.call-shortcut-tap"
        thread.qualityOfService = .userInteractive

        withLock {
            self.tapThread = thread
            self.tapExitSemaphore = exitSem
        }
        thread.start()
        let didSucceed = EventTapStartState.awaitStartup(semaphore: readySem, startState: startState)

        if !didSucceed {
            _ = exitSem.wait(timeout: .now() + 0.5)
            removeWorkspaceObserversOnMain()
            withLock {
                self.isActive = false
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
        removeWorkspaceObserversOnMain()

        let (currentTap, currentSource, currentRL, currentThread, exitSem) = withLock {
            isActive = false
            suppressedKeyUps.removeAll()
            let values = (tap, runLoopSource, backgroundRunLoop, tapThread, tapExitSemaphore)
            tap = nil
            runLoopSource = nil
            backgroundRunLoop = nil
            tapThread = nil
            tapExitSemaphore = nil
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

    // MARK: - Workspace & Window Context Caching

    private func installWorkspaceObserversOnMain() {
        let gen: UInt64 = withLock {
            workspaceObserverGeneration &+= 1
            return workspaceObserverGeneration
        }
        let setup = { [weak self] in
            guard let self else { return }
            guard self.withLock({ self.workspaceObserverGeneration == gen }) else { return }
            self.removeWorkspaceObserversLockedOnMain()

            let nc = NSWorkspace.shared.notificationCenter
            let names: [NSNotification.Name] = [
                NSWorkspace.didActivateApplicationNotification,
                NSWorkspace.didLaunchApplicationNotification,
                NSWorkspace.didTerminateApplicationNotification
            ]
            for name in names {
                let observer = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    guard let self else { return }
                    if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                        if name == NSWorkspace.didActivateApplicationNotification {
                            self.recordActivatedApp(bundleID: app.bundleIdentifier, pid: app.processIdentifier)
                        } else if name == NSWorkspace.didTerminateApplicationNotification {
                            Self.pruneEnhancedAccessibility(pid: app.processIdentifier)
                        }
                    }
                    self.refreshApplicationContextAsync()
                }
                self.workspaceObservers.append(observer)
            }

            if let front = NSWorkspace.shared.frontmostApplication {
                self.recordActivatedApp(bundleID: front.bundleIdentifier, pid: front.processIdentifier)
            }

            let timer = Timer(timeInterval: 0.9, repeats: true) { [weak self] _ in
                self?.refreshWindowTitlesIfNeeded()
            }
            RunLoop.main.add(timer, forMode: .common)
            self.windowTitleRefreshTimer = timer
        }

        if Thread.isMainThread {
            setup()
        } else {
            DispatchQueue.main.sync(execute: setup)
        }
    }

    private func removeWorkspaceObserversOnMain() {
        let gen: UInt64 = withLock {
            workspaceObserverGeneration &+= 1
            return workspaceObserverGeneration
        }
        if Thread.isMainThread {
            removeWorkspaceObserversLockedOnMain()
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      self.withLock({ self.workspaceObserverGeneration == gen }) else { return }
                self.removeWorkspaceObserversLockedOnMain()
            }
        }
    }

    private func removeWorkspaceObserversLockedOnMain() {
        windowTitleRefreshTimer?.invalidate()
        windowTitleRefreshTimer = nil
        let nc = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            nc.removeObserver(observer)
        }
        workspaceObservers.removeAll()
    }

    private func recordActivatedApp(bundleID: String?, pid: pid_t) {
        withLock {
            if frontmostPID != pid {
                frontmostWindowTitle = nil
            }
            frontmostBundleID = bundleID
            frontmostPID = pid
            mruAppPIDs.removeAll { $0 == pid }
            mruAppPIDs.insert(pid, at: 0)
            if mruAppPIDs.count > 40 {
                mruAppPIDs.removeLast(mruAppPIDs.count - 40)
            }
        }
    }

    private func refreshWindowTitlesIfNeeded() {
        let shouldRefresh = withLock {
            guard isActive else { return false }
            let gatedMappings = mappings.filter {
                $0.enabled && !($0.requiredWindowTitleSubstring ?? "").isEmpty
            }
            guard !gatedMappings.isEmpty else { return false }
            if let frontmostBundleID,
               gatedMappings.contains(where: { $0.matches(bundleID: frontmostBundleID) }) {
                return true
            }
            if overrideScope == .activeOrRunningBackground {
                return runningSnapshots.contains { snap in
                    gatedMappings.contains { $0.matches(bundleID: snap.bundleIdentifier) }
                }
            }
            return false
        }
        if shouldRefresh {
            refreshApplicationContextAsync()
        }
    }

    private func refreshApplicationContextAsync() {
        let snapshotData: (
            mappings: [CallAppShortcutMapping],
            mru: [pid_t],
            callActive: Bool,
            sessionOwnerPID: pid_t?,
            cameraActive: Bool
        ) = withLock {
            (mappings, mruAppPIDs, isCallActivityActive, callSessionOwnerPID, isCameraActive)
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let front = NSWorkspace.shared.frontmostApplication
            let frontBundle = front?.bundleIdentifier
            let frontPID = front?.processIdentifier
            let running = NSWorkspace.shared.runningApplications.compactMap { app -> (bundleID: String, pid: pid_t)? in
                guard let bundleID = app.bundleIdentifier, !app.isTerminated else { return nil }
                return (bundleID, app.processIdentifier)
            }

            self.contextRefreshQueue.async { [weak self] in
                guard let self else { return }
                let enabledMappings = snapshotData.mappings.filter(\.enabled)
                let frontTitle = Self.frontmostWindowTitleIfNeeded(
                    frontPID: frontPID,
                    frontBundle: frontBundle,
                    enabledMappings: enabledMappings
                )
                let mruOrder = Dictionary(uniqueKeysWithValues: snapshotData.mru.enumerated().map { ($1, $0) })
                let callSnapshots = Self.buildRunningCallAppSnapshots(
                    runningApps: running,
                    enabledMappings: enabledMappings,
                    frontmostPID: frontPID,
                    mruOrder: mruOrder,
                    isCallActivityActive: snapshotData.callActive,
                    sessionOwnerPID: snapshotData.sessionOwnerPID,
                    isCameraActive: snapshotData.cameraActive,
                    probeAX: true
                )

                self.withLock {
                    self.frontmostBundleID = frontBundle
                    self.frontmostPID = frontPID
                    self.frontmostWindowTitle = frontTitle
                    self.runningSnapshots = callSnapshots
                }
            }
        }
    }

    static func frontmostWindowTitleIfNeeded(
        frontPID: pid_t?,
        frontBundle: String?,
        enabledMappings: [CallAppShortcutMapping]
    ) -> String? {
        guard let frontPID,
              let frontBundle,
              enabledMappings.contains(where: { $0.matches(bundleID: frontBundle) && !($0.requiredWindowTitleSubstring ?? "").isEmpty }) else {
            return nil
        }
        return focusedWindowTitle(for: frontPID) ?? allWindowTitles(for: frontPID).first
    }

    static func buildRunningCallAppSnapshots(
        runningApps: [(bundleID: String, pid: pid_t)],
        enabledMappings: [CallAppShortcutMapping],
        frontmostPID: pid_t?,
        mruOrder: [pid_t: Int],
        isCallActivityActive: Bool,
        sessionOwnerPID: pid_t? = nil,
        isCameraActive: Bool = false,
        probeAX: Bool
    ) -> [RunningCallAppSnapshot] {
        let micCaptures = CoreAudioController.activeInputProcessCaptures()
        var snapshots: [RunningCallAppSnapshot] = []
        for app in runningApps {
            let matchingMappings = enabledMappings.filter { $0.matches(bundleID: app.bundleID) }
            guard !matchingMappings.isEmpty else { continue }
            let needsTitles = matchingMappings.contains { !($0.requiredWindowTitleSubstring ?? "").isEmpty }
            let titles = needsTitles ? allWindowTitles(for: app.pid) : []
            let micAttribution = CallSessionEvidence.micAttribution(
                candidatePID: app.pid,
                candidateBundleID: app.bundleID,
                captures: micCaptures
            )
            let hasAudioInput = micAttribution == .candidate
            let isSessionOwner = sessionOwnerPID == app.pid
            let matchingTitleNeedles = matchingMappings
                .filter { passesWindowTitleGate(mapping: $0, titles: titles) }
                .compactMap { mapping -> String? in
                    let trimmed = mapping.requiredWindowTitleSubstring?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    return trimmed.isEmpty ? nil : trimmed
                }
            let passesAnyGate = matchingMappings.contains { passesWindowTitleGate(mapping: $0, titles: titles) }
            // Call buttons only mark a background app as in a call when they could count as evidence:
            // stray "Mute" buttons in an idle Slack used to pull the mic shortcut away from muting the mic.
            let controlsCouldCount = CallSessionEvidence.mayOpenSession(
                passedWindowTitleGate: !matchingTitleNeedles.isEmpty,
                micAttribution: micAttribution,
                isCameraActive: isCameraActive
            )
            let shouldProbeAX = probeAX
                && passesAnyGate
                && controlsCouldCount
                && !isSessionOwner
                && (!isCallActivityActive || runningApps.count > 1)
                && !hasAudioInput
                // The frontmost app needs evidence too (see `isIdleFrontmostCallApp`), but a
                // title-gated one (Meet) is routed on its window title, so it is not scanned here.
                && (app.pid != frontmostPID || matchingTitleNeedles.isEmpty)
                && PermissionsManager.isProcessTrusted()
            let hasControl: Bool? = isSessionOwner
                ? true
                : shouldProbeAX
                    ? inspectCallAppState(pid: app.pid, requiredWindowTitleSubstring: matchingTitleNeedles.first).hasActiveControl
                    : nil
            snapshots.append(RunningCallAppSnapshot(
                bundleIdentifier: app.bundleID,
                pid: app.pid,
                windowTitles: titles,
                hasActiveCallControl: hasControl,
                hasActiveAudioInput: hasAudioInput
            ))
        }

        snapshots.sort { lhs, rhs in
            let lRank = mruOrder[lhs.pid] ?? Int.max
            let rRank = mruOrder[rhs.pid] ?? Int.max
            return lRank < rRank
        }
        return snapshots
    }

    /// Unified target resolution for both shortcut dispatch and UI/pill status previews.
    /// Frontmost call apps and apps actively owning a call stream block fallback to idle background apps
    /// even when their shortcut for `action` (e.g., Slack `.video`) is empty.
    private static func resolveCallTarget(
        action: CallActionKind,
        overrideScope: CallOverrideScope,
        mappings: [CallAppShortcutMapping],
        frontmostBundleID: String?,
        frontmostPID: pid_t?,
        frontmostWindowTitle: String?,
        runningApps: [RunningCallAppSnapshot],
        isCallActivityActive: Bool
    ) -> (app: CallAppShortcutMapping, pid: pid_t?, shortcut: ShortcutSpec, requiresBriefFocusRestore: Bool)? {
        let enabledMappings = mappings.filter(\.enabled)

        // 1. Check frontmost app across all enabled call apps first.
        if let frontmostBundleID {
            for mapping in enabledMappings where mapping.matches(bundleID: frontmostBundleID) {
                if action == .mic,
                   isIdleFrontmostCallApp(mapping: mapping, frontmostPID: frontmostPID, runningApps: runningApps) {
                    // Sending the mic shortcut to an idle app (Slack with no huddle) does nothing, yet
                    // would report "Mic Muted". Skip it: a call in another app or the global mic mute
                    // wins. The video shortcut still goes to the app (a pre-join lobby has no other way).
                    continue
                }
                if passesWindowTitleGate(mapping: mapping, titles: frontmostWindowTitle.map { [$0] } ?? []) {
                    let targetShortcut = (action == .mic) ? mapping.micShortcut : mapping.videoShortcut
                    guard !targetShortcut.isEmpty else { return nil }
                    return (mapping, frontmostPID, targetShortcut, false)
                }
            }
        }

        // 2. Background call app routing
        guard overrideScope != .activeCallAppOnly else {
            return nil
        }

        let activeCallApps = runningApps.filter(\.hasCallEvidence)
        let candidateApps: [RunningCallAppSnapshot]
        if !activeCallApps.isEmpty {
            candidateApps = activeCallApps
        } else if isCallActivityActive {
            candidateApps = runningApps
        } else {
            return nil
        }

        for app in candidateApps {
            let isAlreadyFrontmost = (app.pid == frontmostPID)
            for mapping in enabledMappings where mapping.matches(bundleID: app.bundleIdentifier) {
                guard passesWindowTitleGate(mapping: mapping, titles: app.windowTitles) else {
                    continue
                }
                let targetShortcut = (action == .mic) ? mapping.micShortcut : mapping.videoShortcut
                guard !targetShortcut.isEmpty else { return nil }
                return (mapping, app.pid, targetShortcut, !isAlreadyFrontmost && mapping.allowBriefFocusRestore)
            }
        }
        return nil
    }

    /// The frontmost app matches a call mapping but has no call: no mic capture, no call session, and
    /// no title gate (Google Meet's "Meet" window title is its own evidence). Without a snapshot for the
    /// frontmost app there is nothing to go on, so it keeps receiving the shortcut.
    static func isIdleFrontmostCallApp(
        mapping: CallAppShortcutMapping,
        frontmostPID: pid_t?,
        runningApps: [RunningCallAppSnapshot]
    ) -> Bool {
        let titleNeedle = mapping.requiredWindowTitleSubstring?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard titleNeedle.isEmpty,
              let frontmostPID,
              let snapshot = runningApps.first(where: { $0.pid == frontmostPID }) else {
            return false
        }
        return !snapshot.hasCallEvidence
    }

    /// Returns the call app and native shortcut that would receive `action` right now.
    static func resolveTargetPreview(
        action: CallActionKind,
        overrideScope: CallOverrideScope,
        mappings: [CallAppShortcutMapping],
        frontmostBundleID: String?,
        frontmostPID: pid_t?,
        frontmostWindowTitle: String?,
        runningApps: [RunningCallAppSnapshot],
        isCallActivityActive: Bool = true
    ) -> (app: CallAppShortcutMapping, pid: pid_t?, shortcut: ShortcutSpec, requiresBriefFocusRestore: Bool)? {
        resolveCallTarget(
            action: action,
            overrideScope: overrideScope,
            mappings: mappings,
            frontmostBundleID: frontmostBundleID,
            frontmostPID: frontmostPID,
            frontmostWindowTitle: frontmostWindowTitle,
            runningApps: runningApps,
            isCallActivityActive: isCallActivityActive
        )
    }

    func currentTargetSummary(for action: CallActionKind) -> (appName: String, pid: pid_t?, shortcut: ShortcutSpec)? {
        let state = withLock {
            (
                overrideScope: overrideScope,
                mappings: mappings,
                frontBundle: frontmostBundleID,
                frontPID: frontmostPID,
                frontTitle: frontmostWindowTitle,
                running: runningSnapshots,
                callActive: isCallActivityActive
            )
        }
        guard let target = Self.resolveTargetPreview(
            action: action,
            overrideScope: state.overrideScope,
            mappings: state.mappings,
            frontmostBundleID: state.frontBundle,
            frontmostPID: state.frontPID,
            frontmostWindowTitle: state.frontTitle,
            runningApps: state.running,
            isCallActivityActive: state.callActive
        ) else {
            return nil
        }
        return (target.app.appName, target.pid, target.shortcut)
    }

    @discardableResult
    func triggerManualAction(
        _ action: CallActionKind,
        mappings: [CallAppShortcutMapping],
        overrideScope: CallOverrideScope,
        isCallActivityActive: Bool = true
    ) -> Bool {
        let front = NSWorkspace.shared.frontmostApplication
        let frontBundle = front?.bundleIdentifier
        let frontPID = front?.processIdentifier
        let enabledMappings = mappings.filter(\.enabled)
        let frontTitle = Self.frontmostWindowTitleIfNeeded(
            frontPID: frontPID,
            frontBundle: frontBundle,
            enabledMappings: enabledMappings
        )

        let (stateMru, sessionOwnerPID, cameraActive) = withLock { (mruAppPIDs, callSessionOwnerPID, isCameraActive) }
        let mruOrder = Dictionary(uniqueKeysWithValues: stateMru.enumerated().map { ($1, $0) })
        let matchedRunning: [(bundleID: String, pid: pid_t)] = NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated,
                  let bid = app.bundleIdentifier,
                  enabledMappings.contains(where: { $0.matches(bundleID: bid) }) else {
                return nil
            }
            return (bid, app.processIdentifier)
        }
        let snapshots = Self.buildRunningCallAppSnapshots(
            runningApps: matchedRunning,
            enabledMappings: enabledMappings,
            frontmostPID: frontPID,
            mruOrder: mruOrder,
            isCallActivityActive: isCallActivityActive,
            sessionOwnerPID: sessionOwnerPID,
            isCameraActive: cameraActive,
            probeAX: true
        )

        guard let resolved = Self.resolveTargetPreview(
            action: action,
            overrideScope: overrideScope,
            mappings: mappings,
            frontmostBundleID: frontBundle,
            frontmostPID: frontPID,
            frontmostWindowTitle: frontTitle,
            runningApps: snapshots,
            isCallActivityActive: isCallActivityActive
        ) else {
            return false
        }

        dispatchRemappedShortcut(
            action: action,
            targetApp: resolved.app,
            targetPID: resolved.pid,
            targetShortcut: resolved.shortcut,
            requiresBriefFocusRestore: resolved.requiresBriefFocusRestore
        )
        return true
    }

    // MARK: - Event Tap Handling & Pure Decision Engine

    /// Internal (not private) so self-tests can drive it with synthesized events.
    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let (shouldRearm, currentTap) = withLock { (isActive, tap) }
            if shouldRearm, PermissionsManager.shouldRearmEventTap(for: type), let currentTap {
                CGEvent.tapEnable(tap: currentTap, enable: true)
            } else {
                Task { @MainActor in
                    PermissionsManager.shared.refresh()
                }
            }
            return Unmanaged.passUnretained(event)
        }

        let userData = event.getIntegerValueField(.eventSourceUserData)
        if userData == Self.syntheticEventTag {
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))

        if type == .keyUp {
            let shouldSuppressKeyUp = withLock { suppressedKeyUps.remove(keyCode) != nil }
            return shouldSuppressKeyUp ? nil : Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        // A shortcut recorder is listening: let it see the raw keypress instead of toggling mic/video.
        if HotKeyManager.isSuspendedForRecordingSnapshot() {
            return Unmanaged.passUnretained(event)
        }

        let modifiers = Self.modifiers(from: event.flags)

        let state = withLock {
            (
                micShortcut: micShortcut,
                videoShortcut: videoShortcut,
                overrideScope: overrideScope,
                mappings: mappings,
                frontBundle: frontmostBundleID,
                frontPID: frontmostPID,
                frontTitle: frontmostWindowTitle,
                running: runningSnapshots,
                callActive: isCallActivityActive,
                simulated: simulatedContext
            )
        }

        if let sim = state.simulated {
            if Self.matchesShortcut(keyCode: keyCode, modifiers: modifiers, shortcut: sim.osMuteShortcut) {
                withLock { _ = suppressedKeyUps.insert(keyCode) }
                let cb = onSimulatedActionTriggered
                DispatchQueue.main.async {
                    cb?(.mic, true)
                }
                return nil
            }

            let matchedAction: CallActionKind? = {
                if Self.matchesShortcut(keyCode: keyCode, modifiers: modifiers, shortcut: state.micShortcut) {
                    return .mic
                }
                if Self.matchesShortcut(keyCode: keyCode, modifiers: modifiers, shortcut: state.videoShortcut) {
                    return .video
                }
                return nil
            }()

            guard let matchedAction else {
                return Unmanaged.passUnretained(event)
            }

            let decision = Self.resolveDecision(
                keyCode: keyCode,
                modifiers: modifiers,
                eventUserData: userData,
                micShortcut: state.micShortcut,
                videoShortcut: state.videoShortcut,
                overrideScope: state.overrideScope,
                mappings: state.mappings,
                frontmostBundleID: sim.frontmostBundleID,
                frontmostPID: sim.frontmostPID,
                frontmostWindowTitle: sim.frontmostWindowTitle,
                runningApps: sim.runningApps
            )

            switch decision {
            case .passThrough:
                let cb = onSimulatedActionTriggered
                DispatchQueue.main.async {
                    cb?(matchedAction, false)
                }
                return Unmanaged.passUnretained(event)

            case .passThroughWithHardwareSync, .globalHardwareOnly, .remap:
                withLock { _ = suppressedKeyUps.insert(keyCode) }
                let cb = onSimulatedActionTriggered
                DispatchQueue.main.async {
                    cb?(matchedAction, true)
                }
                return nil
            }
        }

        let decision = Self.resolveDecision(
            keyCode: keyCode,
            modifiers: modifiers,
            eventUserData: userData,
            micShortcut: state.micShortcut,
            videoShortcut: state.videoShortcut,
            overrideScope: state.overrideScope,
            mappings: state.mappings,
            frontmostBundleID: state.frontBundle,
            frontmostPID: state.frontPID,
            frontmostWindowTitle: state.frontTitle,
            runningApps: state.running,
            isCallActivityActive: state.callActive
        )

        switch decision {
        case .passThrough:
            if let frontBundle = state.frontBundle,
               let frontPID = state.frontPID,
               let nativeMapping = state.mappings.first(where: {
                   $0.enabled && $0.matches(bundleID: frontBundle) &&
                   Self.matchesShortcut(keyCode: keyCode, modifiers: modifiers, shortcut: $0.micShortcut)
               }) {
                let nativeCB = onNativeAppMicShortcutPressed
                DispatchQueue.main.async {
                    nativeCB?(nativeMapping, frontPID)
                }
            }
            return Unmanaged.passUnretained(event)

        case .passThroughWithHardwareSync(let action):
            let cb = onGlobalActionTriggered
            DispatchQueue.main.async {
                cb?(action, true)
            }
            return Unmanaged.passUnretained(event)

        case .globalHardwareOnly(let action):
            withLock { _ = suppressedKeyUps.insert(keyCode) }
            let cb = onGlobalActionTriggered
            DispatchQueue.main.async {
                cb?(action, false)
            }
            return nil

        case .remap(let action, let targetApp, let targetPID, let targetShortcut, let requiresFocusRestore):
            withLock { _ = suppressedKeyUps.insert(keyCode) }
            dispatchRemappedShortcut(
                action: action,
                targetApp: targetApp,
                targetPID: targetPID,
                targetShortcut: targetShortcut,
                requiresBriefFocusRestore: requiresFocusRestore
            )
            return nil
        }
    }

    /// Pure, deterministic routing decision used by both the live `CGEventTap` and self-tests.
    static func resolveDecision(
        keyCode: UInt16,
        modifiers: [KeyModifier],
        eventUserData: Int64,
        micShortcut: ShortcutSpec,
        videoShortcut: ShortcutSpec,
        overrideScope: CallOverrideScope,
        mappings: [CallAppShortcutMapping],
        frontmostBundleID: String?,
        frontmostPID: pid_t?,
        frontmostWindowTitle: String?,
        runningApps: [RunningCallAppSnapshot],
        isCallActivityActive: Bool = true
    ) -> CallRemapDecision {
        if eventUserData == syntheticEventTag {
            return .passThrough
        }

        let matchedAction: CallActionKind? = {
            if matchesShortcut(keyCode: keyCode, modifiers: modifiers, shortcut: micShortcut) {
                return .mic
            }
            if matchesShortcut(keyCode: keyCode, modifiers: modifiers, shortcut: videoShortcut) {
                return .video
            }
            return nil
        }()

        guard let action = matchedAction else {
            return .passThrough
        }

        let userShortcut = (action == .mic) ? micShortcut : videoShortcut
        if let resolved = resolveCallTarget(
            action: action,
            overrideScope: overrideScope,
            mappings: mappings,
            frontmostBundleID: frontmostBundleID,
            frontmostPID: frontmostPID,
            frontmostWindowTitle: frontmostWindowTitle,
            runningApps: runningApps,
            isCallActivityActive: isCallActivityActive
        ) {
            let isAlreadyFrontmost = (resolved.pid == frontmostPID) && !resolved.requiresBriefFocusRestore
            if isAlreadyFrontmost && resolved.shortcut == userShortcut {
                if overrideScope == .everywhere && action == .mic {
                    return .passThroughWithHardwareSync(action: .mic)
                }
                return .passThrough
            }
            return .remap(
                action: action,
                targetApp: resolved.app,
                targetPID: resolved.pid,
                targetShortcut: resolved.shortcut,
                requiresBriefFocusRestore: resolved.requiresBriefFocusRestore
            )
        }

        if overrideScope == .everywhere {
            return .globalHardwareOnly(action: action)
        }

        return .passThrough
    }

    static func matchesShortcut(keyCode: UInt16, modifiers: [KeyModifier], shortcut: ShortcutSpec) -> Bool {
        guard !shortcut.isEmpty, let expectedCode = shortcut.carbonKeyCode else {
            return false
        }
        return UInt32(keyCode) == expectedCode && Set(modifiers) == Set(shortcut.modifiers)
    }

    static func modifiers(from flags: CGEventFlags) -> [KeyModifier] {
        var result: [KeyModifier] = []
        if flags.contains(.maskControl) { result.append(.control) }
        if flags.contains(.maskAlternate) { result.append(.option) }
        if flags.contains(.maskShift) { result.append(.shift) }
        if flags.contains(.maskCommand) { result.append(.command) }
        return result
    }

    static func cgEventFlags(for modifiers: [KeyModifier]) -> CGEventFlags {
        var flags: CGEventFlags = []
        for mod in modifiers {
            switch mod {
            case .command: flags.insert(.maskCommand)
            case .option: flags.insert(.maskAlternate)
            case .control: flags.insert(.maskControl)
            case .shift: flags.insert(.maskShift)
            }
        }
        return flags
    }

    private static func passesWindowTitleGate(mapping: CallAppShortcutMapping, titles: [String]) -> Bool {
        guard let needle = mapping.requiredWindowTitleSubstring?.trimmingCharacters(in: .whitespacesAndNewlines),
              !needle.isEmpty else {
            return true
        }
        return titles.contains { $0.localizedCaseInsensitiveContains(needle) }
    }

    private static let browserBundleIDs: Set<String> = [
        "com.google.chrome",
        "com.google.chrome.canary",
        "company.thebrowser.browser",
        "com.apple.safari",
        "com.apple.safaritechnologypreview",
        "com.brave.browser",
        "com.microsoft.edgemac",
        "org.mozilla.firefox",
        "com.vivaldi.vivaldi",
        "com.operasoftware.opera",
        "com.kagi.kagimacos",
        "app.zen-browser.zen"
    ]

    static func isBrowserBundleID(_ bundleID: String?) -> Bool {
        guard let bid = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !bid.isEmpty else {
            return false
        }
        return browserBundleIDs.contains(bid)
    }

    static func isBrowserMapping(_ mapping: CallAppShortcutMapping) -> Bool {
        if !(mapping.requiredWindowTitleSubstring ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return mapping.bundleIdentifiers.contains { isBrowserBundleID($0) }
    }

    private static func isBrowserProcess(pid: pid_t) -> Bool {
        isBrowserBundleID(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
    }

    // MARK: - Synthetic Shortcut Relay

    private func dispatchRemappedShortcut(
        action: CallActionKind,
        targetApp: CallAppShortcutMapping,
        targetPID: pid_t?,
        targetShortcut: ShortcutSpec,
        requiresBriefFocusRestore: Bool
    ) {
        guard let targetKeyCode = targetShortcut.carbonKeyCode else { return }
        let targetFlags = Self.cgEventFlags(for: targetShortcut.modifiers)
        let callback = onRemapTriggered
        let isBrowserTarget = Self.isBrowserMapping(targetApp)

        dispatchQueue.async {
            let preRelayAppMuted: Bool? = {
                guard action == .mic, let pid = targetPID else { return nil }
                return Self.inspectCallAppMuteState(
                    pid: pid,
                    requiredWindowTitleSubstring: targetApp.requiredWindowTitleSubstring
                )
            }()
            let preRelayAppVideoOn: Bool? = {
                guard action == .video, let pid = targetPID else { return nil }
                return Self.inspectCallAppVideoState(
                    pid: pid,
                    requiredWindowTitleSubstring: targetApp.requiredWindowTitleSubstring
                )
            }()

            if let pid = targetPID {
                if isBrowserTarget {
                    // Browser-hosted web calls (e.g. Google Meet): never press browser AXMenuBar items
                    // because Cmd+D is Bookmark This Tab and Cmd+E is Use Selection for Find.
                    // Prefer pressing the in-page web call button inside AXWebArea (works silently in
                    // the background without stealing focus or triggering Omnibox Cmd+D bookmarks).
                    if Self.pressInPageCallButton(
                        pid: pid,
                        action: action,
                        requiredTitleSubstring: targetApp.requiredWindowTitleSubstring
                    ) {
                        DispatchQueue.main.async {
                            callback?(action, targetApp, targetShortcut, true, preRelayAppMuted, preRelayAppVideoOn, targetPID)
                        }
                        return
                    }
                } else {
                    // Prefer direct AX menu item invocation for verified call controls in native Mac apps
                    // (FaceTime, Zoom, etc.): triggers silently without focus disruption when enabled,
                    // and avoids error beeps/focus flash when the call menu item is disabled outside a call.
                    switch Self.inspectOrPressMenuItem(
                        pid: pid,
                        shortcut: targetShortcut,
                        action: action,
                        performPress: true
                    ) {
                    case .pressed:
                        DispatchQueue.main.async {
                            callback?(action, targetApp, targetShortcut, true, preRelayAppMuted, preRelayAppVideoOn, targetPID)
                        }
                        return
                    case .menuItemDisabled:
                        DispatchQueue.main.async {
                            callback?(action, targetApp, targetShortcut, false, preRelayAppMuted, preRelayAppVideoOn, targetPID)
                        }
                        return
                    case .notFound:
                        break
                    }
                }
            }

            if requiresBriefFocusRestore, let pid = targetPID {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        let previousApp = NSWorkspace.shared.frontmostApplication
                        Self.activateApplicationForRelay(
                            pid: pid,
                            requiredTitleSubstring: targetApp.requiredWindowTitleSubstring
                        )
                        self.waitUntilFrontmostAndDispatch(
                            targetPID: pid,
                            previousApp: previousApp,
                            attemptsRemaining: 14,
                            keyCode: CGKeyCode(targetKeyCode),
                            flags: targetFlags,
                            action: action,
                            targetApp: targetApp,
                            targetShortcut: targetShortcut,
                            preRelayAppMuted: preRelayAppMuted,
                            preRelayAppVideoOn: preRelayAppVideoOn,
                            callback: callback
                        )
                    }
                }
                return
            }

            let frontPIDSnapshot = self.withLock { self.frontmostPID }
            if let pid = targetPID {
                var needsSettleDelay = false
                if let titleNeedle = targetApp.requiredWindowTitleSubstring, !titleNeedle.isEmpty {
                    needsSettleDelay = Self.raiseMatchingWindowIfNeeded(pid: pid, titleSubstring: titleNeedle)
                } else {
                    Self.raiseCallWindowIfNeeded(pid: pid)
                }
                if isBrowserTarget,
                   Self.focusWebAreaIfNeeded(pid: pid, requiredTitleSubstring: targetApp.requiredWindowTitleSubstring) {
                    needsSettleDelay = true
                }
                if needsSettleDelay {
                    usleep(22_000)
                }
            }
            if let pid = targetPID, frontPIDSnapshot != pid {
                Self.postKeyCombo(keyCode: CGKeyCode(targetKeyCode), flags: targetFlags, targetPID: pid)
            } else {
                Self.postKeyCombo(keyCode: CGKeyCode(targetKeyCode), flags: targetFlags, targetPID: nil)
            }
            DispatchQueue.main.async {
                callback?(action, targetApp, targetShortcut, true, preRelayAppMuted, preRelayAppVideoOn, targetPID)
            }
        }
    }

    @MainActor
    private func waitUntilFrontmostAndDispatch(
        targetPID: pid_t,
        previousApp: NSRunningApplication?,
        attemptsRemaining: Int,
        keyCode: CGKeyCode,
        flags: CGEventFlags,
        action: CallActionKind,
        targetApp: CallAppShortcutMapping,
        targetShortcut: ShortcutSpec,
        preRelayAppMuted: Bool?,
        preRelayAppVideoOn: Bool?,
        callback: (@Sendable (CallActionKind, CallAppShortcutMapping, ShortcutSpec, Bool, Bool?, Bool?, pid_t?) -> Void)?
    ) {
        let isFrontmostNow = (NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID)
        if !isFrontmostNow && attemptsRemaining > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) { [weak self] in
                MainActor.assumeIsolated {
                    self?.waitUntilFrontmostAndDispatch(
                        targetPID: targetPID,
                        previousApp: previousApp,
                        attemptsRemaining: attemptsRemaining - 1,
                        keyCode: keyCode,
                        flags: flags,
                        action: action,
                        targetApp: targetApp,
                        targetShortcut: targetShortcut,
                        preRelayAppMuted: preRelayAppMuted,
                        preRelayAppVideoOn: preRelayAppVideoOn,
                        callback: callback
                    )
                }
            }
            return
        }

        let isBrowserTarget = Self.isBrowserMapping(targetApp)
        // Settle delay so Electron/WebView2/browser web views finish wiring key window focus.
        dispatchQueue.asyncAfter(deadline: .now() + 0.045) {
            if isBrowserTarget,
               Self.focusWebAreaIfNeeded(pid: targetPID, requiredTitleSubstring: targetApp.requiredWindowTitleSubstring) {
                usleep(20_000)
            }
            Self.postKeyCombo(keyCode: keyCode, flags: flags, targetPID: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.115) {
                MainActor.assumeIsolated {
                    if let previousApp, previousApp.processIdentifier != targetPID, !previousApp.isTerminated {
                        NSApp.yieldActivation(to: previousApp)
                        previousApp.activate()
                    }
                    callback?(action, targetApp, targetShortcut, true, preRelayAppMuted, preRelayAppVideoOn, targetPID)
                }
            }
        }
    }

    @MainActor
    private static func activateApplicationForRelay(pid: pid_t, requiredTitleSubstring: String?) {
        if PermissionsManager.isProcessTrustedFast() {
            if let requiredTitleSubstring, !requiredTitleSubstring.isEmpty {
                _ = raiseMatchingWindowIfNeeded(pid: pid, titleSubstring: requiredTitleSubstring)
            } else {
                raiseCallWindowIfNeeded(pid: pid)
            }
            let appElem = AXUIElementCreateApplication(pid)
            AXUIElementSetAttributeValue(appElem, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        }
        if let app = NSRunningApplication(processIdentifier: pid) {
            NSApp.yieldActivation(to: app)
            _ = app.activate()
        }
    }

    private static func raiseCallWindowIfNeeded(pid: pid_t) {
        let appElem = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement],
              windows.count > 1 else {
            return
        }
        for win in windows.prefix(8) {
            var remaining = 120
            if searchWindowForCallControl(
                win,
                targetAction: .mic,
                inWebArea: false,
                requireWebArea: false,
                allowBareMuteWord: true,
                depthRemaining: 8,
                nodeBudget: &remaining
            ).muteState != nil {
                AXUIElementSetAttributeValue(win, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementPerformAction(win, kAXRaiseAction as CFString)
                return
            }
        }
    }

    @discardableResult
    private static func raiseMatchingWindowIfNeeded(pid: pid_t, titleSubstring: String) -> Bool {
        let needle = titleSubstring.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return false }
        let appElem = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else {
            return false
        }
        var focusedWinTitle: String?
        if let focused = focusedWindowTitle(for: pid) {
            focusedWinTitle = focused
        }
        if let focusedWinTitle, focusedWinTitle.localizedCaseInsensitiveContains(needle) {
            return false
        }
        for win in windows.prefix(12) {
            if let title = windowTitle(of: win), title.localizedCaseInsensitiveContains(needle) {
                AXUIElementSetAttributeValue(win, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementPerformAction(win, kAXRaiseAction as CFString)
                return true
            }
        }
        return false
    }

    private static func postKeyCombo(keyCode: CGKeyCode, flags: CGEventFlags, targetPID: pid_t?) {
        // Prefer .cghidEventTap when the target is already frontmost or recently activated,
        // and fall back to process-targeted postToPid when targeting a background process
        // without focus activation so keystrokes never leak into an unrelated active app.
        let source = CGEventSource(stateID: .privateState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
        if let targetPID {
            down.postToPid(targetPID)
            usleep(12_000)
            up.postToPid(targetPID)
        } else {
            down.post(tap: .cghidEventTap)
            usleep(12_000)
            up.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Accessibility Mute State Inspection & Menu Item Lookup

    private static func normalizedControlLabel(_ rawText: String) -> String {
        var text = rawText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Strip trailing keyboard shortcut parentheticals such as "Unmute mic (⌘⇧M)" or "Turn off microphone (⌘ + d)"
        if let parenStart = text.range(of: " ("), text.hasSuffix(")") {
            text = String(text[..<parenStart.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    /// Chromium/WebView2 apps such as the new Microsoft Teams do not expose their web Accessibility
    /// tree through AXManualAccessibility alone; AXEnhancedUserInterface turns it on.
    static func shouldEnableEnhancedWebAccessibility(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !bundleIdentifier.isEmpty else {
            return false
        }
        return enhancedAccessibilityBundleIDs.contains(bundleIdentifier.lowercased())
    }

    /// New Teams names its mic button with a stable DOM/accessibility identifier in addition to its label.
    static func isCallMicControlIdentifier(_ rawText: String) -> Bool {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return text == "microphone-button" || text == "mic-button"
    }

    /// Reads a mic mute state from a control's accessibility value when its label did not classify.
    static func classifyCallMuteControlValue(_ value: Any?) -> Bool? {
        guard let value else { return nil }
        if let boolValue = value as? Bool { return boolValue }
        if let intValue = value as? Int { return intValue != 0 }
        if let stringValue = value as? String {
            return classifyCallMuteControlLabel(stringValue, isMenuItem: false)
        }
        return nil
    }

    private static func pruneEnhancedAccessibility(pid: pid_t) {
        enhancedAccessibilityPIDs.withLock { _ = $0.removeValue(forKey: pid) }
    }

    private static func prepareApplicationAccessibility(pid: pid_t) -> AXUIElement {
        let appElem = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(appElem, "AXManualAccessibility" as CFString, kCFBooleanTrue)

        guard let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
              shouldEnableEnhancedWebAccessibility(bundleIdentifier: bundleID) else {
            return appElem
        }
        if enhancedAccessibilityPIDs.withLock({ $0[pid] == bundleID }) {
            return appElem
        }

        var currentRef: CFTypeRef?
        let readStatus = AXUIElementCopyAttributeValue(appElem, "AXEnhancedUserInterface" as CFString, &currentRef)
        if readStatus == .success && (currentRef as? Bool) == true {
            enhancedAccessibilityPIDs.withLock { _ = $0.updateValue(bundleID, forKey: pid) }
            return appElem
        }
        if AXUIElementSetAttributeValue(appElem, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) == .success {
            enhancedAccessibilityPIDs.withLock { _ = $0.updateValue(bundleID, forKey: pid) }
        }
        return appElem
    }

    /// Classifies a call-app button or menu label into whether the mic is currently muted (`true`)
    /// or live (`false`), returning `nil` for unrelated controls (e.g. "Mute notifications", "Mute all").
    static func classifyCallMuteControlLabel(
        _ rawText: String,
        isMenuItem: Bool = false,
        allowBareMuteWord: Bool = true
    ) -> Bool? {
        let text = normalizedControlLabel(rawText)
        guard !text.isEmpty else { return nil }

        // Things you can mute that are not your own call mic (Slack conversations, Discord servers, players).
        let excludedTerms = [
            "notification", "alert", "chat", "channel", "thread", "tab", "site",
            "speaker", "others", "mute all", "all participants", "participant", "everyone",
            "audience", "incoming", "deafen", "video", "camera", "sound", "ringtone",
            "volume", "bookmark", "install", "permission", "settings",
            "conversation", "message", "mention", "member", "user", "people", "person",
            "server", "category", "workspace", "group", "keyword", "reply", "replies",
            "reaction", "player", "song", "music", "playback"
        ]
        if excludedTerms.contains(where: { text.contains($0) }) {
            return nil
        }

        let unmutePhrases = [
            "unmute mic", "unmute microphone", "unmute audio", "unmute myself", "unmute me",
            "unmute huddle", "turn on mic", "turn on microphone", "turn mic on", "turn microphone on",
            "mic is muted", "microphone is muted", "mic muted", "microphone muted"
        ]
        if (allowBareMuteWord && text == "unmute") || unmutePhrases.contains(where: { containsWholePhrase(text, $0) }) {
            return true
        }
        if isMenuItem && startsWithWord(text, "unmute") {
            return true
        }

        let mutePhrases = [
            "mute mic", "mute microphone", "mute audio", "mute myself", "mute me",
            "mute huddle", "turn off mic", "turn off microphone", "turn mic off", "turn microphone off",
            "mic is on", "microphone is on", "microphone unmuted"
        ]
        if (allowBareMuteWord && text == "mute") || mutePhrases.contains(where: { containsWholePhrase(text, $0) }) {
            return false
        }
        if isMenuItem && startsWithWord(text, "mute") {
            return false
        }

        return nil
    }

    /// `phrase` appears in `text` as whole words: "mute me" matches "mute me" but not "mute messages",
    /// and "mic is on" does not match "comic is on".
    static func containsWholePhrase(_ text: String, _ phrase: String) -> Bool {
        guard !phrase.isEmpty else { return false }
        var searchRange = text.startIndex..<text.endIndex
        while let found = text.range(of: phrase, range: searchRange) {
            let startsCleanly = found.lowerBound == text.startIndex
                || !isWordCharacter(text[text.index(before: found.lowerBound)])
            let endsCleanly = found.upperBound == text.endIndex || !isWordCharacter(text[found.upperBound])
            if startsCleanly && endsCleanly { return true }
            searchRange = text.index(after: found.lowerBound)..<text.endIndex
        }
        return false
    }

    private static func startsWithWord(_ text: String, _ word: String) -> Bool {
        text.hasPrefix(word) && containsWholePhrase(String(text.prefix(word.count + 1)), word)
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    /// Classifies a call-app camera button label into whether the camera is currently active (`true`)
    /// or off (`false`), returning `nil` for unrelated controls (e.g. "Blur background", "Video settings").
    static func classifyCallVideoControlLabel(_ rawText: String) -> Bool? {
        let text = normalizedControlLabel(rawText)
        guard !text.isEmpty else { return nil }

        let excludedTerms = [
            "notification", "alert", "chat", "channel", "thread", "tab", "site",
            "others", "all participants", "participant", "everyone", "audience", "incoming",
            "mic", "microphone", "audio", "preview", "effect", "background", "filter",
            "settings", "layout", "pin", "tile", "blur", "permission", "screen", "share",
            "present", "record", "bookmark", "install"
        ]
        if excludedTerms.contains(where: { text.contains($0) }) {
            return nil
        }

        let turnOffPhrases = [
            "turn off camera", "turn camera off", "stop video", "turn off video", "turn video off",
            "disable camera", "disable video", "camera is on", "video is on"
        ]
        if turnOffPhrases.contains(where: { containsWholePhrase(text, $0) }) {
            return true
        }

        let turnOnPhrases = [
            "turn on camera", "turn camera on", "start video", "turn on video", "turn video on",
            "enable camera", "enable video", "camera is off", "video is off"
        ]
        if turnOnPhrases.contains(where: { containsWholePhrase(text, $0) }) {
            return false
        }

        return nil
    }

    /// Reads the live in-app mic mute state (`true` = muted, `false` = live, `nil` = unknown/no active call)
    /// from an app's menu bar or meeting window Accessibility tree. Call off the CGEventTap thread.
    static func inspectCallAppMuteState(pid: pid_t, requiredWindowTitleSubstring: String? = nil) -> Bool? {
        inspectCallAppState(pid: pid, requiredWindowTitleSubstring: requiredWindowTitleSubstring).isMuted
    }

    /// Reads the live in-app camera state (`true` = camera on, `false` = off, `nil` = unknown)
    /// from the call control label in the app's meeting window. Call off the CGEventTap thread.
    static func inspectCallAppVideoState(
        pid: pid_t,
        requiredWindowTitleSubstring: String? = nil
    ) -> Bool? {
        guard PermissionsManager.isProcessTrusted() else { return nil }
        _ = prepareApplicationAccessibility(pid: pid)
        let titleNeedle = requiredWindowTitleSubstring?.trimmingCharacters(in: .whitespacesAndNewlines)
        let isBrowser = isBrowserProcess(pid: pid)
        let windows = targetWindows(for: pid, requiredTitleSubstring: titleNeedle)
        guard !windows.isEmpty else { return nil }

        var totalBudget = 2400
        for win in windows.prefix(8) {
            var perWindowBudget = min(1200, totalBudget)
            let startBudget = perWindowBudget
            let result = searchWindowForCallControl(
                win,
                targetAction: .video,
                inWebArea: false,
                requireWebArea: isBrowser,
                allowBareMuteWord: false,
                depthRemaining: 32,
                nodeBudget: &perWindowBudget
            )
            if let videoState = result.videoState {
                return videoState
            }
            totalBudget -= (startBudget - perWindowBudget)
            if totalBudget <= 0 { break }
        }
        return nil
    }

    /// Inspects live mic mute state, live camera state, and whether an active call control is present
    /// in one Accessibility pass. Call off the CGEventTap thread.
    static func inspectCallAppStateAndVideo(
        pid: pid_t,
        requiredWindowTitleSubstring: String? = nil
    ) -> (isMuted: Bool?, isVideoOn: Bool?, hasActiveControl: Bool) {
        inspectCallAppStateInternal(
            pid: pid,
            requiredWindowTitleSubstring: requiredWindowTitleSubstring,
            collectVideoState: true
        )
    }

    /// Inspects both live mic mute state and whether an active call control (mic or camera toggle)
    /// is present in the target app. Call off the CGEventTap thread.
    static func inspectCallAppState(
        pid: pid_t,
        requiredWindowTitleSubstring: String? = nil
    ) -> (isMuted: Bool?, hasActiveControl: Bool) {
        let state = inspectCallAppStateInternal(
            pid: pid,
            requiredWindowTitleSubstring: requiredWindowTitleSubstring,
            collectVideoState: false
        )
        return (state.isMuted, state.hasActiveControl)
    }

    private static func inspectCallAppStateInternal(
        pid: pid_t,
        requiredWindowTitleSubstring: String?,
        collectVideoState: Bool
    ) -> (isMuted: Bool?, isVideoOn: Bool?, hasActiveControl: Bool) {
        guard PermissionsManager.isProcessTrusted() else { return (nil, nil, false) }
        let appElem = prepareApplicationAccessibility(pid: pid)

        let titleNeedle = requiredWindowTitleSubstring?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasTitleGate = !(titleNeedle ?? "").isEmpty
        let isBrowser = isBrowserProcess(pid: pid)

        var foundMute: Bool? = nil
        if !isBrowser && !hasTitleGate {
            var mbRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(appElem, kAXMenuBarAttribute as CFString, &mbRef) == .success,
               let mb = mbRef,
               CFGetTypeID(mb) == AXUIElementGetTypeID() {
                if let menuResult = searchMenuForMuteState(mb as! AXUIElement, depthRemaining: 4, pathDepth: 0) {
                    if !collectVideoState {
                        return (menuResult, nil, true)
                    }
                    foundMute = menuResult
                }
            }
        }

        let windows = targetWindows(for: pid, requiredTitleSubstring: titleNeedle)
        guard !windows.isEmpty else {
            return (foundMute, nil, foundMute != nil)
        }

        var totalBudget = 2400
        var foundVideo: Bool? = nil
        var sawVideoControl = false
        var sawMicControl = foundMute != nil
        for win in windows.prefix(8) {
            var perWindowBudget = min(1200, totalBudget)
            let startBudget = perWindowBudget
            let result = searchWindowForCallControl(
                win,
                targetAction: nil,
                inWebArea: false,
                requireWebArea: isBrowser,
                allowBareMuteWord: !isBrowser,
                collectVideoState: collectVideoState,
                depthRemaining: 32,
                nodeBudget: &perWindowBudget
            )
            if foundMute == nil, let muteState = result.muteState {
                foundMute = muteState
            }
            if foundVideo == nil, let videoState = result.videoState {
                foundVideo = videoState
            }
            if result.hasVideoControl {
                sawVideoControl = true
            }
            if result.hasMicControl {
                sawMicControl = true
            }
            totalBudget -= (startBudget - perWindowBudget)
            if foundMute != nil && (!collectVideoState || foundVideo != nil) { break }
            if totalBudget <= 0 { break }
        }
        return (foundMute, foundVideo, foundMute != nil || sawVideoControl || sawMicControl)
    }

    private static func targetWindows(for pid: pid_t, requiredTitleSubstring: String?) -> [AXUIElement] {
        let appElem = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else {
            return []
        }

        let needle = requiredTitleSubstring?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !needle.isEmpty {
            let matching = windows.filter { win in
                guard let title = windowTitle(of: win) else { return false }
                return title.localizedCaseInsensitiveContains(needle)
            }
            return prioritizedCallWindows(matching)
        }
        return prioritizedCallWindows(windows)
    }

    private static func pressInPageCallButton(
        pid: pid_t,
        action: CallActionKind,
        requiredTitleSubstring: String?
    ) -> Bool {
        guard PermissionsManager.isProcessTrusted() else { return false }
        _ = prepareApplicationAccessibility(pid: pid)

        let windows = targetWindows(for: pid, requiredTitleSubstring: requiredTitleSubstring)
        guard !windows.isEmpty else { return false }

        var totalBudget = 2400
        for win in windows.prefix(6) {
            var perWindowBudget = min(1200, totalBudget)
            let startBudget = perWindowBudget
            let result = searchWindowForCallControl(
                win,
                targetAction: action,
                inWebArea: false,
                requireWebArea: true,
                allowBareMuteWord: false,
                depthRemaining: 32,
                nodeBudget: &perWindowBudget
            )
            if let element = result.matchingElement {
                var actionsRef: CFArray?
                let actions = (AXUIElementCopyActionNames(element, &actionsRef) == .success)
                    ? (actionsRef as? [String] ?? [])
                    : []
                if actions.isEmpty || actions.contains(kAXPressAction as String) {
                    if AXUIElementPerformAction(element, kAXPressAction as CFString) == .success {
                        return true
                    }
                }
            }
            totalBudget -= (startBudget - perWindowBudget)
            if totalBudget <= 0 { break }
        }
        return false
    }

    private static func focusWebAreaIfNeeded(pid: pid_t, requiredTitleSubstring: String?) -> Bool {
        guard PermissionsManager.isProcessTrusted() else { return false }
        let windows = targetWindows(for: pid, requiredTitleSubstring: requiredTitleSubstring)
        guard let targetWin = windows.first else { return false }

        var budget = 400
        guard let webArea = findWebArea(in: targetWin, depthRemaining: 16, nodeBudget: &budget) else {
            return false
        }

        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(webArea, kAXFocusedAttribute as CFString, &focusedRef) == .success,
           let isFocused = focusedRef as? Bool,
           isFocused {
            return false
        }

        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(webArea, kAXFocusedAttribute as CFString, &settable) == .success,
              settable.boolValue else {
            return false
        }
        return AXUIElementSetAttributeValue(webArea, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
    }

    private static func findWebArea(
        in element: AXUIElement,
        depthRemaining: Int,
        nodeBudget: inout Int
    ) -> AXUIElement? {
        guard depthRemaining > 0, nodeBudget > 0 else { return nil }
        nodeBudget -= 1

        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        let role = roleRef as? String ?? ""
        if role == "AXWebArea" {
            return element
        }
        if role == "AXMenuBar" {
            return nil
        }

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return nil
        }
        for child in children {
            if let found = findWebArea(in: child, depthRemaining: depthRemaining - 1, nodeBudget: &nodeBudget) {
                return found
            }
            if nodeBudget <= 0 { break }
        }
        return nil
    }

    private static func prioritizedCallWindows(_ windows: [AXUIElement]) -> [AXUIElement] {
        guard windows.count > 1 else { return windows }
        return windows.enumerated().sorted { lhs, rhs in
            let lScore = callWindowPriorityScore(lhs.element)
            let rScore = callWindowPriorityScore(rhs.element)
            if lScore != rScore { return lScore > rScore }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    private static func callWindowPriorityScore(_ win: AXUIElement) -> Int {
        var score = 0
        var titleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &titleRef) == .success,
           let title = (titleRef as? String)?.lowercased() {
            let keywords = ["huddle", "meeting", "call", "meet", "zoom", "facetime"]
            if keywords.contains(where: { title.contains($0) }) {
                score += 10
            }
        }
        var subroleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(win, kAXSubroleAttribute as CFString, &subroleRef) == .success,
           let subrole = subroleRef as? String,
           subrole == "AXFloatingWindow" || subrole == "AXSystemDialog" {
            score += 5
        }
        return score
    }

    private static func searchMenuForMuteState(
        _ container: AXUIElement,
        depthRemaining: Int,
        pathDepth: Int
    ) -> Bool? {
        guard depthRemaining > 0 else { return nil }
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(container, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return nil
        }

        for child in children {
            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXTitleAttribute as CFString, &titleRef)
            let title = (titleRef as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if pathDepth == 0 && title == "Apple" {
                continue
            }

            if pathDepth >= 2, !title.isEmpty,
               let classified = classifyCallMuteControlLabel(title, isMenuItem: true) {
                var enRef: CFTypeRef?
                AXUIElementCopyAttributeValue(child, kAXEnabledAttribute as CFString, &enRef)
                let isEnabled = (enRef as? Bool) ?? true
                if isEnabled {
                    if !classified {
                        var markRef: CFTypeRef?
                        AXUIElementCopyAttributeValue(child, kAXMenuItemMarkCharAttribute as CFString, &markRef)
                        if let mark = markRef as? String,
                           !mark.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            return true
                        }
                    }
                    return classified
                }
            }

            if let nested = searchMenuForMuteState(child, depthRemaining: depthRemaining - 1, pathDepth: pathDepth + 1) {
                return nested
            }
        }
        return nil
    }

    private struct WindowControlSearchResult {
        var muteState: Bool? = nil
        var videoState: Bool? = nil
        var hasMicControl: Bool = false
        var hasVideoControl: Bool = false
        var matchingElement: AXUIElement? = nil
    }

    private static func searchWindowForCallControl(
        _ element: AXUIElement,
        targetAction: CallActionKind?,
        inWebArea: Bool,
        requireWebArea: Bool,
        allowBareMuteWord: Bool,
        collectVideoState: Bool = false,
        depthRemaining: Int,
        nodeBudget: inout Int
    ) -> WindowControlSearchResult {
        guard depthRemaining > 0, nodeBudget > 0 else { return WindowControlSearchResult() }
        nodeBudget -= 1

        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        let role = roleRef as? String ?? ""

        if role == "AXMenuBar" {
            return WindowControlSearchResult()
        }

        var subroleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef)
        if (subroleRef as? String) == "AXTabButton" {
            return WindowControlSearchResult()
        }

        let nowInWebArea = inWebArea || (role == "AXWebArea")
        var result = WindowControlSearchResult()

        let interactiveRoles: Set<String> = [
            "AXButton", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXSwitch"
        ]
        if (!requireWebArea || nowInWebArea) && interactiveRoles.contains(role) {
            var enRef: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &enRef)
            let isEnabled = (enRef as? Bool) ?? true
            if isEnabled {
                let textAttributes: [CFString] = [
                    kAXDescriptionAttribute as CFString,
                    kAXTitleAttribute as CFString,
                    kAXHelpAttribute as CFString
                ]
                var labels: [String] = []
                for attr in textAttributes {
                    var valueRef: CFTypeRef?
                    if AXUIElementCopyAttributeValue(element, attr, &valueRef) == .success,
                       let label = valueRef as? String {
                        labels.append(label)
                    }
                }
                let controlValue: () -> CFTypeRef? = {
                    var valueRef: CFTypeRef?
                    guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valueRef) == .success else {
                        return nil
                    }
                    return valueRef
                }

                if targetAction == nil || targetAction == .mic {
                    var hasMicIdentifier = false
                    let identifierAttributes: [CFString] = [
                        "AXDOMIdentifier" as CFString,
                        "AXIdentifier" as CFString
                    ]
                    for attr in identifierAttributes {
                        var identifierRef: CFTypeRef?
                        if AXUIElementCopyAttributeValue(element, attr, &identifierRef) == .success,
                           let identifier = identifierRef as? String,
                           isCallMicControlIdentifier(identifier) {
                            hasMicIdentifier = true
                            break
                        }
                    }

                    for label in labels {
                        guard let classified = classifyCallMuteControlLabel(
                            label,
                            isMenuItem: false,
                            allowBareMuteWord: allowBareMuteWord
                        ) else {
                            continue
                        }
                        var effectiveMuted = classified
                        if !classified && (role == "AXCheckBox" || role == "AXSwitch" || role == "AXRadioButton"),
                           classifyCallMuteControlValue(controlValue()) == true {
                            effectiveMuted = true
                        }
                        result.muteState = effectiveMuted
                        result.hasMicControl = true
                        if result.matchingElement == nil {
                            result.matchingElement = element
                        }
                        if targetAction == .mic || (targetAction == nil && !collectVideoState) {
                            return result
                        }
                        break
                    }

                    if hasMicIdentifier {
                        result.hasMicControl = true
                        if result.muteState == nil,
                           let valueMuted = classifyCallMuteControlValue(controlValue()) {
                            result.muteState = valueMuted
                        }
                        if targetAction == .mic {
                            result.matchingElement = element
                            return result
                        }
                        if targetAction == nil && !collectVideoState && result.muteState != nil {
                            result.matchingElement = element
                            return result
                        }
                    }
                }

                if targetAction == nil || targetAction == .video {
                    for label in labels {
                        guard let videoOn = classifyCallVideoControlLabel(label) else { continue }
                        result.hasVideoControl = true
                        if result.videoState == nil {
                            result.videoState = videoOn
                        }
                        if targetAction == .video {
                            result.matchingElement = element
                            return result
                        }
                        break
                    }
                }
            }
        }

        if targetAction == nil && collectVideoState && result.muteState != nil && result.videoState != nil {
            return result
        }

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return result
        }
        for child in children {
            let childResult = searchWindowForCallControl(
                child,
                targetAction: targetAction,
                inWebArea: nowInWebArea,
                requireWebArea: requireWebArea,
                allowBareMuteWord: allowBareMuteWord,
                collectVideoState: collectVideoState,
                depthRemaining: depthRemaining - 1,
                nodeBudget: &nodeBudget
            )
            if childResult.hasVideoControl {
                result.hasVideoControl = true
            }
            if result.videoState == nil, let childVideo = childResult.videoState {
                result.videoState = childVideo
            }
            if childResult.hasMicControl {
                result.hasMicControl = true
            }
            if targetAction != nil || !collectVideoState {
                if let childMute = childResult.muteState {
                    result.muteState = childMute
                    result.matchingElement = childResult.matchingElement
                    return result
                }
                if let match = childResult.matchingElement {
                    result.matchingElement = match
                    return result
                }
            } else {
                if result.muteState == nil, let childMute = childResult.muteState {
                    result.muteState = childMute
                    if result.matchingElement == nil {
                        result.matchingElement = childResult.matchingElement
                    }
                }
                if result.matchingElement == nil, let match = childResult.matchingElement {
                    result.matchingElement = match
                }
                if result.muteState != nil && result.videoState != nil {
                    return result
                }
            }
            if nodeBudget <= 0 { break }
        }
        return result
    }

    static func inspectOrPressMenuItem(
        pid: pid_t,
        shortcut: ShortcutSpec,
        action: CallActionKind,
        performPress: Bool
    ) -> AXMenuTriggerOutcome {
        guard PermissionsManager.isProcessTrustedFast() else { return .notFound }
        guard !shortcut.isEmpty else { return .notFound }
        let targetKey = shortcut.key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard targetKey.count == 1 else { return .notFound }

        let targetMods = Set(shortcut.modifiers)
        let appElem = AXUIElementCreateApplication(pid)
        var mbRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXMenuBarAttribute as CFString, &mbRef) == .success,
              let mb = mbRef,
              CFGetTypeID(mb) == AXUIElementGetTypeID() else {
            return .notFound
        }

        if let outcome = searchMenuContainer(
            mb as! AXUIElement,
            pathPrefix: [],
            targetKey: targetKey,
            targetModifiers: targetMods,
            requiredAction: action,
            depthRemaining: 3,
            performPress: performPress
        ) {
            return outcome
        }
        return .notFound
    }

    private static func isCallControlMenuItem(title: String, menuPath: String, action: CallActionKind) -> Bool {
        classifyControlKind(title: title, menuPath: menuPath)?.kind == action
    }

    private static func searchMenuContainer(
        _ container: AXUIElement,
        pathPrefix: [String],
        targetKey: String,
        targetModifiers: Set<KeyModifier>,
        requiredAction: CallActionKind,
        depthRemaining: Int,
        performPress: Bool
    ) -> AXMenuTriggerOutcome? {
        guard depthRemaining > 0 else { return nil }
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(container, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return nil
        }

        for child in children {
            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXTitleAttribute as CFString, &titleRef)
            let title = (titleRef as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if pathPrefix.isEmpty && title == "Apple" {
                continue
            }

            let fullPath = title.isEmpty ? pathPrefix : pathPrefix + [title]
            let pathString = fullPath.joined(separator: " > ")

            var cmdRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(child, kAXMenuItemCmdCharAttribute as CFString, &cmdRef) == .success,
               let cmdStr = (cmdRef as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               cmdStr == targetKey {
                var modRef: CFTypeRef?
                AXUIElementCopyAttributeValue(child, kAXMenuItemCmdModifiersAttribute as CFString, &modRef)
                let axMods = (modRef as? Int) ?? 0
                if axMenuModifiersMatch(axMods, expected: targetModifiers),
                   isCallControlMenuItem(title: title, menuPath: pathString, action: requiredAction) {
                    var enRef: CFTypeRef?
                    AXUIElementCopyAttributeValue(child, kAXEnabledAttribute as CFString, &enRef)
                    let isEnabled = (enRef as? Bool) ?? true
                    if !isEnabled {
                        return .menuItemDisabled
                    }
                    if performPress {
                        let err = AXUIElementPerformAction(child, kAXPressAction as CFString)
                        return err == .success ? .pressed : .notFound
                    }
                    return .pressed
                }
            }

            if let nested = searchMenuContainer(
                child,
                pathPrefix: title.isEmpty ? pathPrefix : fullPath,
                targetKey: targetKey,
                targetModifiers: targetModifiers,
                requiredAction: requiredAction,
                depthRemaining: depthRemaining - 1,
                performPress: performPress
            ) {
                return nested
            }
        }
        return nil
    }

    static func keyModifiers(fromAXModifiers axMods: Int) -> [KeyModifier] {
        var mods: [KeyModifier] = []
        if (axMods & 4) != 0 { mods.append(.control) }
        if (axMods & 2) != 0 { mods.append(.option) }
        if (axMods & 1) != 0 { mods.append(.shift) }
        if (axMods & 8) == 0 { mods.append(.command) }
        return mods
    }

    static func axMenuModifiersMatch(_ axMods: Int, expected: Set<KeyModifier>) -> Bool {
        Set(keyModifiers(fromAXModifiers: axMods)) == expected
    }

    struct DetectedMenuControl: Identifiable, Equatable {
        var id: String { "\(menuPath)::\(shortcut.displayString)" }
        let title: String
        let menuPath: String
        let shortcut: ShortcutSpec
        let kind: CallActionKind?
    }

    struct InspectedAppControls: Equatable {
        let bundleIdentifier: String
        let isRunning: Bool
        let accessibilityGranted: Bool
        let allShortcutControls: [DetectedMenuControl]
        let micCandidates: [DetectedMenuControl]
        let videoCandidates: [DetectedMenuControl]

        var suggestedMic: ShortcutSpec { micCandidates.first?.shortcut ?? .none }
        var suggestedVideo: ShortcutSpec { videoCandidates.first?.shortcut ?? .none }
    }

    static func shortcutFromMenuItem(cmdChar: String?, virtualKey: Int?, axMods: Int) -> ShortcutSpec? {
        let key: String
        if let virtualKey {
            switch virtualKey {
            case 49: key = "space"
            case 36: key = "return"
            case 48: key = "tab"
            default:
                guard let ch = cleanASCIIKey(from: cmdChar) else { return nil }
                key = ch
            }
        } else if let ch = cleanASCIIKey(from: cmdChar) {
            key = ch
        } else {
            return nil
        }
        let mods = keyModifiers(fromAXModifiers: axMods)
        return ShortcutSpec(key: key, modifiers: mods)
    }

    private static func cleanASCIIKey(from raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              trimmed.count == 1,
              let scalar = trimmed.unicodeScalars.first,
              scalar.isASCII,
              !CharacterSet.controlCharacters.contains(scalar) else {
            return nil
        }
        return trimmed == " " ? "space" : trimmed
    }

    static func classifyControlKind(title: String, menuPath: String) -> (kind: CallActionKind, score: Int)? {
        let lowTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowTitle.isEmpty else { return nil }
        let lowPath = menuPath.lowercased()
        let nonCallMenuPrefixes = ["bookmarks >", "history >"]
        if nonCallMenuPrefixes.contains(where: { lowPath.hasPrefix($0) }) {
            return nil
        }
        let excludedSubstrings = [
            "notification", "alert", "do not disturb", "mute site", "mute tab", "zoom", "quit",
            "bookmark", "use selection", "find", "minimize", "history", "download",
            "mute all", "all participants", "others", "everyone", "audience", "incoming",
            "deafen", "channel", "thread", "chat", "speaker", "ringtone", "volume", "sound",
            "preview", "effect", "background", "filter", "settings", "layout", "install"
        ]
        if excludedSubstrings.contains(where: { lowTitle.contains($0) }) {
            return nil
        }
        let inCallMenuBonus = (lowPath.contains("meeting") || lowPath.contains("call") || lowPath.contains("video") || lowPath.contains("audio") || lowPath.contains("huddle")) ? 2 : 0

        let titleTokens = Set(lowTitle.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })
        if lowTitle.contains("video") || lowTitle.contains("camera") || lowTitle.contains("webcam") {
            let exactBonus = (lowTitle.contains("toggle") || lowTitle.contains("start") || lowTitle.contains("stop") || lowTitle.contains("turn")) ? 4 : 2
            return (.video, exactBonus + inCallMenuBonus)
        }
        if lowTitle == "mute" || lowTitle.contains("mute") || lowTitle.contains("microphone") || titleTokens.contains("mic") || lowTitle.contains("audio") {
            let exactBonus = (lowTitle == "mute" || lowTitle.contains("mute audio") || lowTitle.contains("microphone") || titleTokens.contains("mic")) ? 4 : 2
            return (.mic, exactBonus + inCallMenuBonus)
        }
        return nil
    }

    static func scanMenuBarControls(forBundleID bundleID: String) -> InspectedAppControls {
        let running = NSWorkspace.shared.runningApplications.first { app in
            !app.isTerminated && (app.bundleIdentifier?.caseInsensitiveCompare(bundleID) == .orderedSame)
        }
        let axGranted = PermissionsManager.isProcessTrusted()
        guard let running, axGranted else {
            return InspectedAppControls(
                bundleIdentifier: bundleID,
                isRunning: running != nil,
                accessibilityGranted: axGranted,
                allShortcutControls: [],
                micCandidates: [],
                videoCandidates: []
            )
        }

        let appElem = AXUIElementCreateApplication(running.processIdentifier)
        var mbRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXMenuBarAttribute as CFString, &mbRef) == .success,
              let mb = mbRef,
              CFGetTypeID(mb) == AXUIElementGetTypeID() else {
            return InspectedAppControls(
                bundleIdentifier: bundleID,
                isRunning: true,
                accessibilityGranted: true,
                allShortcutControls: [],
                micCandidates: [],
                videoCandidates: []
            )
        }

        var collected: [(control: DetectedMenuControl, score: Int)] = []
        collectShortcutMenuControls(
            mb as! AXUIElement,
            pathPrefix: [],
            depthRemaining: 4,
            into: &collected
        )

        var seenIDs = Set<String>()
        let uniqueControls = collected.filter { item in
            seenIDs.insert(item.control.id).inserted
        }
        let allControls = uniqueControls.map(\.control)
        let micCandidates = uniqueControls
            .filter { $0.control.kind == .mic }
            .sorted { $0.score > $1.score }
            .map(\.control)
        let videoCandidates = uniqueControls
            .filter { $0.control.kind == .video }
            .sorted { $0.score > $1.score }
            .map(\.control)

        return InspectedAppControls(
            bundleIdentifier: bundleID,
            isRunning: true,
            accessibilityGranted: true,
            allShortcutControls: allControls,
            micCandidates: micCandidates,
            videoCandidates: videoCandidates
        )
    }

    private static func collectShortcutMenuControls(
        _ container: AXUIElement,
        pathPrefix: [String],
        depthRemaining: Int,
        into results: inout [(control: DetectedMenuControl, score: Int)]
    ) {
        guard depthRemaining > 0 else { return }
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(container, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return
        }

        for child in children {
            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXTitleAttribute as CFString, &titleRef)
            let title = (titleRef as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if pathPrefix.isEmpty && (title == "Apple" || title.isEmpty) {
                if title == "Apple" { continue }
            }

            var cmdRef: CFTypeRef?
            var vkeyRef: CFTypeRef?
            var modRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXMenuItemCmdCharAttribute as CFString, &cmdRef)
            AXUIElementCopyAttributeValue(child, kAXMenuItemCmdVirtualKeyAttribute as CFString, &vkeyRef)
            AXUIElementCopyAttributeValue(child, kAXMenuItemCmdModifiersAttribute as CFString, &modRef)

            let cmdChar = cmdRef as? String
            let vkey = vkeyRef as? Int
            let axMods = (modRef as? Int) ?? 0
            let fullPath = (title.isEmpty ? pathPrefix : pathPrefix + [title])
            let pathString = fullPath.joined(separator: " > ")

            if !title.isEmpty,
               let spec = shortcutFromMenuItem(cmdChar: cmdChar, virtualKey: vkey, axMods: axMods),
               !spec.isEmpty {
                let classified = classifyControlKind(title: title, menuPath: pathString)
                results.append((
                    DetectedMenuControl(
                        title: title,
                        menuPath: pathString,
                        shortcut: spec,
                        kind: classified?.kind
                    ),
                    classified?.score ?? 0
                ))
            }

            collectShortcutMenuControls(
                child,
                pathPrefix: title.isEmpty ? pathPrefix : fullPath,
                depthRemaining: depthRemaining - 1,
                into: &results
            )
        }
    }

    private static func focusedWindowTitle(for pid: pid_t) -> String? {
        guard PermissionsManager.isProcessTrustedFast() else { return nil }
        let appElem = AXUIElementCreateApplication(pid)
        var focusedWindowRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &focusedWindowRef) == .success,
              let windowElem = focusedWindowRef,
              CFGetTypeID(windowElem) == AXUIElementGetTypeID() else {
            return nil
        }
        return windowTitle(of: windowElem as! AXUIElement)
    }

    static func allWindowTitles(for pid: pid_t) -> [String] {
        var titles: [String] = []
        if PermissionsManager.isProcessTrustedFast() {
            let appElem = AXUIElementCreateApplication(pid)
            if let focused = focusedWindowTitle(for: pid) {
                titles.append(focused)
            }
            var windowsRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(appElem, kAXWindowsAttribute as CFString, &windowsRef) == .success,
               let windows = windowsRef as? [AXUIElement] {
                for win in windows.prefix(12) {
                    if let title = windowTitle(of: win), !titles.contains(title) {
                        titles.append(title)
                    }
                }
            }
        }
        if titles.isEmpty,
           let cgList = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for info in cgList {
                guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                      ownerPID == pid,
                      let title = info[kCGWindowName as String] as? String,
                      !title.isEmpty else {
                    continue
                }
                titles.append(title)
            }
        }
        return titles
    }

    private static func windowTitle(of element: AXUIElement) -> String? {
        var titleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleRef) == .success,
              let title = titleRef as? String,
              !title.isEmpty else {
            return nil
        }
        return title
    }

    private func withLock<T>(_ body: () -> T) -> T {
        stateLock.lock()
        defer { stateLock.unlock() }
        return body()
    }
}
