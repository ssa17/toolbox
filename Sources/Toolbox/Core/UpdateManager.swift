import AppKit
import Foundation
import Sparkle

extension Notification.Name {
    static let toolboxWillPresentUpdateWindow = Notification.Name("toolbox.willPresentUpdateWindow")
}

/// Manages Sparkle software updates cleanly without intrusive stock dialogs.
///
/// Checking runs inline inside Settings and the menu bar popover using a smooth progress bar.
/// The custom dark update dialog (`ToolboxUpdateWindowController`) is only shown when a newer
/// version is actually found, or when the user chooses to inspect/install a pending update.
@MainActor
final class UpdateManager: NSObject, ObservableObject {
    static let shared = UpdateManager()

    private static let lastCheckedDefaultsKey = "toolbox.lastUpdateCheckAt"
    /// The update the previous session confirmed as available, so the pending indicators
    /// survive a quit and relaunch instead of waiting for the next scheduled check.
    nonisolated static let pendingUpdateDefaultsKey = "toolbox.pendingUpdateVersion"
    private static let minimumCheckVisualDuration: TimeInterval = 0.55

    static var defaultCheckIntervalSeconds: TimeInterval {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "SUScheduledCheckInterval") as? NSNumber,
           raw.doubleValue > 0 {
            return raw.doubleValue
        }
        return 3600
    }

    private static var isIsolatedMode: Bool {
        CommandLine.arguments.contains("--self-test")
            || CommandLine.arguments.contains("--snapshot-ui")
            || !(ProcessInfo.processInfo.environment["TOOLBOX_CONFIG_DIR"] ?? "").isEmpty
    }

    @Published private(set) var isSparkleAvailable = false
    @Published private(set) var currentVersion: String
    @Published private(set) var buildNumber: String
    @Published private(set) var isChecking = false
    @Published private(set) var checkProgress: Double = 0.0
    @Published private(set) var pendingUpdateVersion: String?
    @Published private(set) var pendingUpdateSizeBytes: Int64 = 0
    @Published private(set) var pendingReleaseNotes: String?
    @Published private(set) var lastCheckedAt: Date?
    @Published private(set) var lastCheckFailed = false
    @Published private(set) var lastCheckError: String?
    @Published private(set) var statusText = "Up to date"
    @Published private(set) var isSimulatingState = false
    @Published private(set) var activeSimulationPreset: UpdateSimulationPreset?
    @Published private(set) var scheduledCheckIntervalSeconds: TimeInterval = UpdateManager.defaultCheckIntervalSeconds
    @Published private(set) var isUsingCustomScheduleInterval = false
    @Published private(set) var customScheduleNextFireDate: Date?
    @Published private(set) var backgroundChecksCount: Int = 0
    @Published private(set) var lastBackgroundCheckAt: Date?
    @Published private(set) var lastBackgroundCheckOutcome: String?
    @Published private(set) var isBackgroundCheckActive: Bool = false

    @Published var automaticallyChecksForUpdates: Bool = true {
        didSet {
            guard !isSyncingAutoCheck else { return }
            updater?.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        }
    }

    private var updater: SPUUpdater?
    private var userDriver: ToolboxUserDriver?
    private var isSyncingAutoCheck = false
    private var progressTimer: Timer?
    private var safetyTimer: Timer?
    private var developerScheduleTimer: Timer?
    private var checkStartedAt: Date?
    private var pendingCompletionWork: DispatchWorkItem?
    private var simulatedFlowWorkItems: [DispatchWorkItem] = []
    private var activeCheckCancellation: (() -> Void)?
    /// True once the user accepted the update shown in the current Sparkle session, so the
    /// "ready to install" step relaunches without asking a second time.
    private(set) var hasConfirmedInstallThisSession = false
    private var preapprovedInstall: UpdatePromptRevalidator.PreapprovedInstall?

    internal lazy var updateWindowController: ToolboxUpdateWindowController = {
        let controller = ToolboxUpdateWindowController()
        controller.onWindowClosed = { [weak self] in
            self?.cancelSimulatedDialogFlow()
        }
        return controller
    }()

    /// Re-reads the feed while an "update found" prompt waits, so a prompt that outlives a newer
    /// release is replaced instead of installing the superseded version.
    internal lazy var promptRevalidator: UpdatePromptRevalidator = {
        let revalidator = UpdatePromptRevalidator { [weak self] completion in
            guard let feedURL = self?.updater?.feedURL else {
                completion(nil)
                return
            }
            UpdateFeedProbe.fetchLatestVersion(feedURL: feedURL, completion: completion)
        }
        revalidator.onSuperseded = { [weak self] presented, latest, installRequested in
            self?.handlePromptSuperseded(presented: presented, latest: latest, installRequested: installRequested)
        }
        revalidator.onVerifyingInstall = { [weak self] in
            self?.updateWindowController.showVerifyingLatestRelease { [weak self] in
                self?.promptRevalidator.cancelVerification()
            }
        }
        return revalidator
    }()

    private override init() {
        let info = Bundle.main.infoDictionary
        self.currentVersion = (info?["CFBundleShortVersionString"] as? String) ?? "1.0"
        self.buildNumber = (info?["CFBundleVersion"] as? String) ?? "1"
        super.init()

        if !Self.isIsolatedMode {
            self.lastCheckedAt = UserDefaults.standard.object(forKey: Self.lastCheckedDefaultsKey) as? Date
            if let restored = Self.restorablePendingUpdateVersion(current: self.currentVersion) {
                self.pendingUpdateVersion = restored
                self.statusText = "Update available: v\(restored)"
            }
        }

        configureSparkleIfBundled()
    }

    private func configureSparkleIfBundled() {
        // Sparkle requires running from a signed/bundled .app with Info.plist and SUFeedURL.
        guard Bundle.main.bundlePath.hasSuffix(".app"),
              Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else {
            statusText = "Available when running from Toolbox.app"
            return
        }

        let driver = ToolboxUserDriver(manager: self)
        let spu = SPUUpdater(
            hostBundle: .main,
            applicationBundle: .main,
            userDriver: driver,
            delegate: self
        )

        do {
            try spu.start()
            self.userDriver = driver
            self.updater = spu
            self.isSparkleAvailable = true
            self.isSyncingAutoCheck = true
            self.automaticallyChecksForUpdates = spu.automaticallyChecksForUpdates
            self.isSyncingAutoCheck = false
            self.scheduledCheckIntervalSeconds = spu.updateCheckInterval > 0
                ? spu.updateCheckInterval
                : Self.defaultCheckIntervalSeconds
            if self.lastCheckedAt == nil, !Self.isIsolatedMode {
                self.lastCheckedAt = spu.lastUpdateCheckDate
            }
            scheduleLaunchCheck()
        } catch {
            self.lastCheckFailed = true
            self.lastCheckError = error.localizedDescription
            self.statusText = "Updater unavailable: \(error.localizedDescription)"
            NSLog("Toolbox: Sparkle updater failed to start: \(error)")
        }
    }

    /// Starts a silent inline update check (no "Checking…" or "Up to date" modal dialog).
    /// Only opens `ToolboxUpdateWindowController` if a newer update is actually available.
    func checkForUpdates() {
        guard !isChecking else { return }
        cancelSimulatedDialogFlow()
        isSimulatingState = false
        activeSimulationPreset = nil

        guard let updater else {
            lastCheckFailed = true
            lastCheckError = "Available when running from Toolbox.app"
            statusText = "Available in Toolbox.app"
            return
        }

        if promptRevalidator.hasPendingPrompt {
            // Sparkle keeps the waiting prompt's session open and only refocuses it, so confirm
            // the prompt still names the newest release instead of showing a fake check.
            updater.checkForUpdates()
            promptRevalidator.revalidate()
            return
        }

        beginCheckingState()
        updater.checkForUpdates()
    }

    /// Reviews a simulated pending update if simulation mode is active; otherwise runs a real update check.
    func openPendingUpdateOrCheck() {
        if isSimulatingState, let pendingUpdateVersion {
            let size = pendingUpdateSizeBytes > 0 ? pendingUpdateSizeBytes : 3_565_158
            presentUpdateDialogPreview(.updateAvailable, version: pendingUpdateVersion, sizeBytes: size)
            return
        }
        checkForUpdates()
    }

    var nextScheduledCheckDate: Date? {
        guard automaticallyChecksForUpdates else { return nil }
        if isUsingCustomScheduleInterval, let customScheduleNextFireDate {
            return customScheduleNextFireDate
        }
        guard let base = updater?.lastUpdateCheckDate ?? lastCheckedAt else { return nil }
        return base.addingTimeInterval(scheduledCheckIntervalSeconds)
    }

    /// Starts a one-shot 5-second countdown in Developer Tools that triggers Sparkle's background check
    /// and then automatically restores the default 1h schedule. Pass `nil` to cancel and restore immediately.
    func setDeveloperScheduleInterval(_ seconds: TimeInterval?) {
        developerScheduleTimer?.invalidate()
        developerScheduleTimer = nil

        if let seconds {
            let target = max(1, seconds)
            isUsingCustomScheduleInterval = true
            scheduledCheckIntervalSeconds = target
            customScheduleNextFireDate = Date().addingTimeInterval(target)

            let timer = Timer(timeInterval: target, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.developerScheduleTimer = nil
                    self.isUsingCustomScheduleInterval = false
                    self.customScheduleNextFireDate = nil
                    self.scheduledCheckIntervalSeconds = Self.defaultCheckIntervalSeconds
                    self.updater?.updateCheckInterval = Self.defaultCheckIntervalSeconds
                    if self.updater != nil, !self.isChecking {
                        self.triggerBackgroundUpdateCheck()
                    }
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            developerScheduleTimer = timer

            DeveloperEventLog.shared.record(
                .updates,
                "Scheduled one-shot dev background check",
                detail: "in \(Int(target))s"
            )
        } else {
            isUsingCustomScheduleInterval = false
            customScheduleNextFireDate = nil
            scheduledCheckIntervalSeconds = Self.defaultCheckIntervalSeconds
            updater?.updateCheckInterval = Self.defaultCheckIntervalSeconds
            if !Self.isIsolatedMode {
                UserDefaults.standard.removeObject(forKey: "SUScheduledCheckInterval")
            }
            DeveloperEventLog.shared.record(
                .updates,
                "Restored default check schedule",
                detail: "\(Int(Self.defaultCheckIntervalSeconds))s"
            )
        }
    }

    /// Invokes Sparkle's background update check (`SPUUpdater.checkForUpdatesInBackground()`).
    func triggerBackgroundUpdateCheck() {
        cancelSimulatedDialogFlow()
        isSimulatingState = false
        activeSimulationPreset = nil

        guard let updater else {
            lastCheckFailed = true
            lastCheckError = "Available when running from Toolbox.app"
            statusText = "Available in Toolbox.app"
            return
        }

        isBackgroundCheckActive = true
        DeveloperEventLog.shared.record(.updates, "Triggered Sparkle background check")
        updater.checkForUpdatesInBackground()
    }

    internal func recordBackgroundCheckOutcome(_ outcome: String, at date: Date = Date()) {
        isBackgroundCheckActive = false
        backgroundChecksCount += 1
        lastBackgroundCheckAt = date
        lastBackgroundCheckOutcome = outcome
        DeveloperEventLog.shared.record(.updates, "Background check finished", detail: outcome)
    }

    func cancelActiveCheck() {
        activeCheckCancellation?()
        activeCheckCancellation = nil
        resetCheckingTimers()
        isChecking = false
        checkProgress = 0
        statusText = pendingUpdateVersion != nil
            ? "Update available: v\(pendingUpdateVersion!)"
            : (lastCheckedAt != nil ? "Up to date" : "Automatic checks enabled")
    }

    // MARK: - Inline Check Progress State Machine

    func beginCheckingStateIfNeeded() {
        if !isChecking {
            beginCheckingState()
        }
    }

    private func beginCheckingState() {
        pendingCompletionWork?.cancel()
        pendingCompletionWork = nil
        resetCheckingTimers()

        checkStartedAt = Date()
        isChecking = true
        lastCheckFailed = false
        lastCheckError = nil
        checkProgress = 0.10
        statusText = "Checking for updates…"

        let progress = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isChecking else { return }
                let next = self.checkProgress + (0.90 - self.checkProgress) * 0.14 + 0.012
                self.checkProgress = min(0.90, next)
            }
        }
        RunLoop.main.add(progress, forMode: .common)
        progressTimer = progress

        let safety = Timer(timeInterval: 45, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isChecking else { return }
                self.finishCheckingImmediately(status: "Up to date")
            }
        }
        RunLoop.main.add(safety, forMode: .common)
        safetyTimer = safety
    }

    func setActiveCheckCancellation(_ cancellation: @escaping () -> Void) {
        activeCheckCancellation = cancellation
    }

    func handleCheckFoundNothing() {
        preapprovedInstall = nil
        let wasBackground = !isChecking
        let now = Date()
        pendingUpdateVersion = nil
        pendingUpdateSizeBytes = 0
        pendingReleaseNotes = nil
        Self.persistPendingUpdateVersion(nil)

        completeCheckWithMinimumDuration(checkedAt: now) { [weak self] in
            guard let self else { return }
            self.lastCheckFailed = false
            self.lastCheckError = nil
            self.recordLastChecked(now)
            self.statusText = "You're on the latest version"
            if wasBackground {
                self.recordBackgroundCheckOutcome("Up to date (v\(self.currentVersion))", at: now)
            }
        }
    }

    func handleCheckFailed(_ message: String) {
        preapprovedInstall = nil
        let wasBackground = !isChecking
        completeCheckWithMinimumDuration(checkedAt: nil) { [weak self] in
            guard let self else { return }
            self.lastCheckFailed = true
            self.lastCheckError = message
            self.statusText = "Couldn't check for updates"
            if wasBackground {
                self.recordBackgroundCheckOutcome("Failed: \(message)")
            }
        }
    }

    func handleUpdateFound(
        item: SUAppcastItem,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        let available = item.displayVersionString
        hasConfirmedInstallThisSession = false
        let approval = preapprovedInstall
        preapprovedInstall = nil
        guard Self.isNewerVersion(available, than: currentVersion) else {
            reply(.dismiss)
            handleCheckFoundNothing()
            return
        }

        let now = Date()
        recordLastChecked(now)
        lastCheckFailed = false
        lastCheckError = nil
        pendingUpdateVersion = available
        pendingUpdateSizeBytes = Int64(item.contentLength)
        pendingReleaseNotes = item.itemDescription
        statusText = "Update available: v\(available)"
        Self.persistPendingUpdateVersion(available)

        finishCheckingImmediately(status: "Update available: v\(available)")
        let trackedReply: (SPUUserUpdateChoice) -> Void = { [weak self] choice in
            self?.noteUpdatePromptChoice(choice)
            reply(choice)
        }

        if UpdatePromptRevalidator.isPreapproved(available, by: approval, now: now) {
            // The user already chose to update on the prompt this one replaced.
            DeveloperEventLog.shared.record(.updates, "Installing replacement update without asking again", detail: "v\(available)")
            promptRevalidator.reset()
            trackedReply(.install)
            return
        }
        DeveloperEventLog.shared.record(.updates, "Presented update prompt", detail: "v\(currentVersion) to v\(available)")

        // Only a prompt with nothing downloaded yet can be swapped for a newer release.
        let dialogReply: (SPUUserUpdateChoice) -> Void
        if state.stage == .notDownloaded {
            dialogReply = promptRevalidator.begin(
                version: available,
                revalidateEvery: scheduledCheckIntervalSeconds,
                sparkleReply: trackedReply
            )
        } else {
            promptRevalidator.reset()
            dialogReply = trackedReply
        }
        updateWindowController.showUpdateFound(
            item: item,
            currentVersion: currentVersion,
            state: state,
            reply: dialogReply
        )
    }

    fileprivate func handleInstallerChoice(_ choice: SPUUserUpdateChoice) {
        if choice == .install {
            pendingUpdateVersion = nil
            Self.persistPendingUpdateVersion(nil)
        }
    }

    /// Records the user's answer to the update prompt that Sparkle receives.
    func noteUpdatePromptChoice(_ choice: SPUUserUpdateChoice) {
        hasConfirmedInstallThisSession = choice == .install
    }

    /// Sparkle finished downloading and asks whether to install and relaunch. The user already said
    /// yes on the update prompt ("Update and relaunch"), so only ask again when they have not.
    func handleReadyToInstall(reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard hasConfirmedInstallThisSession else {
            updateWindowController.showReady(reply: reply)
            return
        }
        DeveloperEventLog.shared.record(.updates, "Download verified, installing without a second prompt")
        reply(.install)
    }

    /// Sparkle ended the update session.
    func resetInstallConfirmation() {
        hasConfirmedInstallThisSession = false
    }

    private func handlePromptSuperseded(presented: String, latest: String, installRequested: Bool) {
        DeveloperEventLog.shared.record(.updates, "Replaced stale update prompt", detail: "v\(presented) superseded by v\(latest)")
        if installRequested {
            preapprovedInstall = .init(version: latest, expiresAt: Date().addingTimeInterval(UpdatePromptRevalidator.PreapprovedInstall.lifetime))
        }
        pendingUpdateVersion = latest
        statusText = "Update available: v\(latest)"
        Self.persistPendingUpdateVersion(latest)
        startFreshCheckWhenSessionEnds(attempt: 0)
    }

    /// Sparkle ignores new checks until the dismissed prompt's session closes, so wait for it
    /// (up to 10 s) and then run a check that presents the newest release.
    private func startFreshCheckWhenSessionEnds(attempt: Int) {
        guard let updater, !promptRevalidator.hasPendingPrompt else { return }
        guard !updater.sessionInProgress else {
            guard attempt < 40 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.startFreshCheckWhenSessionEnds(attempt: attempt + 1)
            }
            return
        }
        checkForUpdates()
    }

    private func completeCheckWithMinimumDuration(checkedAt: Date?, apply: @escaping @MainActor () -> Void) {
        let started = checkStartedAt
        activeCheckCancellation = nil
        progressTimer?.invalidate()
        progressTimer = nil
        safetyTimer?.invalidate()
        safetyTimer = nil

        guard let started, isChecking else {
            checkStartedAt = nil
            checkProgress = 0
            isChecking = false
            apply()
            return
        }

        let elapsed = Date().timeIntervalSince(started)
        let holdRemaining = max(0, Self.minimumCheckVisualDuration - elapsed)

        pendingCompletionWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.checkProgress = 1.0
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                guard let self else { return }
                self.checkStartedAt = nil
                self.isChecking = false
                self.checkProgress = 0.0
                apply()
            }
        }
        pendingCompletionWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + holdRemaining, execute: work)
    }

    private func finishCheckingImmediately(status: String) {
        pendingCompletionWork?.cancel()
        pendingCompletionWork = nil
        activeCheckCancellation = nil
        resetCheckingTimers()
        isChecking = false
        checkProgress = 0
        statusText = status
    }

    private func resetCheckingTimers() {
        progressTimer?.invalidate()
        progressTimer = nil
        safetyTimer?.invalidate()
        safetyTimer = nil
        checkStartedAt = nil
    }

    private func recordLastChecked(_ date: Date) {
        lastCheckedAt = date
        if !Self.isIsolatedMode {
            UserDefaults.standard.set(date, forKey: Self.lastCheckedDefaultsKey)
        }
    }

    /// The pending update to show on launch: only what a previous session confirmed, and only
    /// while it is still strictly newer than the running version, so installing or downgrading
    /// never advertises a stale update.
    nonisolated static func restorablePendingUpdateVersion(
        current: String,
        defaults: UserDefaults = .standard
    ) -> String? {
        guard let saved = defaults.string(forKey: pendingUpdateDefaultsKey) else { return nil }
        return isNewerVersion(saved, than: current) ? saved : nil
    }

    nonisolated static func persistPendingUpdateVersion(
        _ version: String?,
        defaults: UserDefaults = .standard
    ) {
        if let version {
            defaults.set(version, forKey: pendingUpdateDefaultsKey)
        } else {
            defaults.removeObject(forKey: pendingUpdateDefaultsKey)
        }
    }

    /// Sparkle only schedules the hourly automatic check against the previous session's last
    /// check date, so a quit right after a check left the pending indicators dark for an hour.
    /// A short silent check shortly after every launch keeps them honest.
    private func scheduleLaunchCheck() {
        guard !Self.isIsolatedMode, automaticallyChecksForUpdates else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            Task { @MainActor in
                guard let self, !self.isChecking else { return }
                self.checkForUpdates()
            }
        }
    }

    /// True when `candidate` represents a strictly newer version than `current`.
    /// Numeric components are compared numerically ("1.10" > "1.9"). When base versions match,
    /// a plain release supersedes a suffixed prerelease ("1.2" > "1.2-beta").
    nonisolated static func isNewerVersion(_ candidate: String, than current: String) -> Bool {
        let cleanCandidate = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCurrent = current.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseCandidate = cleanCandidate.split(separator: "-", maxSplits: 1).first.map(String.init) ?? cleanCandidate
        let baseCurrent = cleanCurrent.split(separator: "-", maxSplits: 1).first.map(String.init) ?? cleanCurrent
        if baseCandidate == baseCurrent {
            return !cleanCandidate.contains("-") && cleanCurrent.contains("-")
        }
        return baseCandidate.compare(baseCurrent, options: .numeric) == .orderedDescending
    }

    // MARK: - Developer Simulation

    static func sampleReleaseNotes(for version: String) -> String {
        """
        ### What's New in Toolbox v\(version)
        - **Port Killer** — inspect active listening TCP ports, pin favorites, and stop stuck dev servers in one click.
        - **Status Bar Menu** — customize which features appear in the menu-bar popover and reorder them.
        - **Update Flow** — refined dark release-notes sheet, inline progress tracking, and clearer status badges.

        Simulated release notes preview — no real network request or installation will occur.
        """
    }

    func applySimulationPreset(
        _ preset: UpdateSimulationPreset,
        version: String = "1.2.0",
        sizeBytes: Int64 = 3_565_158,
        errorMessage: String = "Unable to reach GitHub Releases (simulated network timeout)."
    ) {
        cancelSimulatedDialogFlow()
        resetCheckingTimers()
        pendingCompletionWork?.cancel()
        pendingCompletionWork = nil
        activeCheckCancellation = nil

        let cleanVersion = version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "1.2.0"
            : version.trimmingCharacters(in: .whitespacesAndNewlines)

        isSimulatingState = true
        activeSimulationPreset = preset
        isSparkleAvailable = true
        DeveloperEventLog.shared.record(.updates, "Applied update preset: \(preset.label)", detail: "version: \(cleanVersion)")

        switch preset {
        case .upToDate:
            isChecking = false
            checkProgress = 0
            pendingUpdateVersion = nil
            pendingUpdateSizeBytes = 0
            pendingReleaseNotes = nil
            lastCheckedAt = Date()
            lastCheckFailed = false
            lastCheckError = nil
            statusText = "You're on the latest version"

        case .checking:
            isChecking = true
            checkProgress = 0.62
            pendingUpdateVersion = nil
            pendingUpdateSizeBytes = 0
            pendingReleaseNotes = nil
            lastCheckFailed = false
            lastCheckError = nil
            statusText = "Checking for updates…"

        case .updateAvailable:
            isChecking = false
            checkProgress = 0
            pendingUpdateVersion = cleanVersion
            pendingUpdateSizeBytes = max(100_000, sizeBytes)
            pendingReleaseNotes = Self.sampleReleaseNotes(for: cleanVersion)
            lastCheckedAt = Date()
            lastCheckFailed = false
            lastCheckError = nil
            statusText = "Update available: v\(cleanVersion)"

        case .checkFailed:
            isChecking = false
            checkProgress = 0
            pendingUpdateVersion = nil
            pendingUpdateSizeBytes = 0
            pendingReleaseNotes = nil
            lastCheckFailed = true
            lastCheckError = errorMessage
            statusText = "Couldn't check for updates"

        case .neverChecked:
            isChecking = false
            checkProgress = 0
            pendingUpdateVersion = nil
            pendingUpdateSizeBytes = 0
            pendingReleaseNotes = nil
            lastCheckedAt = nil
            lastCheckFailed = false
            lastCheckError = nil
            statusText = "Automatic checks enabled"
        }
    }

    /// Runs an animated inline check progress bar before settling into the selected preset result.
    func runAnimatedSimulatedCheck(
        result: UpdateSimulationPreset = .updateAvailable,
        version: String = "1.2.0",
        sizeBytes: Int64 = 3_565_158,
        errorMessage: String = "Unable to reach GitHub Releases (simulated network timeout)."
    ) {
        cancelSimulatedDialogFlow()
        isSimulatingState = true
        activeSimulationPreset = .checking
        isSparkleAvailable = true
        beginCheckingState()

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isChecking else { return }
            self.completeCheckWithMinimumDuration(checkedAt: Date()) { [weak self] in
                guard let self else { return }
                let target: UpdateSimulationPreset = (result == .checking) ? .upToDate : result
                self.applySimulationPreset(
                    target,
                    version: version,
                    sizeBytes: sizeBytes,
                    errorMessage: errorMessage
                )
            }
        }
        simulatedFlowWorkItems.append(work)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95, execute: work)
    }

    /// Clears any in-memory simulation overrides and restores live Sparkle/UserDefaults state.
    func clearSimulation() {
        cancelSimulatedDialogFlow()
        resetCheckingTimers()
        pendingCompletionWork?.cancel()
        pendingCompletionWork = nil
        activeCheckCancellation = nil

        isSimulatingState = false
        activeSimulationPreset = nil
        isChecking = false
        checkProgress = 0
        pendingUpdateVersion = nil
        pendingUpdateSizeBytes = 0
        pendingReleaseNotes = nil
        lastCheckFailed = false
        lastCheckError = nil

        if let updater {
            isSparkleAvailable = true
            if Self.isIsolatedMode {
                lastCheckedAt = nil
            } else {
                lastCheckedAt = (UserDefaults.standard.object(forKey: Self.lastCheckedDefaultsKey) as? Date)
                    ?? updater.lastUpdateCheckDate
            }
            statusText = lastCheckedAt != nil ? "Up to date" : "Automatic checks enabled"
        } else {
            isSparkleAvailable = false
            lastCheckedAt = Self.isIsolatedMode
                ? nil
                : (UserDefaults.standard.object(forKey: Self.lastCheckedDefaultsKey) as? Date)
            statusText = "Available when running from Toolbox.app"
        }
    }

    /// Opens the custom dark `ToolboxUpdateWindowController` in the requested preview state.
    func presentUpdateDialogPreview(
        _ kind: UpdateDialogPreviewKind,
        version: String = "1.2.0",
        sizeBytes: Int64 = 3_565_158,
        errorMessage: String = "The update package signature could not be verified (simulated error).",
        releaseNotesHTML: String? = nil
    ) {
        cancelSimulatedDialogFlow()
        let cleanVersion = version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "1.2.0"
            : version.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveSize = max(100_000, sizeBytes)
        let customNotes = releaseNotesHTML?.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = (customNotes?.isEmpty == false ? customNotes! : Self.sampleReleaseNotes(for: cleanVersion))
        DeveloperEventLog.shared.record(.updates, "Opened update dialog preview: \(kind.label)", detail: "v\(cleanVersion)")

        switch kind {
        case .updateAvailable:
            updateWindowController.showPreviewAvailable(
                version: cleanVersion,
                currentVersion: currentVersion,
                sizeBytes: effectiveSize,
                notes: notes,
                onInstall: { [weak self] in
                    self?.startSimulatedDownload(totalBytes: effectiveSize, autoAdvanceToInstall: true, version: cleanVersion)
                }
            )

        case .permissionPrompt:
            updateWindowController.showPermission { response in
                let choice = response.automaticUpdateChecks ? "Automatic checks enabled (simulated)" : "Automatic checks skipped (simulated)"
                HUDToast.shared.show(title: choice, symbol: "info.circle.fill", tone: .info)
            }

        case .downloading:
            startSimulatedDownload(totalBytes: effectiveSize, autoAdvanceToInstall: false, version: cleanVersion)

        case .extracting:
            startSimulatedExtraction(autoAdvanceToReady: false, version: cleanVersion)

        case .readyToInstall:
            startSimulatedReadyAndInstall(version: cleanVersion, askFirst: true)

        case .installing:
            updateWindowController.showInstalling()

        case .error:
            updateWindowController.showError(errorMessage) {}
        }
    }

    func dismissUpdateDialog() {
        cancelSimulatedDialogFlow()
        updateWindowController.dismiss()
    }

    private func startSimulatedDownload(totalBytes: Int64, autoAdvanceToInstall: Bool, version: String) {
        cancelSimulatedDialogFlow()
        let total = UInt64(max(100_000, totalBytes))
        updateWindowController.showDownloadStarted { [weak self] in
            self?.cancelSimulatedDialogFlow()
        }
        updateWindowController.setExpectedLength(total)

        let steps = autoAdvanceToInstall ? 14 : 10
        let targetFraction = autoAdvanceToInstall ? 1.0 : 0.68
        let chunk = UInt64((Double(total) * targetFraction) / Double(steps))

        for step in 1...steps {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.updateWindowController.addReceivedBytes(chunk)
                if step == steps && autoAdvanceToInstall {
                    self.startSimulatedExtraction(autoAdvanceToReady: true, version: version)
                }
            }
            simulatedFlowWorkItems.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(step) * 0.09, execute: work)
        }
    }

    private func startSimulatedExtraction(autoAdvanceToReady: Bool, version: String) {
        updateWindowController.showExtracting()
        let steps = autoAdvanceToReady ? 8 : 6
        let targetProgress = autoAdvanceToReady ? 1.0 : 0.65

        for step in 1...steps {
            let progress = (Double(step) / Double(steps)) * targetProgress
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.updateWindowController.setExtractionProgress(progress)
                if step == steps && autoAdvanceToReady {
                    // Mirrors the real flow: "Update and relaunch" already confirmed the install.
                    self.startSimulatedReadyAndInstall(version: version, askFirst: false)
                }
            }
            simulatedFlowWorkItems.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(step) * 0.08, execute: work)
        }
    }

    private func startSimulatedReadyAndInstall(version: String, askFirst: Bool) {
        guard askFirst else {
            finishSimulatedInstall(version: version)
            return
        }
        updateWindowController.showReady { [weak self] choice in
            guard let self, choice == .install else { return }
            self.finishSimulatedInstall(version: version)
        }
    }

    private func finishSimulatedInstall(version: String) {
        updateWindowController.showInstalling()
        let finish = DispatchWorkItem { [weak self] in
            self?.updateWindowController.dismiss()
            HUDToast.shared.show(
                title: "Simulated update to v\(version) complete (no changes made)",
                symbol: "checkmark.circle.fill",
                tone: .info
            )
        }
        simulatedFlowWorkItems.append(finish)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: finish)
    }

    private func cancelSimulatedDialogFlow() {
        for item in simulatedFlowWorkItems {
            item.cancel()
        }
        simulatedFlowWorkItems.removeAll()
    }

    // MARK: - Testing & Snapshot Support

    func configureStateForTesting(
        isSparkleAvailable: Bool? = nil,
        isChecking: Bool = false,
        checkProgress: Double = 0.0,
        pendingUpdateVersion: String? = nil,
        pendingUpdateSizeBytes: Int64 = 0,
        lastCheckedAt: Date? = nil,
        lastCheckFailed: Bool = false,
        lastCheckError: String? = nil
    ) {
        resetCheckingTimers()
        pendingCompletionWork?.cancel()
        pendingCompletionWork = nil
        if let isSparkleAvailable {
            self.isSparkleAvailable = isSparkleAvailable
        }
        self.isChecking = isChecking
        self.checkProgress = checkProgress
        self.pendingUpdateVersion = pendingUpdateVersion
        self.pendingUpdateSizeBytes = pendingUpdateSizeBytes
        self.lastCheckedAt = lastCheckedAt
        self.lastCheckFailed = lastCheckFailed
        self.lastCheckError = lastCheckError
        if isChecking {
            self.statusText = "Checking for updates…"
        } else if let pendingUpdateVersion {
            self.statusText = "Update available: v\(pendingUpdateVersion)"
        } else if lastCheckFailed {
            self.statusText = "Couldn't check for updates"
        } else {
            self.statusText = "You're on the latest version"
        }
    }
}

// MARK: - SPUUpdaterDelegate

extension UpdateManager: SPUUpdaterDelegate {
    nonisolated func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        Task { @MainActor in
            if !self.isChecking {
                self.isBackgroundCheckActive = true
            }
        }
    }

    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = item.displayVersionString
        let size = Int64(item.contentLength)
        let notes = item.itemDescription
        Task { @MainActor in
            let wasBackground = !self.isChecking
            guard Self.isNewerVersion(version, than: self.currentVersion) else {
                self.pendingUpdateVersion = nil
                self.handleCheckFoundNothing()
                return
            }
            self.pendingUpdateVersion = version
            self.pendingUpdateSizeBytes = size
            self.pendingReleaseNotes = notes
            Self.persistPendingUpdateVersion(version)
            self.lastCheckFailed = false
            self.lastCheckError = nil
            let now = Date()
            self.recordLastChecked(now)
            self.statusText = "Update available: v\(version)"
            if wasBackground {
                self.recordBackgroundCheckOutcome("Update found: v\(version)", at: now)
            }
        }
    }

    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        Task { @MainActor in
            self.handleCheckFoundNothing()
        }
    }

    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        let ns = error as NSError
        let isNoUpdate = ns.domain == SUSparkleErrorDomain && ns.code == Int(SUError.noUpdateError.rawValue)
        let rawReason = ns.userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber
        let reason = rawReason.map { SPUNoUpdateFoundReason(rawValue: OSStatus($0.intValue)) }
        let msg = error.localizedDescription
        Task { @MainActor in
            if isNoUpdate && (reason == nil || reason == .onLatestVersion || reason == .onNewerThanLatestVersion || reason == .unknown) {
                self.handleCheckFoundNothing()
            } else {
                self.handleCheckFailed(msg)
            }
        }
    }

    nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        let ns = error as NSError
        if ns.domain == SUSparkleErrorDomain,
           let code = SUError(rawValue: OSStatus(ns.code)),
           code == .noUpdateError || code == .installationCanceledError || code == .installationAuthorizeLaterError {
            return
        }
        let msg = error.localizedDescription
        Task { @MainActor in
            self.handleCheckFailed(msg)
        }
    }

    nonisolated func updater(
        _ updater: SPUUpdater,
        userDidMake choice: SPUUserUpdateChoice,
        forUpdate item: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        Task { @MainActor in
            self.handleInstallerChoice(choice)
        }
    }
}
