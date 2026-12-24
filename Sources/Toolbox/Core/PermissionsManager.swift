import AppKit
import ApplicationServices
import Combine
import IOKit.hidsystem

@MainActor
final class PermissionsManager: ObservableObject {
    static let shared = PermissionsManager()

    static let accessibilitySettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
    )!
    static let legacyAccessibilitySettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )!
    static let screenRecordingSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture"
    )!
    static let legacyScreenRecordingSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    )!

    private static let awaitingGrantWindowSeconds: TimeInterval = 180
    static let pendingInputMonitoringReadyToastKey = "toolbox.pendingInputMonitoringReadyToastAt"
    static let pendingInputMonitoringFromDashboardKey = "toolbox.pendingInputMonitoringFromDashboard"

    static let inputMonitoringSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ListenEvent"
    )!
    static let legacyInputMonitoringSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
    )!

    @Published private(set) var isAccessibilityGranted: Bool = false
    @Published private(set) var simulatedAccessibilityGranted: Bool? = nil
    @Published private(set) var isInputMonitoringGranted: Bool = false
    @Published private(set) var simulatedInputMonitoringGranted: Bool? = nil
    @Published var isPresentingOnboardingModal: Bool = false
    @Published private(set) var isAwaitingAccessibilityGrant: Bool = false
    @Published private(set) var hasAttemptedGrantWithoutSuccess: Bool = false
    @Published private(set) var isResettingAccessibility: Bool = false
    @Published private(set) var isAwaitingInputMonitoringGrant: Bool = false
    @Published private(set) var hasAttemptedInputMonitoringGrantWithoutSuccess: Bool = false
    @Published private(set) var isResettingInputMonitoring: Bool = false
    /// Screen Recording grant shared by every feature (`simulatedScreenRecordingGranted` wins
    /// in tests and snapshots). Feature modules forward their `screenRecordingGranted` here.
    /// Written only by `PermissionsManager+ScreenRecording.swift` (internal setters because
    /// that extension lives in its own file).
    @Published internal(set) var isScreenRecordingGranted: Bool = false
    @Published internal(set) var simulatedScreenRecordingGranted: Bool? = nil
    /// Default Screen Recording request (features without their own flow) is waiting for a grant.
    @Published internal(set) var isAwaitingScreenRecordingGrant: Bool = false
    /// Every Screen Recording check, so feature modules can finish their own request flows.
    let screenRecordingChecks = PassthroughSubject<ScreenRecordingCheck, Never>()
    var lastActualScreenRecordingGranted: Bool = false
    var screenRecordingAwaitingDeadline: Date?
    var screenRecordingPollTask: Task<Void, Never>?

    let isAdHocSigned: Bool

    var onAccessibilityChanged: ((Bool) -> Void)?
    var onInputMonitoringChanged: ((Bool) -> Void)?
    var onReturnToAppRequested: (() -> Void)?

    private var lastActualAccessibilityGranted: Bool = false
    private var lastActualInputMonitoringGranted: Bool = false
    private var timer: Timer?
    private var fastPollTimer: Timer?
    private var promptMonitorTimer: Timer?
    private var awaitingGrantDeadline: Date?
    private var isRequestInFlight: Bool = false
    private var didVisitSystemSettingsWhileAwaiting: Bool = false
    /// The Accessibility request started in the Dashboard; only then does a grant bring it back.
    private var accessibilityRequestFromDashboard = false
    private var inputMonitoringRequestFromDashboard = false
    private var awaitingInputMonitoringGrantDeadline: Date?
    private var recentInputMonitoringGrantUntil: Date = .distantPast
    private var isInputMonitoringRequestInFlight: Bool = false
    private var didVisitSystemSettingsWhileAwaitingInputMonitoring: Bool = false
    private var inputMonitoringPromptTimer: Timer?
    private var inputMonitoringSheetWaitTask: Task<Void, Never>?
    private var liveProbedInputMonitoringValue: Bool? = nil
    private var isInputMonitoringProbeInFlight: Bool = false
    private var needsFollowUpInputMonitoringProbe: Bool = false
    private var hasPromptedInputMonitoringThisSession: Bool = false
    private var inputMonitoringPollTask: Task<Void, Never>?
    private var axNotificationHoldoffUntil: Date = .distantPast
    private var ignoringSelfPostedNotificationUntil: Date = .distantPast
    private var nextAllowedCacheFlushAt: Date = .distantPast
    private var activeObserver: NSObjectProtocol?
    private var workspaceActivateObserver: NSObjectProtocol?
    private var distributedAccessibilityObserver: NSObjectProtocol?

    private typealias TCCAccessCheckAuditTokenFunc = @convention(c) (
        CFString,
        UnsafePointer<audit_token_t>,
        CFDictionary?
    ) -> UInt8

    nonisolated private static let tccAccessCheckAuditTokenSymbol: TCCAccessCheckAuditTokenFunc? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_LAZY),
              let sym = dlsym(handle, "TCCAccessCheckAuditToken") else {
            return nil
        }
        return unsafeBitCast(sym, to: TCCAccessCheckAuditTokenFunc.self)
    }()

    nonisolated private static let currentAuditToken: audit_token_t? = {
        var token = audit_token_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<audit_token_t>.size / MemoryLayout<natural_t>.size
        )
        let kr = withUnsafeMutablePointer(to: &token) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_AUDIT_TOKEN), intPtr, &count)
            }
        }
        return kr == KERN_SUCCESS ? token : nil
    }()

    /// Queries `tccd` directly for `kTCCServiceAccessibility` using the current process's `audit_token_t`.
    /// Unlike `TCCAccessPreflight` (which passes `target_token == nil` and caches permanently in
    /// `TCC.framework`'s in-process dictionary for `.app` bundles) and `AXIsProcessTrusted()` (which caches
    /// in `HIServices`'s `cacheDict`), `TCCAccessCheckAuditToken` with a non-null `audit_token_t` is never
    /// cached in-process.
    nonisolated static func tccCheckAccessibilityGranted() -> Bool? {
        guard let checkFn = tccAccessCheckAuditTokenSymbol,
              var token = currentAuditToken else {
            return nil
        }
        let result = withUnsafePointer(to: &token) { ptr in
            checkFn("kTCCServiceAccessibility" as CFString, ptr, nil)
        }
        return result != 0
    }

    nonisolated static func checkInputMonitoringGranted() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    var actualInputMonitoringGranted: Bool {
        liveProbedInputMonitoringValue ?? Self.checkInputMonitoringGranted()
    }

    /// True while awaiting or right after granting Input Monitoring so macOS System Settings'
    /// "Quit & Reopen" button can terminate and relaunch Toolbox even when `dockQuitBehavior == .closeWindow`.
    var shouldAllowSystemQuitAndReopenForInputMonitoring: Bool {
        isAwaitingInputMonitoringGrant || Date() <= recentInputMonitoringGrantUntil
    }

    nonisolated(unsafe) private static var cachedLiveTrustedState: Bool = (
        tccCheckAccessibilityGranted() ?? AXIsProcessTrusted()
    )

    /// Ground-truth Accessibility check that queries `tccd` directly (bypassing `HIServices`'s
    /// stale in-process `cacheDict`) and keeps `cachedLiveTrustedState` updated.
    nonisolated static func isProcessTrusted() -> Bool {
        let trusted = tccCheckAccessibilityGranted() ?? AXIsProcessTrusted()
        cachedLiveTrustedState = trusted
        return trusted
    }

    /// Zero-XPC fast path for real-time `CGEventTap` callbacks.
    nonisolated static func isProcessTrustedFast() -> Bool {
        cachedLiveTrustedState
    }

    /// Posts `com.apple.accessibility.api` on the distributed notification center so `HIServices`'s
    /// internal `apiNotifyCallback` clears its in-process `cacheDict`.
    nonisolated static func flushHIServicesAccessibilityCache() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDistributedCenter(),
            CFNotificationName("com.apple.accessibility.api" as CFString),
            nil,
            nil,
            true
        )
    }

    var actualAccessibilityGranted: Bool {
        Self.isProcessTrusted()
    }

    nonisolated static func shouldRearmEventTap(
        for type: CGEventType,
        isTrusted: Bool = isProcessTrustedFast()
    ) -> Bool {
        type == .tapDisabledByTimeout && isTrusted
    }

    nonisolated static var isRunningInDiagnosticMode: Bool {
        let args = CommandLine.arguments
        return args.contains("--self-test")
            || args.contains("--snapshot-ui")
            || args.contains("--ocr-file")
            || args.contains("--ocr-capture")
            || args.contains("--check-screen-recording")
            || args.contains("--check-input-monitoring")
    }

    private init() {
        let actual = Self.isProcessTrusted()
        lastActualAccessibilityGranted = actual
        isAccessibilityGranted = actual
        let actualInput = Self.checkInputMonitoringGranted()
        lastActualInputMonitoringGranted = actualInput
        isInputMonitoringGranted = actualInput
        let actualScreen = ScreenCapturePermission.isGranted
        lastActualScreenRecordingGranted = actualScreen
        isScreenRecordingGranted = actualScreen
        isAdHocSigned = RuntimeDiagnosticsSnapshot.inspectCodeSignature().isAdHoc

        let bgTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshInBackground()
            }
        }
        RunLoop.main.add(bgTimer, forMode: .common)
        timer = bgTimer

        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleAppDidBecomeActive()
            }
        }

        workspaceActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let bundleID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier
            Task { @MainActor [weak self] in
                self?.handleWorkspaceAppActivated(bundleID: bundleID)
            }
        }

        distributedAccessibilityObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.accessibility.api"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleDistributedAccessibilityNotification()
            }
        }
    }

    /// Raw system grant reads. Each is a blocking TCC / IOHID / CoreGraphics call of a few
    /// milliseconds, so the 1 Hz poll takes them off the main thread (`refreshInBackground`).
    private struct SystemGrantProbe: Sendable {
        let tccAccessibility: Bool?
        /// `AXIsProcessTrusted()`; nil when skipped (TCC answered and the HIServices holdoff is active).
        let axCached: Bool?
        let inputMonitoring: Bool
        let screenRecordingPreflight: Bool

        nonisolated static func read(includeAXCache: Bool) -> SystemGrantProbe {
            let tcc = PermissionsManager.tccCheckAccessibilityGranted()
            let ax: Bool? = (tcc == nil || includeAXCache) ? AXIsProcessTrusted() : nil
            return SystemGrantProbe(
                tccAccessibility: tcc,
                axCached: ax,
                inputMonitoring: PermissionsManager.checkInputMonitoringGranted(),
                screenRecordingPreflight: CGPreflightScreenCaptureAccess()
            )
        }
    }

    private static let pollQueue = DispatchQueue(label: "toolbox.permissions.poll", qos: .utility)
    private var isBackgroundPollInFlight = false

    /// Synchronous refresh for explicit callers that need the answer now.
    func refresh() {
        apply(SystemGrantProbe.read(includeAXCache: Date() >= axNotificationHoldoffUntil))
    }

    /// Background poll: reads grants on a utility queue and applies them on the main actor,
    /// so the periodic check never stalls scrolling or animations.
    func refreshInBackground() {
        guard !isBackgroundPollInFlight else { return }
        isBackgroundPollInFlight = true
        let includeAXCache = Date() >= axNotificationHoldoffUntil
        Self.pollQueue.async { [weak self] in
            let probe = SystemGrantProbe.read(includeAXCache: includeAXCache)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isBackgroundPollInFlight = false
                    self.apply(probe)
                }
            }
        }
    }

    private func apply(_ probe: SystemGrantProbe) {
        let actual: Bool
        if let tcc = probe.tccAccessibility {
            actual = tcc
            if let axCached = probe.axCached,
               Date() >= axNotificationHoldoffUntil,
               axCached != tcc {
                scheduleHIServicesCacheResync()
            }
        } else {
            actual = probe.axCached ?? AXIsProcessTrusted()
        }
        Self.cachedLiveTrustedState = actual
        applyAccessibilityCheck(actual)
        applyInputMonitoringCheck(liveProbedInputMonitoringValue ?? probe.inputMonitoring)
        applyScreenRecordingCheck(ScreenCapturePermission.resolvedGrant(preflight: probe.screenRecordingPreflight))
    }

    private func applyInputMonitoringCheck(_ actual: Bool) {
        let wasActualGranted = lastActualInputMonitoringGranted
        let changed = actual != wasActualGranted
        lastActualInputMonitoringGranted = actual

        let effective = simulatedInputMonitoringGranted ?? actual
        if effective != isInputMonitoringGranted {
            isInputMonitoringGranted = effective
        }

        if changed {
            onInputMonitoringChanged?(actual)
        }

        if actual {
            let shouldReturn = Self.shouldReturnToAppOnGrant(
                isAwaiting: isAwaitingInputMonitoringGrantWindowActive,
                wasGranted: wasActualGranted,
                nowGranted: actual,
                isDiagnosticMode: Self.isRunningInDiagnosticMode,
                simulatedOverride: simulatedInputMonitoringGranted
            )
            stopAwaitingInputMonitoringGrant()
            hasAttemptedInputMonitoringGrantWithoutSuccess = false

            if shouldReturn {
                recentInputMonitoringGrantUntil = Date().addingTimeInterval(60)
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.pendingInputMonitoringReadyToastKey)
                UserDefaults.standard.set(inputMonitoringRequestFromDashboard, forKey: Self.pendingInputMonitoringFromDashboardKey)
                waitForSystemSettingsSheetAndReturnForInputMonitoring()
            }
        } else if let deadline = awaitingInputMonitoringGrantDeadline, Date() > deadline {
            stopAwaitingInputMonitoringGrant()
        }
    }

    private var isAwaitingInputMonitoringGrantWindowActive: Bool {
        guard isAwaitingInputMonitoringGrant, let deadline = awaitingInputMonitoringGrantDeadline else { return false }
        return Date() <= deadline
    }

    private func scheduleHIServicesCacheResync(force: Bool = false) {
        let now = Date()
        guard force || now >= nextAllowedCacheFlushAt else { return }
        ignoringSelfPostedNotificationUntil = now.addingTimeInterval(0.16)
        axNotificationHoldoffUntil = now.addingTimeInterval(0.07)
        nextAllowedCacheFlushAt = now.addingTimeInterval(1.20)
        Self.flushHIServicesAccessibilityCache()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            MainActor.assumeIsolated {
                _ = AXIsProcessTrusted()
                self?.refresh()
            }
        }
    }

    private func applyAccessibilityCheck(_ actual: Bool) {
        let wasActualGranted = lastActualAccessibilityGranted
        let actualChanged = actual != wasActualGranted
        lastActualAccessibilityGranted = actual

        let effective = simulatedAccessibilityGranted ?? actual
        if effective != isAccessibilityGranted {
            isAccessibilityGranted = effective
        }

        if actualChanged {
            onAccessibilityChanged?(actual)
            probeInputMonitoringUncachedAsync()
        }

        if actual {
            let shouldReturn = Self.shouldReturnToAppOnGrant(
                isAwaiting: isAwaitingGrantWindowActive,
                wasGranted: wasActualGranted,
                nowGranted: actual,
                isDiagnosticMode: Self.isRunningInDiagnosticMode,
                simulatedOverride: simulatedAccessibilityGranted
            )
            stopAwaitingAccessibilityGrant()
            hasAttemptedGrantWithoutSuccess = false

            if shouldReturn {
                if isPresentingOnboardingModal {
                    dismissOnboardingModal(markSeen: true)
                }
                returnToAppAfterGrant()
            }
        } else if let deadline = awaitingGrantDeadline, Date() > deadline {
            stopAwaitingAccessibilityGrant()
        }
    }

    private var isAwaitingGrantWindowActive: Bool {
        guard isAwaitingAccessibilityGrant, let deadline = awaitingGrantDeadline else { return false }
        return Date() <= deadline
    }

    static func shouldReturnToAppOnGrant(
        isAwaiting: Bool,
        wasGranted: Bool,
        nowGranted: Bool,
        isDiagnosticMode: Bool,
        simulatedOverride: Bool?
    ) -> Bool {
        isAwaiting && !wasGranted && nowGranted && !isDiagnosticMode && simulatedOverride == nil
    }

    /// Input Monitoring is a separate TCC grant only on systems where Accessibility does not
    /// also satisfy it. Request Accessibility first, then surface the Input Monitoring fallback
    /// only when Caps Lock Hyper Key is enabled and still needs it.
    static func needsSeparateInputMonitoringGrant(
        hyperKeyEnabled: Bool,
        accessibilityGranted: Bool,
        inputMonitoringGranted: Bool
    ) -> Bool {
        hyperKeyEnabled && accessibilityGranted && !inputMonitoringGranted
    }

    private func handleDistributedAccessibilityNotification() {
        if Date() < ignoringSelfPostedNotificationUntil {
            return
        }
        // Hold off calling AXIsProcessTrusted() for 70ms while tccd finishes committing
        // the SQLite update that triggered com.apple.accessibility.api (~15–25ms window).
        axNotificationHoldoffUntil = Date().addingTimeInterval(0.07)
        refresh()
        for delay in [0.08, 0.22, 0.50, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    self?.refresh()
                }
            }
        }
    }

    private func handleWorkspaceAppActivated(bundleID: String?) {
        if bundleID == "com.apple.systempreferences" {
            if isAwaitingGrantWindowActive {
                didVisitSystemSettingsWhileAwaiting = true
            }
            if isAwaitingInputMonitoringGrantWindowActive {
                didVisitSystemSettingsWhileAwaitingInputMonitoring = true
            }
        }
        refresh()
        probeInputMonitoringUncachedAsync()
    }

    private func handleAppDidBecomeActive() {
        refresh()
        probeInputMonitoringUncachedAsync()
        if isAwaitingGrantWindowActive,
           didVisitSystemSettingsWhileAwaiting,
           !actualAccessibilityGranted {
            hasAttemptedGrantWithoutSuccess = true
        }
        if isAwaitingInputMonitoringGrantWindowActive,
           didVisitSystemSettingsWhileAwaitingInputMonitoring,
           !actualInputMonitoringGranted {
            hasAttemptedInputMonitoringGrantWithoutSuccess = true
        }
    }

    private func ensureFastPollTimerRunning() {
        guard fastPollTimer == nil else { return }
        let fastTimer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        RunLoop.main.add(fastTimer, forMode: .common)
        fastPollTimer = fastTimer
    }

    private func stopFastPollTimerIfIdle() {
        guard !isAwaitingAccessibilityGrant && !isAwaitingInputMonitoringGrant else { return }
        fastPollTimer?.invalidate()
        fastPollTimer = nil
    }

    private func beginAwaitingAccessibilityGrant() {
        accessibilityRequestFromDashboard = MainWindowController.shared.isDashboardFocused
        isAwaitingAccessibilityGrant = true
        awaitingGrantDeadline = Date().addingTimeInterval(Self.awaitingGrantWindowSeconds)
        didVisitSystemSettingsWhileAwaiting = false
        ensureFastPollTimerRunning()
    }

    private func stopAwaitingAccessibilityGrant() {
        isAwaitingAccessibilityGrant = false
        awaitingGrantDeadline = nil
        didVisitSystemSettingsWhileAwaiting = false
        stopFastPollTimerIfIdle()
    }

    func probeInputMonitoringUncachedAsync() {
        guard !Self.isRunningInDiagnosticMode,
              let executableURL = Bundle.main.executableURL else {
            return
        }
        if isInputMonitoringProbeInFlight {
            needsFollowUpInputMonitoringProbe = true
            return
        }
        isInputMonitoringProbeInFlight = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let proc = Process()
            proc.executableURL = executableURL
            proc.arguments = ["--check-input-monitoring"]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            let granted: Bool
            do {
                try proc.run()
                proc.waitUntilExit()
                granted = (proc.terminationStatus == 0)
            } catch {
                granted = false
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isInputMonitoringProbeInFlight = false
                    self.liveProbedInputMonitoringValue = granted
                    self.applyInputMonitoringCheck(granted)
                    if self.needsFollowUpInputMonitoringProbe {
                        self.needsFollowUpInputMonitoringProbe = false
                        self.probeInputMonitoringUncachedAsync()
                    }
                }
            }
        }
    }

    private func beginAwaitingInputMonitoringGrant() {
        inputMonitoringRequestFromDashboard = MainWindowController.shared.isDashboardFocused
        isAwaitingInputMonitoringGrant = true
        awaitingInputMonitoringGrantDeadline = Date().addingTimeInterval(Self.awaitingGrantWindowSeconds)
        didVisitSystemSettingsWhileAwaitingInputMonitoring = false
        ensureFastPollTimerRunning()

        inputMonitoringPollTask?.cancel()
        guard !Self.isRunningInDiagnosticMode else {
            inputMonitoringPollTask = nil
            return
        }
        inputMonitoringPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 450_000_000)
                if Task.isCancelled { return }
                guard let self, self.isAwaitingInputMonitoringGrantWindowActive else {
                    self?.stopAwaitingInputMonitoringGrant()
                    return
                }
                self.probeInputMonitoringUncachedAsync()
                if self.actualInputMonitoringGranted {
                    return
                }
            }
        }
    }

    private func stopAwaitingInputMonitoringGrant() {
        isAwaitingInputMonitoringGrant = false
        awaitingInputMonitoringGrantDeadline = nil
        didVisitSystemSettingsWhileAwaitingInputMonitoring = false
        inputMonitoringPollTask?.cancel()
        inputMonitoringPollTask = nil
        stopFastPollTimerIfIdle()
    }

    private func waitForSystemSettingsSheetAndReturnForInputMonitoring() {
        inputMonitoringSheetWaitTask?.cancel()
        inputMonitoringSheetWaitTask = Task { @MainActor [weak self] in
            // Give System Settings ~350ms to present its post-toggle "Quit & Reopen / Later" sheet.
            try? await Task.sleep(nanoseconds: 350_000_000)
            if Task.isCancelled { return }

            let deadline = Date().addingTimeInterval(30)
            while !Task.isCancelled && Date() <= deadline {
                let hasSheet = Self.hasSystemSettingsAlertSheet()
                    || Self.hasSystemPermissionPromptWindow()
                if !hasSheet {
                    break
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            if Task.isCancelled { return }
            guard let self, self.actualInputMonitoringGranted else { return }
            UserDefaults.standard.removeObject(forKey: Self.pendingInputMonitoringReadyToastKey)
            UserDefaults.standard.removeObject(forKey: Self.pendingInputMonitoringFromDashboardKey)
            // From a toast or the menu bar, just the toast: same rule as the other permissions.
            if self.inputMonitoringRequestFromDashboard {
                MainWindowController.shared.show(destination: .shortcuts)
            }
            HUDToast.shared.show(
                title: "Input Monitoring allowed. Caps Lock Hyper Key is ready.",
                symbol: "checkmark.shield.fill",
                tone: .success
            )
        }
    }

    private func returnToAppAfterGrant() {
        if let onReturnToAppRequested {
            onReturnToAppRequested()
            return
        }
        refreshScreenRecording()
        let needsScreenOCR = ConfigManager.shared.config.screenOCR.enabled
            && !isScreenRecordingGranted

        // Requests from a shortcut or the menu bar just get the toast; the Dashboard opens only
        // when the request started there.
        if accessibilityRequestFromDashboard {
            MainWindowController.shared.show(destination: nil)
        }
        if needsScreenOCR {
            HUDToast.shared.show(
                title: "Accessibility allowed. Next, allow Screen Recording.",
                symbol: "checkmark.shield.fill",
                tone: .success
            )
        } else {
            HUDToast.shared.show(
                title: "Accessibility allowed. Toolbox is ready.",
                symbol: "checkmark.shield.fill",
                tone: .success
            )
        }
    }

    /// Overrides the UI-reported Accessibility status in-memory for Developer Tools previews.
    /// Does not modify real macOS TCC trust or background event taps.
    func setSimulatedAccessibilityGranted(_ simulated: Bool?) {
        simulatedAccessibilityGranted = simulated
        refresh()
    }

    /// Overrides the UI-reported Input Monitoring status in-memory for tests and snapshots.
    func setSimulatedInputMonitoringGranted(_ simulated: Bool?) {
        simulatedInputMonitoringGranted = simulated
        refresh()
    }

    func requestInputMonitoringAccess() {
        refresh()
        guard !actualInputMonitoringGranted else { return }
        guard !isInputMonitoringRequestInFlight else { return }

        beginAwaitingInputMonitoringGrant()

        guard !Self.isRunningInDiagnosticMode else { return }

        if hasPromptedInputMonitoringThisSession {
            openInputMonitoringSettings()
            return
        }

        hasPromptedInputMonitoringThisSession = true
        isInputMonitoringRequestInFlight = true
        if Self.hasSystemPermissionPromptWindow() {
            monitorInputMonitoringPromptUntilDismissed()
            return
        }

        waitForInputMonitoringPromptOrOpenSettings()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let granted = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if granted {
                        self.liveProbedInputMonitoringValue = true
                        self.inputMonitoringPromptTimer?.invalidate()
                        self.inputMonitoringPromptTimer = nil
                        self.isInputMonitoringRequestInFlight = false
                        self.applyInputMonitoringCheck(true)
                    } else {
                        self.probeInputMonitoringUncachedAsync()
                    }
                }
            }
        }
    }

    private func waitForInputMonitoringPromptOrOpenSettings() {
        inputMonitoringPromptTimer?.invalidate()
        let appearDeadline = Date().addingTimeInterval(1.1)
        let monitor = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refresh()
                if self.actualInputMonitoringGranted {
                    self.inputMonitoringPromptTimer?.invalidate()
                    self.inputMonitoringPromptTimer = nil
                    self.isInputMonitoringRequestInFlight = false
                    return
                }
                if Self.hasSystemPermissionPromptWindow() {
                    self.monitorInputMonitoringPromptUntilDismissed()
                    return
                }
                if Date() >= appearDeadline {
                    self.inputMonitoringPromptTimer?.invalidate()
                    self.inputMonitoringPromptTimer = nil
                    self.isInputMonitoringRequestInFlight = false
                    self.openInputMonitoringSettings()
                }
            }
        }
        RunLoop.main.add(monitor, forMode: .common)
        inputMonitoringPromptTimer = monitor
    }

    private func monitorInputMonitoringPromptUntilDismissed() {
        inputMonitoringPromptTimer?.invalidate()
        let deadline = Date().addingTimeInterval(30)
        let monitor = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refresh()
                if self.actualInputMonitoringGranted || !Self.hasSystemPermissionPromptWindow() || Date() > deadline {
                    self.inputMonitoringPromptTimer?.invalidate()
                    self.inputMonitoringPromptTimer = nil
                    self.isInputMonitoringRequestInFlight = false
                    guard !self.actualInputMonitoringGranted else { return }
                    PermissionHelperPanelController.shared.show(.inputMonitoring) // macOS prompt may have opened the pane

                    for delay in [0.55, 1.10] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                            MainActor.assumeIsolated {
                                self?.bringSystemSettingsToFrontIfOpenBehindToolbox()
                            }
                        }
                    }
                }
            }
        }
        RunLoop.main.add(monitor, forMode: .common)
        inputMonitoringPromptTimer = monitor
    }

    func resetAndRegrantInputMonitoring() {
        guard !isResettingInputMonitoring else { return }

        inputMonitoringPromptTimer?.invalidate()
        inputMonitoringPromptTimer = nil
        isInputMonitoringRequestInFlight = false
        hasAttemptedInputMonitoringGrantWithoutSuccess = false
        hasPromptedInputMonitoringThisSession = false
        liveProbedInputMonitoringValue = nil

        guard let bundleID = Bundle.main.bundleIdentifier, !Self.isRunningInDiagnosticMode else {
            requestInputMonitoringAccess()
            return
        }

        isResettingInputMonitoring = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", "ListenEvent", bundleID]
            try? process.run()
            process.waitUntilExit()

            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isResettingInputMonitoring = false
                    self.liveProbedInputMonitoringValue = false
                    self.refresh()
                    self.requestInputMonitoringAccess()
                }
            }
        }
    }

    func openInputMonitoringSettings() {
        beginAwaitingInputMonitoringGrant()
        openInputMonitoringSettingsPanel()
    }

    /// Opens System Settings to the Input Monitoring pane without starting a grant/poll cycle.
    func openInputMonitoringSettingsPanel() {
        Self.openSystemSettings(
            primaryURL: Self.inputMonitoringSettingsURL,
            fallbackURL: Self.legacyInputMonitoringSettingsURL
        )
    }

    func presentOnboardingModal() {
        refresh()
        isPresentingOnboardingModal = true
    }

    func dismissOnboardingModal(markSeen: Bool = true) {
        isPresentingOnboardingModal = false
        if markSeen && !ConfigManager.shared.config.general.hasSeenAccessibilityOnboarding {
            ConfigManager.shared.config.general.hasSeenAccessibilityOnboarding = true
        }
    }

    /// Smoothly guides the user to grant Accessibility permission without burying the macOS TCC dialog
    /// or opening duplicate prompts. Calls `AXIsProcessTrustedWithOptions` so macOS shows its native
    /// grant dialog (which adds Toolbox to the list and opens System Settings when the user clicks
    /// "Open System Settings"), and only opens System Settings directly if macOS suppressed the dialog.
    func promptAndOpenSettings() {
        refresh()
        guard !actualAccessibilityGranted else { return }
        guard !isRequestInFlight else { return }

        beginAwaitingAccessibilityGrant()

        guard !Self.isRunningInDiagnosticMode else { return }

        isRequestInFlight = true
        if Self.hasSystemPermissionPromptWindow() {
            monitorSystemPromptUntilDismissed()
            return
        }

        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        waitForSystemPromptOrOpenSettings()
    }

    private func waitForSystemPromptOrOpenSettings() {
        promptMonitorTimer?.invalidate()
        let appearDeadline = Date().addingTimeInterval(1.1)
        let monitor = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refresh()
                if self.actualAccessibilityGranted {
                    self.promptMonitorTimer?.invalidate()
                    self.promptMonitorTimer = nil
                    self.isRequestInFlight = false
                    return
                }
                if Self.hasSystemPermissionPromptWindow() {
                    self.monitorSystemPromptUntilDismissed()
                    return
                }
                if Date() >= appearDeadline {
                    self.promptMonitorTimer?.invalidate()
                    self.promptMonitorTimer = nil
                    self.isRequestInFlight = false
                    self.openAccessibilitySettings()
                }
            }
        }
        RunLoop.main.add(monitor, forMode: .common)
        promptMonitorTimer = monitor
    }

    private func monitorSystemPromptUntilDismissed() {
        promptMonitorTimer?.invalidate()
        let deadline = Date().addingTimeInterval(30)
        let monitor = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refresh()
                if self.actualAccessibilityGranted || !Self.hasSystemPermissionPromptWindow() || Date() > deadline {
                    self.promptMonitorTimer?.invalidate()
                    self.promptMonitorTimer = nil
                    self.isRequestInFlight = false
                    guard !self.actualAccessibilityGranted else { return }
                    PermissionHelperPanelController.shared.show(.accessibility) // macOS prompt may have opened the pane

                    // When the user clicks "Open System Settings" on universalAccessAuthWarn while System Settings
                    // is cold-launching, macOS briefly re-activates Toolbox before System Settings creates its window,
                    // causing System Settings to open behind Toolbox. Re-yield activation once System Settings opens.
                    for delay in [0.55, 1.10] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                            MainActor.assumeIsolated {
                                self?.bringSystemSettingsToFrontIfOpenBehindToolbox()
                            }
                        }
                    }
                }
            }
        }
        RunLoop.main.add(monitor, forMode: .common)
        promptMonitorTimer = monitor
    }

    private func bringSystemSettingsToFrontIfOpenBehindToolbox() {
        refresh()
        guard NSApp.isActive else { return }
        guard let settingsApp = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == "com.apple.systempreferences" && !$0.isTerminated
        }) else {
            return
        }
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let hasSettingsWindow = info.contains { window in
            guard let owner = window[kCGWindowOwnerName as String] as? String else { return false }
            return owner == "System Settings" || owner == "System Preferences"
        }
        guard hasSettingsWindow else { return }
        NSApp.yieldActivation(to: settingsApp)
        _ = settingsApp.activate()
    }

    func openAccessibilitySettings() {
        Self.openSystemSettings(
            primaryURL: Self.accessibilitySettingsURL,
            fallbackURL: Self.legacyAccessibilitySettingsURL
        )
    }

    /// Clears any stale TCC entry (e.g. from an earlier unsigned dev build) and re-prompts cleanly.
    func resetAndRegrantAccessibility() {
        guard !isResettingAccessibility else { return }

        promptMonitorTimer?.invalidate()
        promptMonitorTimer = nil
        isRequestInFlight = false
        hasAttemptedGrantWithoutSuccess = false

        guard let bundleID = Bundle.main.bundleIdentifier, !Self.isRunningInDiagnosticMode else {
            promptAndOpenSettings()
            return
        }

        let bundlePath = Bundle.main.bundlePath
        let executablePath = Bundle.main.executablePath ?? ""
        isResettingAccessibility = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", "Accessibility", bundleID]
            try? process.run()
            process.waitUntilExit()

            Self.clearUniversalAccessWarningSuppression(
                bundleID: bundleID,
                bundlePath: bundlePath,
                executablePath: executablePath
            )

            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.scheduleHIServicesCacheResync(force: true)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self else { return }
                            self.isResettingAccessibility = false
                            self.refresh()
                            self.promptAndOpenSettings()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Testing Helpers

    internal func setAwaitingGrantForTesting(_ awaiting: Bool) {
        if awaiting {
            isAwaitingAccessibilityGrant = true
            awaitingGrantDeadline = Date().addingTimeInterval(Self.awaitingGrantWindowSeconds)
        } else {
            stopAwaitingAccessibilityGrant()
        }
    }

    internal func applyAccessibilityStateForTesting(wasGranted: Bool, nowGranted: Bool) {
        lastActualAccessibilityGranted = wasGranted
        applyAccessibilityCheck(nowGranted)
    }

    internal func markAttemptedGrantWithoutSuccessForTesting(_ attempted: Bool) {
        hasAttemptedGrantWithoutSuccess = attempted
    }

    internal func stopAwaitingInputMonitoringGrantForTesting() {
        stopAwaitingInputMonitoringGrant()
        hasPromptedInputMonitoringThisSession = false
        liveProbedInputMonitoringValue = nil
    }
}
