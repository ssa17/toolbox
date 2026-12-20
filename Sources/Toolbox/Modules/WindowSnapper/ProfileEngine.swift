import AppKit
import ApplicationServices
import Foundation

struct ProfileRulePlacementEntry: Equatable, Sendable {
    let rule: ProfileAppRule
    let targetDisplay: ConnectedDisplay
    let zone: ResolvedZone
    var isAppOpen: Bool
    var hasWindow: Bool
    var isPositioned: Bool
    var consecutiveVerifiedHits: Int = 0
    var snapAttempts: Int = 0
    var didTriggerLaunchOrReopen: Bool = false
    var didRetryActivateReopen: Bool = false
    var lastClampedFramesByIndex: [Int: CGRect] = [:]
}

struct DisplayWindowSnapshotEntry: Equatable, Sendable {
    let windowNumber: Int
    let pid: pid_t
    let bundleIdentifier: String
    let frameAX: CGRect
    let title: String
}

struct DisplayScreenSnapshot: Equatable, Sendable {
    let signature: DisplaySignature
    /// Visible (non-occluded) windows on this display, in front-to-back z-order.
    let windows: [DisplayWindowSnapshotEntry]
}

struct DisplayWindowSnapshot: Equatable, Sendable {
    let displayCount: Int
    let screens: [DisplayScreenSnapshot]
    let capturedAt: Date

    @MainActor
    func windows(for signature: DisplaySignature) -> [DisplayWindowSnapshotEntry] {
        if let exact = screens.first(where: { $0.signature == signature }) {
            return exact.windows
        }
        if let matchedSig = DisplayRegistry.matchDisplay(
            for: signature,
            among: screens.map(\.signature)
        ), let matched = screens.first(where: { $0.signature == matchedSig }) {
            return matched.windows
        }
        return []
    }
}

struct WorkspaceProfileRestoreSnapshot: Sendable {
    let profileID: String
    let profileName: String
    let previousActiveProfileID: String?
    let previousDisplayLayouts: [DisplayLayoutConfig]
    var preProfileWindows: [WindowSnapUndoItem]
    var preProfileElementsByUndoID: [String: AXElementBox]
    let preVisibleWindowUndoIDs: [String]
    var placedBundleIDs: Set<String>
    var unminimizedElements: [AXElementBox]
    var unhiddenBundleIDs: Set<String>
    var newlyLaunchedBundleIDs: Set<String>
    /// The Dashboard was the window you were in when the profile applied (not merely open
    /// somewhere), so restoring the workspace may bring it back to the front.
    let wasDashboardFocused: Bool
    let previouslyFrontmostBundleID: String?

    init(
        profileID: String,
        profileName: String,
        previousActiveProfileID: String?,
        previousDisplayLayouts: [DisplayLayoutConfig],
        preProfileWindows: [WindowSnapUndoItem],
        preProfileElementsByUndoID: [String: AXElementBox],
        preVisibleWindowUndoIDs: [String] = [],
        placedBundleIDs: Set<String> = [],
        unminimizedElements: [AXElementBox],
        unhiddenBundleIDs: Set<String>,
        newlyLaunchedBundleIDs: Set<String>,
        wasDashboardFocused: Bool,
        previouslyFrontmostBundleID: String?
    ) {
        self.profileID = profileID
        self.profileName = profileName
        self.previousActiveProfileID = previousActiveProfileID
        self.previousDisplayLayouts = previousDisplayLayouts
        self.preProfileWindows = preProfileWindows
        self.preProfileElementsByUndoID = preProfileElementsByUndoID
        self.preVisibleWindowUndoIDs = preVisibleWindowUndoIDs
        self.placedBundleIDs = placedBundleIDs
        self.unminimizedElements = unminimizedElements
        self.unhiddenBundleIDs = unhiddenBundleIDs
        self.newlyLaunchedBundleIDs = newlyLaunchedBundleIDs
        self.wasDashboardFocused = wasDashboardFocused
        self.previouslyFrontmostBundleID = previouslyFrontmostBundleID
    }
}

@MainActor
final class ProfileEngine: ObservableObject {
    @Published private(set) var isApplyingProfile: Bool = false
    @Published private(set) var isRestoringWorkspace: Bool = false
    @Published private(set) var suggestedTopologyProfileID: String? = nil
    @Published private(set) var activeRulePlacements: [String: ProfileRulePlacementEntry] = [:]

    private let axController: AXWindowController
    private let displayRegistry: DisplayRegistry
    private let overlayController: ZoneOverlayController

    private var launchObservers: [pid_t: AXObserver] = [:]
    private var launchTimeoutTasks: [String: Task<Void, Never>] = [:]
    private var activeRuleObservers: [pid_t: AXObserver] = [:]
    private var workspaceLaunchObserver: NSObjectProtocol?
    private var workspaceTerminateObserver: NSObjectProtocol?
    private var activeWatcherGeneration: UInt64 = 0
    private var activeWatchedRulesByBundleID: [String: (profile: WorkspaceProfile, rule: ProfileAppRule, config: WindowSnapperConfig)] = [:]
    private(set) var lastAutoTriggeredTopologyKey: String?
    private(set) var lastObservedConnectedDisplays: [ConnectedDisplay] = []
    private(set) var lastDisplayWindowSnapshot: DisplayWindowSnapshot?
    private var isDisplayReconfigurationInFlight: Bool = false
    private var displaySnapshotWorkspaceObservers: [NSObjectProtocol] = []
    private enum PendingAutoApplyState {
        case idle
        case inFlight(previousTopologyKey: String?)
    }

    private var placementTrackerTask: Task<Void, Never>?
    private var applyGeneration: UInt64 = 0
    private var pendingAutoApplyState: PendingAutoApplyState = .idle
    /// Called whenever the restore snapshot is stored, replaced, or cleared.
    /// The module uses this to keep restore-availability UI state in sync.
    var onRestoreSnapshotChanged: (@MainActor () -> Void)? = nil
    private(set) var lastRestoreSnapshot: WorkspaceProfileRestoreSnapshot? {
        didSet { onRestoreSnapshotChanged?() }
    }

    init(
        axController: AXWindowController,
        displayRegistry: DisplayRegistry = .shared,
        overlayController: ZoneOverlayController = .shared
    ) {
        self.axController = axController
        self.displayRegistry = displayRegistry
        self.overlayController = overlayController
    }

    func cancelInFlightApply(revertPendingAutoTopology: Bool = false) {
        if revertPendingAutoTopology,
           case .inFlight(let previousKey) = pendingAutoApplyState {
            lastAutoTriggeredTopologyKey = previousKey
            DeveloperEventLog.shared.record(
                .windowSnapper,
                "Display reconfiguration interrupted profile apply; queued retry"
            )
        }
        pendingAutoApplyState = .idle
        applyGeneration &+= 1
        isApplyingProfile = false
        placementTrackerTask?.cancel()
        placementTrackerTask = nil
        activeRulePlacements.removeAll()
    }

    func stopAllWatchers() {
        pendingAutoApplyState = .idle
        applyGeneration &+= 1
        isApplyingProfile = false
        isRestoringWorkspace = false
        placementTrackerTask?.cancel()
        placementTrackerTask = nil
        activeRulePlacements.removeAll()
        lastRestoreSnapshot = nil
        for (_, task) in launchTimeoutTasks {
            task.cancel()
        }
        launchTimeoutTasks.removeAll()
        for (_, obs) in launchObservers {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        }
        launchObservers.removeAll()
        stopActiveRuleWatchers()
        stopDisplaySnapshotTracking()
    }

    func startDisplaySnapshotTracking() {
        guard displaySnapshotWorkspaceObservers.isEmpty,
              !PermissionsManager.isRunningInDiagnosticMode else {
            return
        }
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ]
        for name in names {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.captureLiveDisplayWindowSnapshotIfSteady()
                }
            }
            displaySnapshotWorkspaceObservers.append(observer)
        }
        captureLiveDisplayWindowSnapshotIfSteady()
    }

    func stopDisplaySnapshotTracking() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in displaySnapshotWorkspaceObservers {
            center.removeObserver(observer)
        }
        displaySnapshotWorkspaceObservers.removeAll()
    }

    func noteDisplayReconfigurationBegan() {
        isDisplayReconfigurationInFlight = true
    }

    func captureLiveDisplayWindowSnapshotIfSteady(
        displays: [ConnectedDisplay]? = nil,
        ignoredBundleIDs: Set<String>? = nil
    ) {
        guard !PermissionsManager.isRunningInDiagnosticMode,
              !isDisplayReconfigurationInFlight else {
            return
        }
        let trackedDisplays = displays
            ?? (lastObservedConnectedDisplays.isEmpty ? displayRegistry.connectedDisplays : lastObservedConnectedDisplays)
        guard !trackedDisplays.isEmpty,
              NSScreen.screens.count == trackedDisplays.count else {
            return
        }
        var bundleIDByPID: [pid_t: String] = [:]
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated && !app.isHidden {
            guard app.activationPolicy == .regular || app.processIdentifier == ProcessInfo.processInfo.processIdentifier,
                  let bid = app.bundleIdentifier, !bid.isEmpty else {
                continue
            }
            bundleIDByPID[app.processIdentifier] = bid
        }
        if let selfBid = Bundle.main.bundleIdentifier, !selfBid.isEmpty {
            let currentApp = NSRunningApplication.current
            if !currentApp.isHidden {
                bundleIDByPID[currentApp.processIdentifier] = selfBid
            }
        }
        let entries = AXWindowController.onScreenLayerZeroWindows()
        let ignored = ignoredBundleIDs ?? Set(ConfigManager.shared.config.windowSnapper.ignoredBundleIDs)
        lastDisplayWindowSnapshot = Self.buildDisplayWindowSnapshot(
            displays: trackedDisplays,
            layerZeroEntries: entries,
            bundleIDByPID: bundleIDByPID,
            ignoredBundleIDs: ignored
        )
    }

    private func stopActiveRuleWatchers() {
        activeWatcherGeneration &+= 1
        for (_, obs) in activeRuleObservers {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        }
        activeRuleObservers.removeAll()
        activeWatchedRulesByBundleID.removeAll()
        if let workspaceLaunchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceLaunchObserver)
            self.workspaceLaunchObserver = nil
        }
        if let workspaceTerminateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceTerminateObserver)
            self.workspaceTerminateObserver = nil
        }
    }

    // MARK: - Pure Resolution, Verification & Dry-Run Preview

    static func framesMatchWithinTolerance(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 14) -> Bool {
        abs(lhs.minX - rhs.minX) <= tolerance
            && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance
            && abs(lhs.height - rhs.height) <= tolerance
    }

    static func isWindowFramePositionedCorrectly(
        actualFrameAX: CGRect,
        targetFrameAX: CGRect,
        minSize: CGSize? = nil,
        lastClampedFrameAX: CGRect? = nil,
        usableAXRect: CGRect,
        tolerance: CGFloat = 14
    ) -> Bool {
        if framesMatchWithinTolerance(actualFrameAX, targetFrameAX, tolerance: tolerance) {
            return true
        }
        if let lastClampedFrameAX,
           framesMatchWithinTolerance(actualFrameAX, lastClampedFrameAX, tolerance: tolerance) {
            return true
        }
        if let warning = SnapGeometry.evaluateMinSizeFit(
            targetFrameAX: targetFrameAX,
            minSize: minSize,
            usableAXRect: usableAXRect
        ), framesMatchWithinTolerance(actualFrameAX, warning.clampedFrameAX, tolerance: tolerance) {
            return true
        }
        return false
    }

    static func resolveTargetDisplay(
        for target: ProfileTargetDisplay,
        fallback: ProfileDisconnectedFallback,
        displays: [ConnectedDisplay],
        swapExternalDisplays: Bool = false
    ) -> (display: ConnectedDisplay, usedFallback: Bool)? {
        guard !displays.isEmpty else { return nil }
        let roles = DisplayRegistry.assignLogicalRoles(for: displays, swapExternalDisplays: swapExternalDisplays)
        let main = roles[.main] ?? displays.first(where: \.isMain) ?? displays[0]

        switch target {
        case .main:
            return (main, false)
        case .anyExternal:
            if let external = roles[.external1] {
                return (external, false)
            }
            switch fallback {
            case .moveToMainDisplay, .moveToNextAvailableDisplay:
                return (main, true)
            case .skipRule:
                return nil
            }
        case .externalSlot(let idx):
            let role: ProfileDisplayRole = idx <= 0 ? .external1 : .external2
            if let matched = roles[role] {
                return (matched, false)
            }
            switch fallback {
            case .moveToMainDisplay:
                return (main, true)
            case .moveToNextAvailableDisplay:
                if let anyExt = roles[.external1] ?? roles[.external2] {
                    return (anyExt, true)
                }
                return (main, true)
            case .skipRule:
                return nil
            }
        case .specific(let sig):
            if let matchedSig = DisplayRegistry.matchDisplay(for: sig, among: displays.map(\.signature)),
               let matchedDisplay = displays.first(where: { $0.signature == matchedSig }) {
                return (matchedDisplay, false)
            }
            switch fallback {
            case .moveToMainDisplay:
                return (main, true)
            case .moveToNextAvailableDisplay:
                return (displays[0], true)
            case .skipRule:
                return nil
            }
        }
    }

    static func resolveRuleZone(
        rule: ProfileAppRule,
        profile: WorkspaceProfile,
        on display: ConnectedDisplay,
        displays: [ConnectedDisplay] = [],
        config: WindowSnapperConfig
    ) -> ResolvedZone? {
        let effectiveDisplays = displays.isEmpty ? [display] : displays
        let effectiveOverrides = profile.effectiveDisplayLayoutOverrides(
            for: effectiveDisplays,
            swapExternalDisplays: config.swapExternalDisplays
        )
        let layout = DisplayRegistry.layout(
            for: display.signature,
            in: config.displayLayouts,
            overrides: effectiveOverrides
        )
        if let resolved = SnapGeometry.resolveUniversalOrBuiltInZone(
            id: rule.targetZoneID,
            usableAXRect: display.usableAX,
            primaryScreenHeight: display.primaryScreenHeight,
            gaps: config.gaps,
            layoutOverride: layout,
            centerWidthFraction: config.centerWidthFraction,
            centerHeightFraction: config.centerHeightFraction
        ) {
            return resolved
        }
        if let fallbackNorm = rule.fallbackRect {
            let outer = CGFloat(layout?.outerMarginPoints ?? config.gaps.outerMarginPoints)
            let inner = CGFloat(layout?.innerGapPoints ?? config.gaps.innerGapPoints)
            let ax = SnapGeometry.applyGaps(
                to: fallbackNorm,
                in: display.usableAX,
                outerMargin: outer,
                innerGap: inner
            )
            return ResolvedZone(
                id: rule.targetZoneID,
                name: "Custom Area",
                badgeNumber: 0,
                normalizedRect: fallbackNorm,
                frameInAX: ax,
                frameInAppKit: SnapGeometry.axToAppKit(ax, primaryScreenHeight: display.primaryScreenHeight),
                gridCoord: nil,
                shortcut: .none
            )
        }
        return nil
    }

    static func tiledFrames(
        count: Int,
        inside zoneFrameAX: CGRect,
        innerGap: CGFloat
    ) -> [CGRect] {
        guard count > 1 else { return [zoneFrameAX] }
        let horizontal = zoneFrameAX.width >= zoneFrameAX.height * 0.9
        if horizontal {
            let cells = SnapGeometry.divideAxis(
                origin: zoneFrameAX.minX,
                totalSpan: zoneFrameAX.width,
                weights: Array(repeating: 1.0, count: count),
                outerMargin: 0,
                innerGap: innerGap
            )
            return cells.map {
                CGRect(x: $0.offset, y: zoneFrameAX.minY, width: $0.span, height: zoneFrameAX.height)
            }
        } else {
            let cells = SnapGeometry.divideAxis(
                origin: zoneFrameAX.minY,
                totalSpan: zoneFrameAX.height,
                weights: Array(repeating: 1.0, count: count),
                outerMargin: 0,
                innerGap: innerGap
            )
            return cells.map {
                CGRect(x: zoneFrameAX.minX, y: $0.offset, width: zoneFrameAX.width, height: $0.span)
            }
        }
    }

    static func selectWindows(
        for rule: ProfileAppRule,
        from visibleWindows: [DiscoveredAXWindow]
    ) -> [DiscoveredAXWindow] {
        let matching = visibleWindows.filter {
            $0.bundleIdentifier.caseInsensitiveCompare(rule.bundleIdentifier) == .orderedSame
        }
        guard !matching.isEmpty else { return [] }

        switch rule.windowPolicy {
        case .frontmost:
            return [matching[0]]
        case .largest:
            if let biggest = matching.max(by: { ($0.frameAX.width * $0.frameAX.height) < ($1.frameAX.width * $1.frameAX.height) }) {
                return [biggest]
            }
            return [matching[0]]
        case .titleContains(let query):
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return [matching[0]] }
            let filtered = matching.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
            return filtered.isEmpty ? [] : [filtered[0]]
        case .allTiledInZone:
            return matching
        }
    }

    static func buildDryRunPreview(
        profile: WorkspaceProfile,
        displays: [ConnectedDisplay],
        visibleWindows: [DiscoveredAXWindow],
        runningBundleIDs: Set<String>,
        config: WindowSnapperConfig
    ) -> [CGDirectDisplayID: [ProfilePreviewOverlayItem]] {
        var result: [CGDirectDisplayID: [ProfilePreviewOverlayItem]] = [:]

        let effectiveRules = profile.effectiveAppRules(forDisplayCount: displays.count)
        for rule in effectiveRules where rule.enabled {
            guard let resolvedTarget = resolveTargetDisplay(
                for: rule.targetDisplay,
                fallback: profile.disconnectedFallback,
                displays: displays,
                swapExternalDisplays: config.swapExternalDisplays
            ) else {
                continue
            }
            guard let zone = resolveRuleZone(
                rule: rule,
                profile: profile,
                on: resolvedTarget.display,
                displays: displays,
                config: config
            ) else {
                continue
            }

            let matchingWindows = selectWindows(for: rule, from: visibleWindows)
            let isRunning = runningBundleIDs.contains { $0.caseInsensitiveCompare(rule.bundleIdentifier) == .orderedSame }

            let status: ProfileRulePreviewStatus
            if resolvedTarget.usedFallback {
                status = .mainDisplayFallback
            } else if let firstWin = matchingWindows.first {
                let alreadyFits = isWindowFramePositionedCorrectly(
                    actualFrameAX: firstWin.frameAX,
                    targetFrameAX: zone.frameInAX,
                    minSize: firstWin.minSize,
                    usableAXRect: resolvedTarget.display.usableAX
                )
                status = alreadyFits ? .alreadyPlaced : .ready
            } else if isRunning {
                status = .ready
            } else if rule.launchIfNotRunning {
                status = .willLaunch
            } else {
                status = .notRunningSkipped
            }

            let item = ProfilePreviewOverlayItem(
                id: rule.id,
                appName: rule.appName,
                bundleIdentifier: rule.bundleIdentifier,
                zone: zone,
                status: status
            )
            result[resolvedTarget.display.displayID, default: []].append(item)
        }

        return result
    }

    // MARK: - Shortcut Toggle & Previous Workspace Restore

    func seedRestoreSnapshotForTesting(_ snapshot: WorkspaceProfileRestoreSnapshot?) {
        lastRestoreSnapshot = snapshot
    }

    static func resolvedPreviousActiveProfileID(
        currentActiveProfileID: String?,
        applyingProfileID: String
    ) -> String? {
        currentActiveProfileID == applyingProfileID ? nil : currentActiveProfileID
    }

    static func windowUndoIDsToRaiseOnRestore(
        preVisibleUndoIDs: [String],
        preProfileWindows: [WindowSnapUndoItem],
        placedBundleIDs: Set<String>,
        rehiddenBundleIDs: Set<String>
    ) -> [String] {
        guard !preVisibleUndoIDs.isEmpty, !placedBundleIDs.isEmpty else {
            return []
        }
        let normalizedPlaced = Set(placedBundleIDs.map { $0.lowercased() })
        let normalizedRehidden = Set(rehiddenBundleIDs.map { $0.lowercased() })
        let windowsByID = Dictionary(uniqueKeysWithValues: preProfileWindows.map { ($0.id, $0) })

        var lowestPlacedIndex: Int?
        for (idx, undoID) in preVisibleUndoIDs.enumerated() {
            if let item = windowsByID[undoID],
               normalizedPlaced.contains(item.bundleIdentifier.lowercased()) {
                lowestPlacedIndex = idx
            }
        }
        guard let lowestPlacedIndex, lowestPlacedIndex > 0 else {
            return []
        }

        let coveringIDs = preVisibleUndoIDs[0..<lowestPlacedIndex].filter { undoID in
            guard let item = windowsByID[undoID] else { return false }
            let bid = item.bundleIdentifier.lowercased()
            return !normalizedPlaced.contains(bid) && !normalizedRehidden.contains(bid)
        }
        return Array(coveringIDs.prefix(12)).reversed()
    }

    static func fullWindowUndoIDsToRaiseOnRestore(
        preVisibleUndoIDs: [String],
        preProfileWindows: [WindowSnapUndoItem],
        placedBundleIDs: Set<String>,
        rehiddenBundleIDs: Set<String>
    ) -> [String] {
        guard !preVisibleUndoIDs.isEmpty, !placedBundleIDs.isEmpty else {
            return []
        }
        let normalizedPlaced = Set(placedBundleIDs.map { $0.lowercased() })
        let normalizedRehidden = Set(rehiddenBundleIDs.map { $0.lowercased() })
        let windowsByID = Dictionary(uniqueKeysWithValues: preProfileWindows.map { ($0.id, $0) })

        var lowestPlacedIndex: Int?
        for (idx, undoID) in preVisibleUndoIDs.enumerated() {
            if let item = windowsByID[undoID],
               normalizedPlaced.contains(item.bundleIdentifier.lowercased()) {
                lowestPlacedIndex = idx
            }
        }
        guard let lowestPlacedIndex, lowestPlacedIndex > 0 else {
            return []
        }

        let raiseIDs = preVisibleUndoIDs[0...lowestPlacedIndex].filter { undoID in
            guard let item = windowsByID[undoID] else { return false }
            let bid = item.bundleIdentifier.lowercased()
            return !normalizedRehidden.contains(bid)
        }
        return Array(raiseIDs.prefix(16)).reversed()
    }

    static func mergedRestoreSnapshot(
        existing: WorkspaceProfileRestoreSnapshot?,
        incoming: WorkspaceProfileRestoreSnapshot
    ) -> WorkspaceProfileRestoreSnapshot {
        guard var merged = existing, merged.profileID == incoming.profileID else {
            return incoming
        }
        for item in incoming.preProfileWindows {
            let incomingElement = incoming.preProfileElementsByUndoID[item.id]
            let alreadyExists = merged.preProfileWindows.contains { existingItem in
                if let w1 = existingItem.windowNumber, let w2 = item.windowNumber, w1 == w2 {
                    return true
                }
                if existingItem.pid == item.pid,
                   let b1 = merged.preProfileElementsByUndoID[existingItem.id],
                   let b2 = incomingElement,
                   CFEqual(b1.element, b2.element) {
                    return true
                }
                return false
            }
            if !alreadyExists {
                merged.preProfileWindows.append(item)
                if let incomingElement {
                    merged.preProfileElementsByUndoID[item.id] = incomingElement
                }
            }
        }
        merged.unhiddenBundleIDs.formUnion(incoming.unhiddenBundleIDs)
        return merged
    }

    func hasRestoreSnapshot(forProfileID profileID: String, config: WindowSnapperConfig) -> Bool {
        config.activeProfileID == profileID && lastRestoreSnapshot?.profileID == profileID
    }

    func canRestorePreviousWorkspace(forProfileID profileID: String, config: WindowSnapperConfig) -> Bool {
        config.restorePreviousWorkspaceOnShortcutToggle
            && config.activeProfileID == profileID
            && lastRestoreSnapshot?.profileID == profileID
    }

    func toggleOrApplyProfile(
        _ profile: WorkspaceProfile,
        onPushUndoBatch: @escaping (WindowSnapUndoBatch) -> Void
    ) {
        let cfg = ConfigManager.shared.config.windowSnapper
        if canRestorePreviousWorkspace(forProfileID: profile.id, config: cfg) {
            restorePreviousWorkspace()
        } else {
            applyProfile(profile, onPushUndoBatch: onPushUndoBatch)
        }
    }

    func restorePreviousWorkspace(completion: (@MainActor () -> Void)? = nil) {
        guard !isRestoringWorkspace, let snapshot = lastRestoreSnapshot else {
            completion?()
            return
        }
        isRestoringWorkspace = true
        lastRestoreSnapshot = nil
        pendingAutoApplyState = .idle
        applyGeneration &+= 1
        isApplyingProfile = false
        placementTrackerTask?.cancel()
        placementTrackerTask = nil
        activeRulePlacements.removeAll()
        stopActiveRuleWatchers()
        overlayController.hideAllPreviews()

        var cfg = ConfigManager.shared.config.windowSnapper
        cfg.activeProfileID = snapshot.previousActiveProfileID
        cfg.displayLayouts = snapshot.previousDisplayLayouts
        ConfigManager.shared.config.windowSnapper = cfg

        if cfg.showSnapHUDToasts && !PermissionsManager.isRunningInDiagnosticMode {
            HUDToast.shared.showLoading(
                title: "Restoring layout",
                subtitle: "Returning windows before \(snapshot.profileName)…",
                tone: .accent(.indigo)
            )
        }

        displayRegistry.refresh(gaps: cfg.gaps)
        let displays = displayRegistry.connectedDisplays

        let restoreBatch = WindowSnapUndoBatch(
            title: "Restore pre-\(snapshot.profileName)",
            isProfileBatch: true,
            items: snapshot.preProfileWindows
        )

        axController.restoreUndoBatch(
            restoreBatch,
            displays: displays,
            overrideElements: snapshot.preProfileElementsByUndoID
        ) { [weak self] restoredCount in
            guard let self else {
                completion?()
                return
            }

            let finalizeVisibilityAndFocus: @MainActor () -> Void = {
                let rehiddenBIDs = snapshot.unhiddenBundleIDs.union(snapshot.newlyLaunchedBundleIDs)
                for bid in rehiddenBIDs {
                    for app in NSWorkspace.shared.runningApplications where !app.isTerminated
                        && (app.bundleIdentifier?.caseInsensitiveCompare(bid) == .orderedSame) {
                        let appAX = AXWindowController.applicationElement(for: app.processIdentifier)
                        _ = AXUIElementSetAttributeValue(appAX, kAXHiddenAttribute as CFString, kCFBooleanTrue)
                        _ = app.hide()
                    }
                }

                let selfID = Bundle.main.bundleIdentifier?.lowercased() ?? ""
                let prevFrontLower = snapshot.previouslyFrontmostBundleID?.lowercased()
                let wasToolboxFrontmost = prevFrontLower == selfID

                if !PermissionsManager.isRunningInDiagnosticMode,
                   wasToolboxFrontmost && snapshot.wasDashboardFocused,
                   let mainWin = MainWindowController.shared.currentWindow {
                    if mainWin.isMiniaturized {
                        mainWin.deminiaturize(nil)
                    }
                    if wasToolboxFrontmost {
                        mainWin.makeKeyAndOrderFront(nil)
                    } else {
                        mainWin.orderFront(nil)
                    }
                }

                if !PermissionsManager.isRunningInDiagnosticMode {
                    let undoIDsToRaise = Self.fullWindowUndoIDsToRaiseOnRestore(
                        preVisibleUndoIDs: snapshot.preVisibleWindowUndoIDs,
                        preProfileWindows: snapshot.preProfileWindows,
                        placedBundleIDs: snapshot.placedBundleIDs,
                        rehiddenBundleIDs: rehiddenBIDs
                    )
                    let windowsByID = Dictionary(uniqueKeysWithValues: snapshot.preProfileWindows.map { ($0.id, $0) })
                    let windowsBackToFront: [(pid: pid_t, elementBox: AXElementBox)] = undoIDsToRaise.compactMap { undoID in
                        guard let item = windowsByID[undoID],
                              let box = snapshot.preProfileElementsByUndoID[undoID] else {
                            return nil
                        }
                        return (pid: item.pid, elementBox: box)
                    }

                    // Toolbox was in front through a tool window (Image Studio, an editor): focus that
                    // window explicitly, or activation could pick the Dashboard. Only while one is open.
                    let toolWindowToFocus: NSWindow? = (prevFrontLower == selfID && !snapshot.wasDashboardFocused)
                        ? MainWindowController.shared.stackGuard.frontmostToolWindow()
                        : nil
                    let prevApp: NSRunningApplication? = {
                        guard let prevFrontLower else { return nil }
                        if prevFrontLower == selfID {
                            return (snapshot.wasDashboardFocused || toolWindowToFocus != nil) ? NSRunningApplication.current : nil
                        }
                        return NSWorkspace.shared.runningApplications.first(where: {
                            !$0.isTerminated && ($0.bundleIdentifier?.lowercased() == prevFrontLower)
                        })
                    }()

                    if !windowsBackToFront.isEmpty || prevApp != nil {
                        self.axController.raiseWindowsAndFocusApp(
                            windowsBackToFront: windowsBackToFront,
                            primaryApp: prevApp,
                            shouldActivateEachApp: true,
                            completion: {
                                // It may have closed or been minimized during the async AX pass.
                                guard let window = toolWindowToFocus,
                                      DashboardStackGuard.isToolWindow(window, dashboard: MainWindowController.shared.currentWindow)
                                else { return }
                                window.makeKeyAndOrderFront(nil)
                            }
                        )
                    }
                }

                self.isRestoringWorkspace = false

                DeveloperEventLog.shared.record(
                    .windowSnapper,
                    "Restored workspace before '\(snapshot.profileName)'",
                    detail: "windows restored: \(restoredCount)"
                )

                if cfg.showSnapHUDToasts {
                    let subtitle: String? = restoredCount > 0
                        ? "\(restoredCount) \(restoredCount == 1 ? "window" : "windows") restored"
                        : nil
                    HUDToast.shared.show(
                        title: "Restored previous layout",
                        subtitle: subtitle,
                        symbol: "arrow.uturn.backward.circle",
                        tone: .accent(.indigo)
                    )
                }

                self.syncActiveProfileWatchers(config: ConfigManager.shared.config)
                Task { @MainActor [weak weakSelf = self] in
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    weakSelf?.captureLiveDisplayWindowSnapshotIfSteady()
                }
                completion?()
            }

            if !snapshot.unminimizedElements.isEmpty {
                self.axController.minimizeElements(snapshot.unminimizedElements) {
                    finalizeVisibilityAndFocus()
                }
            } else {
                finalizeVisibilityAndFocus()
            }
        }
    }

    // MARK: - Live Preview & Apply

    func previewProfile(
        _ profile: WorkspaceProfile,
        config: WindowSnapperConfig,
        autoHideAfter: TimeInterval? = 3.0
    ) {
        displayRegistry.refresh(gaps: config.gaps)
        let displays = displayRegistry.connectedDisplays
        let effectiveRules = profile.effectiveAppRules(forDisplayCount: displays.count)
        if effectiveRules.filter(\.enabled).isEmpty {
            overlayController.showLayoutProfilePreview(
                profile: profile,
                displays: displays,
                config: config,
                autoHideAfter: autoHideAfter
            )
            return
        }
        let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let ignored = Set(config.ignoredBundleIDs)

        axController.inspectAllVisibleStandardWindows(ignoredBundleIDs: ignored) { [weak self] visibleWindows in
            guard let self else { return }
            let previewWindows = Self.nonOccludedWindows(
                visibleWindows,
                displays: displays,
                layerZeroEntries: AXWindowController.onScreenLayerZeroWindows(),
                ignoredOccluderPID: ProcessInfo.processInfo.processIdentifier
            )
            let previewItems = Self.buildDryRunPreview(
                profile: profile,
                displays: displays,
                visibleWindows: previewWindows,
                runningBundleIDs: runningIDs,
                config: config
            )
            self.overlayController.showProfileDryRunPreview(
                profile: profile,
                itemsByDisplay: previewItems,
                displays: displays,
                style: config.overlayStyle,
                autoHideAfter: autoHideAfter
            )
        }
    }

    func applyProfile(
        _ profile: WorkspaceProfile,
        onPushUndoBatch: @escaping (WindowSnapUndoBatch) -> Void
    ) {
        guard !isApplyingProfile else { return }
        overlayController.hideAllPreviews()
        suggestedTopologyProfileID = nil
        isApplyingProfile = true

        placementTrackerTask?.cancel()
        placementTrackerTask = nil
        activeRulePlacements.removeAll()
        applyGeneration &+= 1
        let gen = applyGeneration

        let initialCfg = ConfigManager.shared.config.windowSnapper
        displayRegistry.refresh(gaps: initialCfg.gaps)
        let displays = displayRegistry.connectedDisplays
        let ignored = Set(initialCfg.ignoredBundleIDs)

        if initialCfg.showSnapHUDToasts && !PermissionsManager.isRunningInDiagnosticMode {
            let matchedCount = min(max(displays.count, 1), profile.maxDisplayCount)
            let subtitle = profile.maxDisplayCount > 1
                ? "\(matchedCount) \(matchedCount == 1 ? "Display" : "Displays") · Arranging windows…"
                : "Arranging windows…"
            HUDToast.shared.showLoading(
                title: "Applying \(profile.name)",
                subtitle: subtitle,
                tone: .accent(.indigo)
            )
        }

        let previousActiveProfileID = Self.resolvedPreviousActiveProfileID(
            currentActiveProfileID: initialCfg.activeProfileID,
            applyingProfileID: profile.id
        )
        let previousDisplayLayouts = initialCfg.displayLayouts
        let previouslyFrontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let selfID = Bundle.main.bundleIdentifier?.lowercased() ?? ""
        let wasDashboardFocused = !PermissionsManager.isRunningInDiagnosticMode
            && NSApp.isActive
            && (MainWindowController.shared.currentWindow.map {
                DashboardStackGuard.isFocused($0, keyWindow: NSApp.keyWindow)
            } ?? false)
        let selfVisibleWindows = AXWindowController.standardSelfWindowsMainActor()

        let effectiveRules = profile.effectiveAppRules(forDisplayCount: displays.count)
        let enabledRules = effectiveRules.filter(\.enabled)
        let effectiveOverrides = profile.effectiveDisplayLayoutOverrides(
            for: displays,
            swapExternalDisplays: initialCfg.swapExternalDisplays
        )
        let targetBundleIDs = Set(enabledRules.map { $0.bundleIdentifier.lowercased() })
        let targetPIDs = NSWorkspace.shared.runningApplications
            .filter { !$0.isTerminated && targetBundleIDs.contains(($0.bundleIdentifier ?? "").lowercased()) }
            .map(\.processIdentifier)

        // Phase A: Capture pre-profile window frames before hiding/unhiding or moving anything
        axController.inspectAllVisibleStandardWindows(ignoredBundleIDs: ignored) { [weak self] preVisibleWindows in
            guard let self, self.applyGeneration == gen else { return }

            self.axController.windowsForApps(pids: targetPIDs) { [weak self] preTargetByPID in
                guard let self, self.applyGeneration == gen else { return }

                var snapshotWindows: [DiscoveredAXWindow] = preVisibleWindows
                let preVisibleCount = preVisibleWindows.count
                for (_, wins) in preTargetByPID {
                    for win in wins {
                        let alreadySeen = snapshotWindows.contains { existing in
                            if let w1 = existing.windowNumber, let w2 = win.windowNumber, w1 == w2 {
                                return true
                            }
                            return existing.pid == win.pid && CFEqual(existing.elementBox.element, win.elementBox.element)
                        }
                        if !alreadySeen {
                            snapshotWindows.append(win)
                        }
                    }
                }
                if targetBundleIDs.contains(selfID) {
                    for win in selfVisibleWindows {
                        let alreadySeen = snapshotWindows.contains { $0.pid == win.pid && $0.windowNumber == win.windowNumber }
                        if !alreadySeen {
                            snapshotWindows.append(win)
                        }
                    }
                }

                var preItems: [WindowSnapUndoItem] = []
                var preElements: [String: AXElementBox] = [:]
                for win in snapshotWindows {
                    let item = WindowSnapUndoItem(
                        pid: win.pid,
                        windowNumber: win.windowNumber,
                        bundleIdentifier: win.bundleIdentifier,
                        appName: win.appName,
                        windowTitle: win.title,
                        initialFrameAX: win.frameAX,
                        afterFrameAX: win.frameAX,
                        displaySignature: self.displayRegistry.display(containingAXRect: win.frameAX)?.signature,
                        zoneName: "Pre-Profile"
                    )
                    preItems.append(item)
                    preElements[item.id] = win.elementBox
                }
                let preVisibleWindowUndoIDs = preItems.prefix(preVisibleCount).map(\.id)

                var snapshot = WorkspaceProfileRestoreSnapshot(
                    profileID: profile.id,
                    profileName: profile.name,
                    previousActiveProfileID: previousActiveProfileID,
                    previousDisplayLayouts: previousDisplayLayouts,
                    preProfileWindows: preItems,
                    preProfileElementsByUndoID: preElements,
                    preVisibleWindowUndoIDs: preVisibleWindowUndoIDs,
                    placedBundleIDs: [],
                    unminimizedElements: [],
                    unhiddenBundleIDs: [],
                    newlyLaunchedBundleIDs: [],
                    wasDashboardFocused: wasDashboardFocused,
                    previouslyFrontmostBundleID: previouslyFrontmostBundleID
                )

                var restoredAnyAppOrWindow = false
                let alreadyVisibleTargetBIDs = Set(preVisibleWindows.map { $0.bundleIdentifier.lowercased() })
                var enteringBundleIDs = targetBundleIDs.subtracting(alreadyVisibleTargetBIDs)

                if profile.unminimizeAndUnhideApps {
                    for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
                        let bid = (app.bundleIdentifier ?? "").lowercased()
                        if targetBundleIDs.contains(bid), app.isHidden {
                            let appAX = AXWindowController.applicationElement(for: app.processIdentifier)
                            _ = AXUIElementSetAttributeValue(appAX, kAXHiddenAttribute as CFString, kCFBooleanFalse)
                            _ = app.unhide()
                            snapshot.unhiddenBundleIDs.insert(bid)
                            enteringBundleIDs.insert(bid)
                            restoredAnyAppOrWindow = true
                        }
                    }
                }

                // Store snapshot BEFORE updating ConfigManager so reloadAll -> refreshRestoreAvailability()
                // immediately observes the new restore snapshot for this active profile.
                if initialCfg.activeProfileID == profile.id {
                    self.lastRestoreSnapshot = Self.mergedRestoreSnapshot(
                        existing: self.lastRestoreSnapshot,
                        incoming: snapshot
                    )
                } else {
                    self.lastRestoreSnapshot = snapshot
                }

                // Phase B: Update config
                var cfg = ConfigManager.shared.config.windowSnapper
                cfg.activeProfileID = profile.id
                for overrideLayout in effectiveOverrides {
                    if let existingIdx = cfg.displayLayouts.firstIndex(where: {
                        DisplayRegistry.matchDisplay(for: overrideLayout.display, among: [$0.display]) != nil
                    }) {
                        cfg.displayLayouts[existingIdx].presetID = overrideLayout.presetID
                        cfg.displayLayouts[existingIdx].division = overrideLayout.division
                        cfg.displayLayouts[existingIdx].customZones = overrideLayout.customZones
                        cfg.displayLayouts[existingIdx].outerMarginPoints = overrideLayout.outerMarginPoints
                        cfg.displayLayouts[existingIdx].innerGapPoints = overrideLayout.innerGapPoints
                    } else {
                        cfg.displayLayouts.append(overrideLayout)
                    }
                }
                ConfigManager.shared.config.windowSnapper = cfg

                self.axController.unminimizeAndFetchWindowsForApps(
                    pids: targetPIDs,
                    unminimize: profile.unminimizeAndUnhideApps
                ) { [weak self] unminimizedElements, _ in
                    guard let self, self.applyGeneration == gen else { return }
                    if !unminimizedElements.isEmpty {
                        self.lastRestoreSnapshot?.unminimizedElements = unminimizedElements
                        restoredAnyAppOrWindow = true
                    }

                    let runPlacementPass: @MainActor () -> Void = { [weak self] in
                        self?.performInitialPlacementAndStartTracker(
                            generation: gen,
                            profile: profile,
                            displays: displays,
                            config: cfg,
                            ignoredBundleIDs: ignored,
                            enteringBundleIDs: enteringBundleIDs,
                            onPushUndoBatch: onPushUndoBatch
                        )
                    }

                    if restoredAnyAppOrWindow {
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 140_000_000)
                            guard self.applyGeneration == gen else { return }
                            runPlacementPass()
                        }
                    } else {
                        runPlacementPass()
                    }
                }
            }
        }
    }

    private func performInitialPlacementAndStartTracker(
        generation gen: UInt64,
        profile: WorkspaceProfile,
        displays: [ConnectedDisplay],
        config cfg: WindowSnapperConfig,
        ignoredBundleIDs ignored: Set<String>,
        enteringBundleIDs: Set<String>,
        onPushUndoBatch: @escaping (WindowSnapUndoBatch) -> Void
    ) {
        guard applyGeneration == gen else { return }

        let effectiveRules = profile.effectiveAppRules(forDisplayCount: displays.count)
        let enabledRules = effectiveRules.filter(\.enabled)
        let targetBundleIDs = Set(enabledRules.map { $0.bundleIdentifier.lowercased() })
        let targetPIDs = NSWorkspace.shared.runningApplications
            .filter { !$0.isTerminated && targetBundleIDs.contains(($0.bundleIdentifier ?? "").lowercased()) }
            .map(\.processIdentifier)

        axController.inspectAllVisibleStandardWindows(ignoredBundleIDs: ignored) { [weak self] visibleWindows in
            guard let self, self.applyGeneration == gen else { return }

            self.axController.windowsForApps(pids: targetPIDs) { [weak self] axWindowsByPID in
                guard let self, self.applyGeneration == gen else { return }

                var undoItems: [WindowSnapUndoItem] = []
                var placedCount = 0
                var launchingNames: [String] = []
                let group = DispatchGroup()
                var firstPlacedApp: NSRunningApplication?
                var placedWindowsInRuleOrder: [(pid: pid_t, elementBox: AXElementBox)] = []
                var placedBundleIDs: Set<String> = []

                for rule in enabledRules {
                    guard let resolvedTarget = Self.resolveTargetDisplay(
                        for: rule.targetDisplay,
                        fallback: profile.disconnectedFallback,
                        displays: displays,
                        swapExternalDisplays: cfg.swapExternalDisplays
                    ),
                    let zone = Self.resolveRuleZone(
                        rule: rule,
                        profile: profile,
                        on: resolvedTarget.display,
                        displays: displays,
                        config: cfg
                    ) else {
                        continue
                    }

                    let runningMatches = NSWorkspace.shared.runningApplications.filter {
                        !$0.isTerminated && ($0.bundleIdentifier?.caseInsensitiveCompare(rule.bundleIdentifier) == .orderedSame)
                    }
                    let isAppRunning = !runningMatches.isEmpty

                    var candidateWindows = visibleWindows.filter {
                        $0.bundleIdentifier.caseInsensitiveCompare(rule.bundleIdentifier) == .orderedSame
                    }
                    if candidateWindows.isEmpty {
                        for app in runningMatches {
                            let fallbackWins = (axWindowsByPID[app.processIdentifier] ?? []).filter {
                                !$0.isFullscreen && !$0.isMinimized && $0.frameAX.width >= 100 && $0.frameAX.height >= 80
                            }
                            candidateWindows.append(contentsOf: fallbackWins)
                        }
                    }

                    let selected = Self.selectWindows(for: rule, from: candidateWindows)
                    if !selected.isEmpty {
                        if firstPlacedApp == nil, let app = runningMatches.first {
                            firstPlacedApp = app
                        }
                        let frames = Self.tiledFrames(
                            count: selected.count,
                            inside: zone.frameInAX,
                            innerGap: CGFloat(cfg.gaps.innerGapPoints)
                        )
                        self.activeRulePlacements[rule.id] = ProfileRulePlacementEntry(
                            rule: rule,
                            targetDisplay: resolvedTarget.display,
                            zone: zone,
                            isAppOpen: true,
                            hasWindow: true,
                            isPositioned: false,
                            consecutiveVerifiedHits: 0,
                            snapAttempts: 1
                        )

                        for (idx, win) in selected.enumerated() {
                            placedWindowsInRuleOrder.append((pid: win.pid, elementBox: win.elementBox))
                            placedBundleIDs.insert(win.bundleIdentifier.lowercased())
                            let targetFrame = frames[idx]
                            let sourceDisp = self.displayRegistry.display(containingAXRect: win.frameAX)
                            let isEntering = enteringBundleIDs.contains(win.bundleIdentifier.lowercased())
                            let entryStart = (isEntering && cfg.windowAnimationSpeed.isAnimated)
                                ? SnapGeometry.slideInStartFrame(for: targetFrame, inside: resolvedTarget.display.usableAX)
                                : nil
                            group.enter()
                            self.axController.snapWindow(
                                win,
                                toAXFrame: targetFrame,
                                usableAXRect: resolvedTarget.display.usableAX,
                                sourceDisplayFrameAX: sourceDisp?.frameAX,
                                targetDisplayFrameAX: resolvedTarget.display.frameAX,
                                animationSpeed: cfg.windowAnimationSpeed,
                                entryStartFrameAX: entryStart
                            ) { [weak self] execResult in
                                if let self, let execResult {
                                    let undoItem = WindowSnapUndoItem(
                                        pid: win.pid,
                                        windowNumber: win.windowNumber,
                                        bundleIdentifier: win.bundleIdentifier,
                                        appName: win.appName,
                                        windowTitle: win.title,
                                        initialFrameAX: win.frameAX,
                                        afterFrameAX: execResult.appliedFrameAX,
                                        displaySignature: resolvedTarget.display.signature,
                                        zoneName: zone.name
                                    )
                                    self.axController.cacheElement(win.elementBox, forUndoItemID: undoItem.id)
                                    undoItems.append(undoItem)
                                    placedCount += 1

                                    if var restoreSnap = self.lastRestoreSnapshot {
                                        if let matchIdx = restoreSnap.preProfileWindows.firstIndex(where: { existingItem in
                                            if let w1 = existingItem.windowNumber, let w2 = win.windowNumber, w1 == w2 {
                                                return true
                                            }
                                            if existingItem.pid == win.pid,
                                               let box = restoreSnap.preProfileElementsByUndoID[existingItem.id],
                                               CFEqual(box.element, win.elementBox.element) {
                                                return true
                                            }
                                            return false
                                        }) {
                                            restoreSnap.preProfileWindows[matchIdx].afterFrameAX = execResult.appliedFrameAX
                                            self.lastRestoreSnapshot = restoreSnap
                                        }
                                    }

                                    if self.applyGeneration == gen, execResult.clampedForMinSize {
                                        self.activeRulePlacements[rule.id]?.lastClampedFramesByIndex[idx] = execResult.appliedFrameAX
                                    }
                                    if self.applyGeneration == gen,
                                       Self.isWindowFramePositionedCorrectly(
                                           actualFrameAX: execResult.appliedFrameAX,
                                           targetFrameAX: targetFrame,
                                           minSize: win.minSize,
                                           lastClampedFrameAX: execResult.clampedForMinSize ? execResult.appliedFrameAX : nil,
                                           usableAXRect: resolvedTarget.display.usableAX
                                       ) {
                                        self.activeRulePlacements[rule.id]?.isPositioned = true
                                    }
                                }
                                group.leave()
                            }
                        }
                    } else if candidateWindows.isEmpty && rule.launchIfNotRunning {
                        let lowerBID = rule.bundleIdentifier.lowercased()
                        if !isAppRunning {
                            self.lastRestoreSnapshot?.newlyLaunchedBundleIDs.insert(lowerBID)
                        }
                        launchingNames.append(rule.appName)
                        self.activeRulePlacements[rule.id] = ProfileRulePlacementEntry(
                            rule: rule,
                            targetDisplay: resolvedTarget.display,
                            zone: zone,
                            isAppOpen: isAppRunning,
                            hasWindow: false,
                            isPositioned: false,
                            consecutiveVerifiedHits: 0,
                            snapAttempts: 0,
                            didTriggerLaunchOrReopen: true
                        )
                        self.launchOrReopenApp(bundleIdentifier: rule.bundleIdentifier)
                    } else {
                        self.activeRulePlacements[rule.id] = ProfileRulePlacementEntry(
                            rule: rule,
                            targetDisplay: resolvedTarget.display,
                            zone: zone,
                            isAppOpen: isAppRunning,
                            hasWindow: !candidateWindows.isEmpty,
                            isPositioned: false,
                            consecutiveVerifiedHits: 2
                        )
                    }
                }

                self.lastRestoreSnapshot?.placedBundleIDs.formUnion(placedBundleIDs)

                group.notify(queue: .main) { [weak self] in
                    guard let self, self.applyGeneration == gen else { return }
                    self.pendingAutoApplyState = .idle
                    self.isApplyingProfile = false

                    if !undoItems.isEmpty {
                        let batch = WindowSnapUndoBatch(
                            title: "Profile '\(profile.name)'",
                            isProfileBatch: true,
                            items: undoItems
                        )
                        onPushUndoBatch(batch)
                    }

                    if !PermissionsManager.isRunningInDiagnosticMode,
                       (!placedWindowsInRuleOrder.isEmpty || firstPlacedApp != nil) {
                        self.axController.raiseWindowsAndFocusApp(
                            windowsBackToFront: Array(placedWindowsInRuleOrder.reversed()),
                            primaryApp: firstPlacedApp,
                            shouldActivateEachApp: true
                        )
                    }

                    DeveloperEventLog.shared.record(
                        .windowSnapper,
                        "Applied profile '\(profile.name)'",
                        detail: "placed: \(placedCount), launching: \(launchingNames.count)"
                    )

                    if cfg.showSnapHUDToasts {
                        let matchedCount = min(max(displays.count, 1), profile.maxDisplayCount)
                        let displayPrefix = profile.maxDisplayCount > 1
                            ? "\(matchedCount) \(matchedCount == 1 ? "Display" : "Displays") · "
                            : ""
                        if enabledRules.isEmpty {
                            HUDToast.shared.show(
                                title: profile.name,
                                subtitle: "\(displayPrefix)Layout applied",
                                symbol: "checkmark.circle.fill",
                                tone: .success
                            )
                        } else {
                            let placedWord = placedCount == 1 ? "window" : "windows"
                            let launchSuffix = launchingNames.isEmpty
                                ? ""
                                : ", opening \(launchingNames.joined(separator: ", "))"
                            HUDToast.shared.show(
                                title: profile.name,
                                subtitle: "\(displayPrefix)\(placedCount) \(placedWord) placed\(launchSuffix)",
                                symbol: "checkmark.circle.fill",
                                tone: .success
                            )
                        }
                    }

                    self.syncActiveProfileWatchers(config: ConfigManager.shared.config)
                    self.startPlacementReconciliationLoop(generation: gen, config: cfg)
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        guard let self, self.applyGeneration == gen else { return }
                        self.captureLiveDisplayWindowSnapshotIfSteady()
                    }
                }
            }
        }
    }

    // MARK: - App Launch / Reopen + Placement Verification Tracker

    private func launchOrReopenApp(bundleIdentifier: String) {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return
        }
        let openConfig = NSWorkspace.OpenConfiguration()
        openConfig.activates = true
        openConfig.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: appURL, configuration: openConfig) { _, _ in }
    }

    private func startPlacementReconciliationLoop(
        generation gen: UInt64,
        config cfg: WindowSnapperConfig
    ) {
        placementTrackerTask?.cancel()
        guard PermissionsManager.isProcessTrusted() else { return }

        placementTrackerTask = Task { @MainActor [weak self] in
            let maxTicks = 22
            let intervalSeconds = max(0.38, cfg.windowAnimationSpeed.snapDuration + 0.16)
            let intervalNs = UInt64(intervalSeconds * 1_000_000_000)

            for tick in 0..<maxTicks {
                try? await Task.sleep(nanoseconds: intervalNs)
                guard !Task.isCancelled, let self, self.applyGeneration == gen else { return }

                let pendingRuleIDs = self.activeRulePlacements.compactMap { ruleID, entry -> String? in
                    if entry.consecutiveVerifiedHits >= 2 { return nil }
                    if !entry.isAppOpen && !entry.rule.launchIfNotRunning { return nil }
                    return ruleID
                }
                if pendingRuleIDs.isEmpty {
                    return
                }

                var targetPIDs: [pid_t] = []
                var runningByRuleID: [String: [NSRunningApplication]] = [:]
                for ruleID in pendingRuleIDs {
                    guard let entry = self.activeRulePlacements[ruleID] else { continue }
                    let matches = NSWorkspace.shared.runningApplications.filter {
                        !$0.isTerminated && ($0.bundleIdentifier?.caseInsensitiveCompare(entry.rule.bundleIdentifier) == .orderedSame)
                    }
                    runningByRuleID[ruleID] = matches
                    for app in matches {
                        targetPIDs.append(app.processIdentifier)
                    }
                }

                let axWindowsByPID: [pid_t: [DiscoveredAXWindow]] = await withCheckedContinuation { continuation in
                    self.axController.windowsForApps(pids: targetPIDs) { result in
                        continuation.resume(returning: result)
                    }
                }
                guard !Task.isCancelled, self.applyGeneration == gen else { return }

                for ruleID in pendingRuleIDs {
                    guard var entry = self.activeRulePlacements[ruleID] else { continue }
                    let runningApps = runningByRuleID[ruleID] ?? []
                    entry.isAppOpen = !runningApps.isEmpty

                    guard !runningApps.isEmpty else {
                        self.activeRulePlacements[ruleID] = entry
                        continue
                    }

                    var candidateWindows: [DiscoveredAXWindow] = []
                    for app in runningApps {
                        let wins = (axWindowsByPID[app.processIdentifier] ?? []).filter {
                            !$0.isFullscreen && !$0.isMinimized && $0.frameAX.width >= 100 && $0.frameAX.height >= 80
                        }
                        candidateWindows.append(contentsOf: wins)
                    }

                    let selected = Self.selectWindows(for: entry.rule, from: candidateWindows)
                    if selected.isEmpty {
                        entry.hasWindow = !candidateWindows.isEmpty
                        entry.isPositioned = false
                        entry.consecutiveVerifiedHits = 0
                        if candidateWindows.isEmpty,
                           entry.didTriggerLaunchOrReopen,
                           !entry.didRetryActivateReopen,
                           tick >= 5,
                           let firstApp = runningApps.first,
                           firstApp.isFinishedLaunching {
                            entry.didRetryActivateReopen = true
                            _ = firstApp.activate()
                            self.launchOrReopenApp(bundleIdentifier: entry.rule.bundleIdentifier)
                        }
                        self.activeRulePlacements[ruleID] = entry
                        continue
                    }

                    entry.hasWindow = true
                    let frames = Self.tiledFrames(
                        count: selected.count,
                        inside: entry.zone.frameInAX,
                        innerGap: CGFloat(cfg.gaps.innerGapPoints)
                    )

                    var allPositioned = true
                    for (idx, win) in selected.enumerated() {
                        let targetFrame = frames[idx]
                        let ok = Self.isWindowFramePositionedCorrectly(
                            actualFrameAX: win.frameAX,
                            targetFrameAX: targetFrame,
                            minSize: win.minSize,
                            lastClampedFrameAX: entry.lastClampedFramesByIndex[idx],
                            usableAXRect: entry.targetDisplay.usableAX
                        )
                        if !ok {
                            allPositioned = false
                        }
                    }

                    if allPositioned {
                        entry.isPositioned = true
                        entry.consecutiveVerifiedHits += 1
                        self.activeRulePlacements[ruleID] = entry
                    } else {
                        entry.isPositioned = false
                        entry.consecutiveVerifiedHits = 0
                        guard entry.snapAttempts < 8 else {
                            entry.consecutiveVerifiedHits = 2
                            self.activeRulePlacements[ruleID] = entry
                            continue
                        }
                        entry.snapAttempts += 1
                        self.activeRulePlacements[ruleID] = entry

                        for (idx, win) in selected.enumerated() {
                            let targetFrame = frames[idx]
                            let alreadyPositioned = Self.isWindowFramePositionedCorrectly(
                                actualFrameAX: win.frameAX,
                                targetFrameAX: targetFrame,
                                minSize: win.minSize,
                                lastClampedFrameAX: entry.lastClampedFramesByIndex[idx],
                                usableAXRect: entry.targetDisplay.usableAX
                            )
                            guard !alreadyPositioned else { continue }

                            self.recordPreSnapWindowIfUnseen(win)
                            self.lastRestoreSnapshot?.placedBundleIDs.insert(win.bundleIdentifier.lowercased())
                            let sourceDisp = self.displayRegistry.display(containingAXRect: win.frameAX)
                            let entryStart = (entry.didTriggerLaunchOrReopen && entry.snapAttempts == 1 && cfg.windowAnimationSpeed.isAnimated)
                                ? SnapGeometry.slideInStartFrame(for: targetFrame, inside: entry.targetDisplay.usableAX)
                                : nil
                            self.axController.snapWindow(
                                win,
                                toAXFrame: targetFrame,
                                usableAXRect: entry.targetDisplay.usableAX,
                                sourceDisplayFrameAX: sourceDisp?.frameAX,
                                targetDisplayFrameAX: entry.targetDisplay.frameAX,
                                animationSpeed: cfg.windowAnimationSpeed,
                                entryStartFrameAX: entryStart
                            ) { [weak self] execResult in
                                guard let self, self.applyGeneration == gen, let execResult else { return }
                                if execResult.clampedForMinSize {
                                    self.activeRulePlacements[ruleID]?.lastClampedFramesByIndex[idx] = execResult.appliedFrameAX
                                }
                                if !PermissionsManager.isRunningInDiagnosticMode {
                                    self.axController.raiseWindowsAndFocusApp(
                                        windowsBackToFront: [(pid: win.pid, elementBox: win.elementBox)],
                                        primaryApp: nil,
                                        shouldActivateEachApp: false
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func recordPreSnapWindowIfUnseen(_ win: DiscoveredAXWindow) {
        guard var snapshot = lastRestoreSnapshot else { return }
        let bid = win.bundleIdentifier.lowercased()
        if snapshot.newlyLaunchedBundleIDs.contains(bid) {
            return
        }
        let exists = snapshot.preProfileWindows.contains { existing in
            if let w1 = existing.windowNumber, let w2 = win.windowNumber, w1 == w2 {
                return true
            }
            return existing.pid == win.pid && existing.windowTitle == win.title && !win.title.isEmpty
        }
        guard !exists else { return }

        let item = WindowSnapUndoItem(
            pid: win.pid,
            windowNumber: win.windowNumber,
            bundleIdentifier: win.bundleIdentifier,
            appName: win.appName,
            windowTitle: win.title,
            initialFrameAX: win.frameAX,
            afterFrameAX: win.frameAX,
            displaySignature: displayRegistry.display(containingAXRect: win.frameAX)?.signature,
            zoneName: "Pre-Profile"
        )
        snapshot.preProfileWindows.append(item)
        snapshot.preProfileElementsByUndoID[item.id] = win.elementBox
        lastRestoreSnapshot = snapshot
    }

    // MARK: - Active Profile New-Window Auto-Placement

    func syncActiveProfileWatchers(config fullConfig: ToolboxConfig) {
        stopActiveRuleWatchers()
        let ws = fullConfig.windowSnapper
        guard fullConfig.general.appEnabled,
              ws.enabled,
              PermissionsManager.isProcessTrusted(),
              let activeID = ws.activeProfileID,
              let activeProfile = ws.profiles.first(where: { $0.id == activeID }) else {
            return
        }

        let displays = displayRegistry.connectedDisplays
        let autoRules = activeProfile.effectiveAppRules(forDisplayCount: displays.count)
            .filter { $0.enabled && $0.autoPlaceNewWindowsWhileActive }
        guard !autoRules.isEmpty else { return }

        for rule in autoRules {
            activeWatchedRulesByBundleID[rule.bundleIdentifier.lowercased()] = (activeProfile, rule, ws)
        }

        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            if let bid = app.bundleIdentifier?.lowercased(), activeWatchedRulesByBundleID[bid] != nil {
                attachActiveRuleObserver(for: app, bundleKey: bid)
            }
        }

        workspaceLaunchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bid = app.bundleIdentifier?.lowercased() else { return }
            MainActor.assumeIsolated {
                guard let self, self.activeWatchedRulesByBundleID[bid] != nil else { return }
                self.attachActiveRuleObserver(for: app, bundleKey: bid)
            }
        }

        workspaceTerminateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            MainActor.assumeIsolated {
                guard let self,
                      let obs = self.activeRuleObservers.removeValue(forKey: pid) else { return }
                CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
            }
        }
    }

    private func attachActiveRuleObserver(for app: NSRunningApplication, bundleKey: String) {
        let pid = app.processIdentifier
        guard activeRuleObservers[pid] == nil else { return }
        let appAX = AXWindowController.applicationElement(for: pid)
        var obs: AXObserver?
        let callback: AXObserverCallback = { _, element, _, userInfo in
            guard let userInfo else { return }
            let box = Unmanaged<LaunchObserverBox>.fromOpaque(userInfo).takeUnretainedValue()
            let elBox = AXElementBox(element)
            Task { @MainActor in
                box.onWindowCreated(elBox)
            }
        }
        guard AXObserverCreate(pid, callback, &obs) == .success, let observer = obs else {
            return
        }
        let box = LaunchObserverBox { [weak self] elBox in
            self?.handleNewWindowCreatedForActiveProfile(elBox, pid: pid, bundleKey: bundleKey)
        }
        objc_setAssociatedObject(observer, &LaunchObserverBox.assocKey, box, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        let boxPtr = Unmanaged.passUnretained(box).toOpaque()
        _ = AXObserverAddNotification(observer, appAX, kAXWindowCreatedNotification as CFString, boxPtr)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        activeRuleObservers[pid] = observer
    }

    private func handleNewWindowCreatedForActiveProfile(_ elBox: AXElementBox, pid: pid_t, bundleKey: String) {
        guard let entry = activeWatchedRulesByBundleID[bundleKey] else { return }
        let gen = activeWatcherGeneration
        Task { @MainActor [weak self] in
            // Wait briefly for Electron/Chromium renderers to finalize standard subrole and initial frame
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard let self,
                  self.activeWatcherGeneration == gen,
                  self.activeWatchedRulesByBundleID[bundleKey] != nil else { return }
            let displays = self.displayRegistry.connectedDisplays
            guard let resolvedTarget = Self.resolveTargetDisplay(
                for: entry.rule.targetDisplay,
                fallback: entry.profile.disconnectedFallback,
                displays: displays,
                swapExternalDisplays: entry.config.swapExternalDisplays
            ),
            let zone = Self.resolveRuleZone(
                rule: entry.rule,
                profile: entry.profile,
                on: resolvedTarget.display,
                displays: displays,
                config: entry.config
            ) else {
                return
            }
            let windows = self.axController.windowsForAppSync(pid: pid)
            if let win = windows.first(where: {
                CFEqual($0.elementBox.element, elBox.element)
                    && !$0.isFullscreen && !$0.isMinimized
                    && $0.frameAX.width >= 100 && $0.frameAX.height >= 80
            }) {
                self.axController.snapWindow(
                    win,
                    toAXFrame: zone.frameInAX,
                    usableAXRect: resolvedTarget.display.usableAX,
                    sourceDisplayFrameAX: nil,
                    targetDisplayFrameAX: resolvedTarget.display.frameAX
                ) { _ in }
            }
        }
    }

    // MARK: - Capture Current Workspace as Profile

    func captureCurrentWorkspace(
        name: String,
        config: WindowSnapperConfig,
        completion: @escaping @MainActor (WorkspaceProfile) -> Void
    ) {
        displayRegistry.refresh(gaps: config.gaps)
        let displays = displayRegistry.connectedDisplays
        let ignored = Set(config.ignoredBundleIDs)

        axController.inspectAllVisibleStandardWindows(ignoredBundleIDs: ignored) { visibleWindows in
            var capturedRules: [ProfileAppRule] = []
            var seenBundles = Set<String>()

            for win in visibleWindows {
                guard !win.bundleIdentifier.isEmpty,
                      seenBundles.insert(win.bundleIdentifier.lowercased()).inserted else {
                    continue
                }
                let display = displays.first {
                    $0.frameAX.contains(CGPoint(x: win.frameAX.midX, y: win.frameAX.midY))
                } ?? displays.first(where: \.isMain) ?? displays.first

                guard let display else { continue }
                let layout = DisplayRegistry.layout(for: display.signature, in: config.displayLayouts)
                let zones = SnapGeometry.resolveZones(
                    layout: layout,
                    usableAXRect: display.usableAX,
                    primaryScreenHeight: display.primaryScreenHeight,
                    gaps: config.gaps
                )
                let matchedZoneID = SnapGeometry.closestZoneID(forAXFrame: win.frameAX, in: zones)
                let normRect = SnapGeometry.normalizedRect(forAXFrame: win.frameAX, inUsableAXRect: display.usableAX)
                let targetDisplay: ProfileTargetDisplay = display.isMain ? .main : .specific(display.signature)

                capturedRules.append(ProfileAppRule(
                    bundleIdentifier: win.bundleIdentifier,
                    appName: win.appName,
                    targetDisplay: targetDisplay,
                    targetZoneID: matchedZoneID ?? "custom:captured",
                    fallbackRect: normRect,
                    windowPolicy: .frontmost,
                    launchIfNotRunning: true
                ))
            }

            let boundSigs = displays.map(\.signature)
            let layoutOverrides = displays.compactMap { disp -> DisplayLayoutConfig? in
                if let existing = DisplayRegistry.layout(for: disp.signature, in: config.displayLayouts) {
                    return existing
                }
                return DisplayLayoutConfig(display: disp.signature)
            }

            let profile = WorkspaceProfile(
                name: name,
                symbolName: "rectangle.3.group",
                displayLayoutOverrides: layoutOverrides,
                appRules: capturedRules,
                boundDisplaySignatures: boundSigs
            )
            completion(profile)
        }
    }

    func captureCurrentWindowsForVariant(
        displayCount: Int,
        config: WindowSnapperConfig,
        completion: @escaping @MainActor (ProfileDisplayVariant) -> Void
    ) {
        displayRegistry.refresh(gaps: config.gaps)
        let displays = displayRegistry.connectedDisplays
        let roles = DisplayRegistry.assignLogicalRoles(
            for: displays,
            swapExternalDisplays: config.swapExternalDisplays
        )
        let roleByDisplayID = Dictionary(
            uniqueKeysWithValues: roles.map { ($0.value.displayID, $0.key) }
        )
        let ignored = Set(config.ignoredBundleIDs)

        axController.inspectAllVisibleStandardWindows(ignoredBundleIDs: ignored) { visibleWindows in
            let expectedRoles = ProfileDisplayRole.roles(forDisplayCount: displayCount)
            var slotLayouts: [ProfileDisplaySlotLayout] = []
            for role in expectedRoles {
                if let disp = roles[role],
                   let existingLayout = DisplayRegistry.layout(for: disp.signature, in: config.displayLayouts) {
                    slotLayouts.append(
                        ProfileDisplaySlotLayout(
                            role: role,
                            presetID: existingLayout.presetID,
                            division: existingLayout.division,
                            customZones: existingLayout.customZones,
                            outerMarginPoints: existingLayout.outerMarginPoints,
                            innerGapPoints: existingLayout.innerGapPoints
                        )
                    )
                } else {
                    slotLayouts.append(ProfileDisplaySlotLayout(role: role))
                }
            }

            var capturedRules: [ProfileAppRule] = []
            var seenBundles = Set<String>()

            for win in visibleWindows {
                guard !win.bundleIdentifier.isEmpty,
                      seenBundles.insert(win.bundleIdentifier.lowercased()).inserted else {
                    continue
                }
                let display = displays.first {
                    $0.frameAX.contains(CGPoint(x: win.frameAX.midX, y: win.frameAX.midY))
                } ?? displays.first(where: \.isMain) ?? displays.first
                guard let display else { continue }

                let role = roleByDisplayID[display.displayID] ?? .main
                guard expectedRoles.contains(role) else { continue }

                let layout = DisplayRegistry.layout(for: display.signature, in: config.displayLayouts)
                let zones = SnapGeometry.resolveZones(
                    layout: layout,
                    usableAXRect: display.usableAX,
                    primaryScreenHeight: display.primaryScreenHeight,
                    gaps: config.gaps
                )
                let matchedZoneID = SnapGeometry.closestZoneID(forAXFrame: win.frameAX, in: zones)
                let normRect = SnapGeometry.normalizedRect(forAXFrame: win.frameAX, inUsableAXRect: display.usableAX)

                capturedRules.append(ProfileAppRule(
                    bundleIdentifier: win.bundleIdentifier,
                    appName: win.appName,
                    targetDisplay: role.targetDisplay,
                    targetZoneID: matchedZoneID ?? "cell:0:0",
                    fallbackRect: normRect,
                    windowPolicy: .frontmost,
                    launchIfNotRunning: true
                ))
            }

            let variant = ProfileDisplayVariant(
                displayCount: displayCount,
                slotLayouts: slotLayouts,
                appRules: capturedRules
            )
            completion(variant)
        }
    }

    // MARK: - Display Topology Auto-Trigger

    static func topologyKey(
        for connectedDisplays: [ConnectedDisplay],
        swapExternalDisplays: Bool
    ) -> String {
        let connectedSigs = connectedDisplays.map(\.signature)
        return "\(connectedDisplays.count)|\(swapExternalDisplays)|\(connectedSigs.map(\.stableStorageKey).sorted().joined(separator: "|"))"
    }

    func seedCurrentTopology(
        connectedDisplays: [ConnectedDisplay],
        swapExternalDisplays: Bool
    ) {
        guard !connectedDisplays.isEmpty else { return }
        pendingAutoApplyState = .idle
        lastAutoTriggeredTopologyKey = Self.topologyKey(
            for: connectedDisplays,
            swapExternalDisplays: swapExternalDisplays
        )
        lastObservedConnectedDisplays = connectedDisplays
        captureLiveDisplayWindowSnapshotIfSteady(displays: connectedDisplays)
    }

    /// A display-count reduction (a monitor was unplugged or the topology went
    /// from extended to mirrored) must not re-apply a Workspace Profile: the
    /// variant that matches the reduced count is often an unedited skeleton,
    /// so applying it would rearrange windows on displays the user left unset.
    /// Instead, restore the pre-disconnect visible windows and focus on any
    /// unset surviving display once macOS settles.
    static func autoApplyProfileShouldSkipForReducedDisplayCount(
        newTopologyKey: String,
        previousTopologyKey: String?
    ) -> Bool {
        guard let previous = previousTopologyKey,
              let newCount = Int(newTopologyKey.prefix(while: { $0.isNumber })),
              let prevCount = Int(previous.prefix(while: { $0.isNumber })) else {
            return false
        }
        return newCount < prevCount
    }

    // MARK: - Unset Display Snapshot & Restore on Disconnect

    /// Filters a front-to-back window list down to windows that are actually
    /// visible (not completely occluded by windows in front of them) within
    /// `displayBounds`.
    static func visibleNonOccludedEntries(
        _ frontToBack: [DisplayWindowSnapshotEntry],
        within displayBounds: CGRect,
        ignoredOccluderPID: pid_t? = nil
    ) -> [DisplayWindowSnapshotEntry] {
        let fractions: [CGFloat] = [0.1, 0.3, 0.5, 0.7, 0.9]
        var kept: [DisplayWindowSnapshotEntry] = []
        var keptRects: [CGRect] = []
        for entry in frontToBack {
            let clipped = entry.frameAX.intersection(displayBounds)
            guard !clipped.isNull, clipped.width > 1, clipped.height > 1 else { continue }
            var hasUncoveredSample = false
            outer: for fx in fractions {
                let x = clipped.minX + clipped.width * fx
                for fy in fractions {
                    let y = clipped.minY + clipped.height * fy
                    let pt = CGPoint(x: x, y: y)
                    let covered = keptRects.contains { rect in
                        rect.insetBy(dx: -2, dy: -2).contains(pt)
                    }
                    if !covered {
                        hasUncoveredSample = true
                        break outer
                    }
                }
            }
            if hasUncoveredSample {
                kept.append(entry)
                if entry.pid != ignoredOccluderPID {
                    keptRects.append(clipped)
                }
            }
        }
        return kept
    }

    /// Filters on-screen windows down to those that are actually visible (not
    /// fully covered by a window in front of them) on at least one display.
    static func nonOccludedWindows(
        _ windows: [DiscoveredAXWindow],
        displays: [ConnectedDisplay],
        layerZeroEntries: [CGWindowLayerZeroEntry],
        ignoredOccluderPID: pid_t? = nil
    ) -> [DiscoveredAXWindow] {
        guard !windows.isEmpty, !layerZeroEntries.isEmpty else { return [] }
        let entries = layerZeroEntries.map {
            DisplayWindowSnapshotEntry(
                windowNumber: $0.windowNumber,
                pid: $0.ownerPID,
                bundleIdentifier: "",
                frameAX: $0.boundsAX,
                title: $0.title
            )
        }
        var visibleWindowNumbers = Set<Int>()
        if displays.isEmpty {
            visibleWindowNumbers.formUnion(entries.map(\.windowNumber))
        } else {
            for display in displays {
                for entry in visibleNonOccludedEntries(
                    entries,
                    within: display.frameAX,
                    ignoredOccluderPID: ignoredOccluderPID
                ) {
                    visibleWindowNumbers.insert(entry.windowNumber)
                }
            }
        }
        return windows.filter { win in
            guard !win.isMinimized, !win.isFullscreen, let windowNumber = win.windowNumber else {
                return false
            }
            return visibleWindowNumbers.contains(windowNumber)
        }
    }

    /// Builds a per-display snapshot of visible (non-occluded) layer-0 windows
    /// in front-to-back z-order.
    static func buildDisplayWindowSnapshot(
        displays: [ConnectedDisplay],
        layerZeroEntries: [CGWindowLayerZeroEntry],
        bundleIDByPID: [pid_t: String],
        ignoredBundleIDs: Set<String> = [],
        capturedAt: Date = Date()
    ) -> DisplayWindowSnapshot {
        let ignoredLower = Set(ignoredBundleIDs.map { $0.lowercased() })
        var groupedByDisplayID: [CGDirectDisplayID: [DisplayWindowSnapshotEntry]] = [:]

        for entry in layerZeroEntries {
            guard entry.boundsAX.width >= 100,
                  entry.boundsAX.height >= 80,
                  let bundleID = bundleIDByPID[entry.ownerPID],
                  !bundleID.isEmpty,
                  !ignoredLower.contains(bundleID.lowercased()) else {
                continue
            }
            let midpoint = CGPoint(x: entry.boundsAX.midX, y: entry.boundsAX.midY)
            let targetDisplay: ConnectedDisplay? =
                displays.first(where: { $0.frameAX.contains(midpoint) })
                ?? displays.max(by: { lhs, rhs in
                    let lInter = lhs.frameAX.intersection(entry.boundsAX)
                    let rInter = rhs.frameAX.intersection(entry.boundsAX)
                    let lArea = lInter.isNull ? 0 : lInter.width * lInter.height
                    let rArea = rInter.isNull ? 0 : rInter.width * rInter.height
                    return lArea < rArea
                }).flatMap { best in
                    let inter = best.frameAX.intersection(entry.boundsAX)
                    return (!inter.isNull && inter.width * inter.height > 0) ? best : nil
                }
            guard let targetDisplay else { continue }
            groupedByDisplayID[targetDisplay.displayID, default: []].append(
                DisplayWindowSnapshotEntry(
                    windowNumber: entry.windowNumber,
                    pid: entry.ownerPID,
                    bundleIdentifier: bundleID,
                    frameAX: entry.boundsAX,
                    title: entry.title
                )
            )
        }

        let screens = displays.map { disp in
            let frontToBack = groupedByDisplayID[disp.displayID] ?? []
            let visible = visibleNonOccludedEntries(frontToBack, within: disp.frameAX)
            return DisplayScreenSnapshot(signature: disp.signature, windows: visible)
        }
        return DisplayWindowSnapshot(
            displayCount: displays.count,
            screens: screens,
            capturedAt: capturedAt
        )
    }

    /// Returns surviving displays that have no enabled app rules assigned in
    /// the profile's reduced-count variant.
    static func unsetSurvivingDisplays(
        profile: WorkspaceProfile,
        previousConnected: [ConnectedDisplay],
        newConnected: [ConnectedDisplay],
        config: WindowSnapperConfig
    ) -> [ConnectedDisplay] {
        guard previousConnected.count > newConnected.count,
              !newConnected.isEmpty else {
            return []
        }
        let exactReducedVariant = profile.displayVariants.first { $0.displayCount == newConnected.count }
        let reducedRules: [ProfileAppRule]
        if let exactReducedVariant {
            reducedRules = ProfileDisplayVariant.deduplicatedRules(exactReducedVariant.appRules).filter(\.enabled)
        } else if profile.displayVariants.isEmpty {
            reducedRules = ProfileDisplayVariant.deduplicatedRules(profile.appRules).filter(\.enabled)
        } else {
            reducedRules = []
        }
        var assignedDisplayIDs = Set<CGDirectDisplayID>()
        for rule in reducedRules {
            if let resolved = Self.resolveTargetDisplay(
                for: rule.targetDisplay,
                fallback: profile.disconnectedFallback,
                displays: newConnected,
                swapExternalDisplays: config.swapExternalDisplays
            ), !resolved.usedFallback {
                assignedDisplayIDs.insert(resolved.display.displayID)
            }
        }
        return newConnected.filter { !assignedDisplayIDs.contains($0.displayID) }
    }

    /// Restores the pre-disconnect visible windows and active app focus on any
    /// surviving displays that have no profile rules assigned, leaving windows
    /// from disconnected displays (e.g. Chrome) open quietly behind them.
    func restoreUnsetDisplaysAfterDisconnect(
        profile: WorkspaceProfile,
        previousConnected: [ConnectedDisplay],
        preDisconnectSnapshot: DisplayWindowSnapshot
    ) {
        guard !PermissionsManager.isRunningInDiagnosticMode else { return }
        let cfg = ConfigManager.shared.config.windowSnapper
        displayRegistry.refresh(gaps: cfg.gaps)
        let displays = displayRegistry.connectedDisplays
        guard !displays.isEmpty,
              displays.count < previousConnected.count else {
            captureLiveDisplayWindowSnapshotIfSteady()
            return
        }
        let unsetDisplays = Self.unsetSurvivingDisplays(
            profile: profile,
            previousConnected: previousConnected,
            newConnected: displays,
            config: cfg
        )
        guard !unsetDisplays.isEmpty else {
            captureLiveDisplayWindowSnapshotIfSteady()
            return
        }

        let orderedEntries: [(display: ConnectedDisplay, entry: DisplayWindowSnapshotEntry)] = unsetDisplays.flatMap { disp in
            preDisconnectSnapshot.windows(for: disp.signature).map { (display: disp, entry: $0) }
        }
        guard !orderedEntries.isEmpty else {
            captureLiveDisplayWindowSnapshotIfSteady()
            return
        }

        let selfPID = ProcessInfo.processInfo.processIdentifier
        let runningByPID: [pid_t: NSRunningApplication] = Dictionary(
            uniqueKeysWithValues: NSWorkspace.shared.runningApplications
                .filter { !$0.isTerminated && !$0.isHidden }
                .map { ($0.processIdentifier, $0) }
        )
        var externalPIDSet = Set<pid_t>()
        for item in orderedEntries where item.entry.pid != selfPID {
            if runningByPID[item.entry.pid] != nil {
                externalPIDSet.insert(item.entry.pid)
            }
        }
        let externalPIDs = Array(externalPIDSet)
        let selfWindows = AXWindowController.standardSelfWindowsMainActor()
        let capturedGeneration = applyGeneration

        axController.windowsForApps(pids: externalPIDs) { [weak self] axWindowsByPID in
            guard let self, self.applyGeneration == capturedGeneration else { return }

            var usedKeys = Set<String>()
            var matched: [(display: ConnectedDisplay, entry: DisplayWindowSnapshotEntry, win: DiscoveredAXWindow)] = []

            for item in orderedEntries {
                let candidates: [DiscoveredAXWindow]
                if item.entry.pid == selfPID {
                    candidates = selfWindows
                } else if runningByPID[item.entry.pid] != nil {
                    candidates = axWindowsByPID[item.entry.pid] ?? []
                } else {
                    continue
                }
                let valid = candidates.filter { win in
                    guard !win.isMinimized, !win.isFullscreen else { return false }
                    let key = win.windowNumber.map { "\($0)" } ?? "\(win.pid):\(win.title)"
                    return !usedKeys.contains(key)
                }
                let found = valid.first(where: { $0.windowNumber == item.entry.windowNumber })
                    ?? (!item.entry.title.isEmpty ? valid.first(where: { $0.title == item.entry.title }) : nil)
                    ?? valid.first
                guard let found else { continue }
                let key = found.windowNumber.map { "\($0)" } ?? "\(found.pid):\(found.title)"
                usedKeys.insert(key)
                matched.append((display: item.display, entry: item.entry, win: found))
            }

            guard !matched.isEmpty else {
                self.captureLiveDisplayWindowSnapshotIfSteady()
                return
            }

            for item in matched where !item.win.frameAX.intersects(item.display.frameAX) {
                self.axController.snapWindow(
                    item.win,
                    toAXFrame: item.entry.frameAX,
                    usableAXRect: item.display.usableAX,
                    sourceDisplayFrameAX: nil,
                    targetDisplayFrameAX: item.display.frameAX
                ) { _ in }
            }

            // Windows go back to their displays, but the Dashboard is never raised or focused here:
            // it only comes to the front when you open it.
            let dashboardNumber = MainWindowController.shared.currentWindow?.windowNumber
            let raisable = matched.filter { !($0.win.pid == selfPID && $0.win.windowNumber == dashboardNumber) }
            guard !raisable.isEmpty else {
                self.captureLiveDisplayWindowSnapshotIfSteady()
                return
            }
            let windowsBackToFront = raisable.reversed().map {
                (pid: $0.win.pid, elementBox: $0.win.elementBox)
            }
            let primaryPID = raisable[0].win.pid
            let primaryApp: NSRunningApplication? = primaryPID == selfPID
                ? NSRunningApplication.current
                : runningByPID[primaryPID]

            self.axController.raiseWindowsAndFocusApp(
                windowsBackToFront: windowsBackToFront,
                primaryApp: primaryApp,
                shouldActivateEachApp: true
            ) { [weak self] in
                self?.captureLiveDisplayWindowSnapshotIfSteady()
            }
        }
    }

    func handleDisplaysReconfigured(
        connectedDisplays: [ConnectedDisplay],
        config: WindowSnapperConfig,
        onPushUndoBatch: @escaping (WindowSnapUndoBatch) -> Void
    ) {
        isDisplayReconfigurationInFlight = false
        guard !connectedDisplays.isEmpty else { return }
        let connectedSigs = connectedDisplays.map(\.signature)
        let topologyKey = Self.topologyKey(
            for: connectedDisplays,
            swapExternalDisplays: config.swapExternalDisplays
        )
        guard topologyKey != lastAutoTriggeredTopologyKey else {
            captureLiveDisplayWindowSnapshotIfSteady(displays: connectedDisplays)
            return
        }
        let previousKey = lastAutoTriggeredTopologyKey
        let previousDisplays = lastObservedConnectedDisplays
        let preDisconnectSnapshot = lastDisplayWindowSnapshot
        lastAutoTriggeredTopologyKey = topologyKey
        lastObservedConnectedDisplays = connectedDisplays

        if let autoID = config.autoApplyProfileID,
           let autoProfile = config.profiles.first(where: { $0.id == autoID }) {
            suggestedTopologyProfileID = nil
            if Self.autoApplyProfileShouldSkipForReducedDisplayCount(
                newTopologyKey: topologyKey,
                previousTopologyKey: previousKey
            ) {
                DeveloperEventLog.shared.record(
                    .windowSnapper,
                    "Skipped auto-apply on display disconnect for '\(autoProfile.name)'",
                    detail: "displays: \(previousDisplays.count) -> \(connectedDisplays.count)"
                )
                let unsetDisplays = Self.unsetSurvivingDisplays(
                    profile: autoProfile,
                    previousConnected: previousDisplays,
                    newConnected: connectedDisplays,
                    config: config
                )
                if !unsetDisplays.isEmpty,
                   let preDisconnectSnapshot,
                   preDisconnectSnapshot.displayCount >= previousDisplays.count,
                   !PermissionsManager.isRunningInDiagnosticMode {
                    let capturedGeneration = applyGeneration
                    Task { @MainActor [weak self] in
                        // Give the window server time to finish relocating
                        // orphaned windows onto the surviving display(s).
                        try? await Task.sleep(nanoseconds: 900_000_000)
                        guard let self, self.applyGeneration == capturedGeneration else { return }
                        self.restoreUnsetDisplaysAfterDisconnect(
                            profile: autoProfile,
                            previousConnected: previousDisplays,
                            preDisconnectSnapshot: preDisconnectSnapshot
                        )
                    }
                } else {
                    captureLiveDisplayWindowSnapshotIfSteady(displays: connectedDisplays)
                }
                return
            }
            cancelInFlightApply()
            pendingAutoApplyState = .inFlight(previousTopologyKey: previousKey)
            DeveloperEventLog.shared.record(
                .windowSnapper,
                "Auto-applying profile '\(autoProfile.name)' on display change",
                detail: "displays: \(previousDisplays.count) -> \(connectedDisplays.count)"
            )
            applyProfile(autoProfile, onPushUndoBatch: onPushUndoBatch)
            return
        }

        for profile in config.profiles where profile.topologyTriggerMode != .off && !profile.boundDisplaySignatures.isEmpty {
            if DisplayRegistry.topologiesMatch(bound: profile.boundDisplaySignatures, connected: connectedSigs) {
                switch profile.topologyTriggerMode {
                case .off:
                    break
                case .askViaHUD:
                    suggestedTopologyProfileID = profile.id
                    HUDToast.shared.show(
                        title: "Displays match '\(profile.name)'. Apply it from the menu bar.",
                        symbol: "display.2",
                        tone: .accent(.indigo),
                        duration: 4.0
                    )
                case .autoApply:
                    cancelInFlightApply()
                    pendingAutoApplyState = .inFlight(previousTopologyKey: previousKey)
                    DeveloperEventLog.shared.record(
                        .windowSnapper,
                        "Auto-applying topology-bound profile '\(profile.name)'",
                        detail: "displays: \(previousDisplays.count) -> \(connectedDisplays.count)"
                    )
                    applyProfile(profile, onPushUndoBatch: onPushUndoBatch)
                }
                return
            }
        }
        suggestedTopologyProfileID = nil
        captureLiveDisplayWindowSnapshotIfSteady(displays: connectedDisplays)
    }
}

private final class LaunchObserverBox: NSObject {
    nonisolated(unsafe) static var assocKey: UInt8 = 0
    let onWindowCreated: @MainActor (AXElementBox) -> Void

    init(onWindowCreated: @escaping @MainActor (AXElementBox) -> Void) {
        self.onWindowCreated = onWindowCreated
    }
}
