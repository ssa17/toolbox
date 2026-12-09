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

    internal lazy var updateWindowController: ToolboxUpdateWindowController = {
        let controller = ToolboxUpdateWindowController()
        controller.onWindowClosed = { [weak self] in
            self?.cancelSimulatedDialogFlow()
        }
        return controller
    }()

    private static let shortTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    private static let fullDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    private override init() {
        let info = Bundle.main.infoDictionary
        self.currentVersion = (info?["CFBundleShortVersionString"] as? String) ?? "1.0"
        self.buildNumber = (info?["CFBundleVersion"] as? String) ?? "1"
        super.init()

        if !Self.isIsolatedMode {
            self.lastCheckedAt = UserDefaults.standard.object(forKey: Self.lastCheckedDefaultsKey) as? Date
        }

        configureSparkleIfBundled()
    }

    var formattedLastChecked: String {
        formattedLastChecked(relativeTo: Date())
    }

    func formattedLastChecked(relativeTo now: Date) -> String {
        guard let lastCheckedAt else { return "Never" }
        let timeStr = Self.shortTimeFormatter.string(from: lastCheckedAt)
        let elapsed = now.timeIntervalSince(lastCheckedAt)
        if elapsed >= -5 && elapsed < 60 {
            return "Just now (\(timeStr))"
        }
        let cal = Calendar.current
        if cal.isDate(lastCheckedAt, inSameDayAs: now) {
            return "Today at \(timeStr)"
        }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now),
           cal.isDate(lastCheckedAt, inSameDayAs: yesterday) {
            return "Yesterday at \(timeStr)"
        }
        return Self.fullDateFormatter.string(from: lastCheckedAt)
    }

    var formattedPendingSize: String? {
        guard pendingUpdateSizeBytes > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: pendingUpdateSizeBytes, countStyle: .file)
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

    fileprivate func beginCheckingStateIfNeeded() {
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

    fileprivate func setActiveCheckCancellation(_ cancellation: @escaping () -> Void) {
        activeCheckCancellation = cancellation
    }

    fileprivate func handleCheckFoundNothing() {
        let wasBackground = !isChecking
        let now = Date()
        pendingUpdateVersion = nil
        pendingUpdateSizeBytes = 0
        pendingReleaseNotes = nil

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

    fileprivate func handleCheckFailed(_ message: String) {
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

    fileprivate func handleUpdateFound(
        item: SUAppcastItem,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        let available = item.displayVersionString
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

        finishCheckingImmediately(status: "Update available: v\(available)")
        updateWindowController.showUpdateFound(
            item: item,
            currentVersion: currentVersion,
            state: state,
            reply: reply
        )
    }

    fileprivate func handleInstallerChoice(_ choice: SPUUserUpdateChoice) {
        if choice == .install {
            pendingUpdateVersion = nil
        }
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

    /// True when `candidate` represents a strictly newer version than `current`.
    /// Numeric components are compared numerically ("1.10" > "1.9"). When base versions match,
    /// a plain release supersedes a suffixed prerelease ("1.2" > "1.2-beta").
    static func isNewerVersion(_ candidate: String, than current: String) -> Bool {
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
                HUDToast.shared.show(title: choice, symbol: "info.circle.fill", tint: .blue)
            }

        case .downloading:
            startSimulatedDownload(totalBytes: effectiveSize, autoAdvanceToInstall: false, version: cleanVersion)

        case .extracting:
            startSimulatedExtraction(autoAdvanceToReady: false, version: cleanVersion)

        case .readyToInstall:
            startSimulatedReadyAndInstall(version: cleanVersion)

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
                    self.startSimulatedReadyAndInstall(version: version)
                }
            }
            simulatedFlowWorkItems.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(step) * 0.08, execute: work)
        }
    }

    private func startSimulatedReadyAndInstall(version: String) {
        updateWindowController.showReady { [weak self] choice in
            guard let self else { return }
            guard choice == .install else { return }
            self.updateWindowController.showInstalling()
            let finish = DispatchWorkItem { [weak self] in
                self?.updateWindowController.dismiss()
                HUDToast.shared.show(
                    title: "Simulated update to v\(version) complete (no changes made)",
                    symbol: "checkmark.circle.fill",
                    tint: .blue
                )
            }
            self.simulatedFlowWorkItems.append(finish)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: finish)
        }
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

// MARK: - Quiet Custom SPUUserDriver

/// Custom `SPUUserDriver` that keeps update checks silent/inline inside Settings & the menu bar,
/// only presenting `ToolboxUpdateWindowController` when a genuinely newer version is found
/// or while downloading/installing an update.
@MainActor
final class ToolboxUserDriver: NSObject, SPUUserDriver {
    private unowned let manager: UpdateManager

    init(manager: UpdateManager) {
        self.manager = manager
    }

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        manager.updateWindowController.showPermission(reply: reply)
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        manager.setActiveCheckCancellation(cancellation)
        manager.beginCheckingStateIfNeeded()
    }

    func showUpdateFound(
        with appcastItem: SUAppcastItem,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        manager.handleUpdateFound(item: appcastItem, state: state, reply: reply)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        manager.updateWindowController.showReleaseNotes(downloadData)
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {
        // Keep the inline appcast description or fallback text already rendered.
    }

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        let ns = error as NSError
        let rawReason = ns.userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber
        let reason = rawReason.map { SPUNoUpdateFoundReason(rawValue: OSStatus($0.intValue)) }
        if reason == nil || reason == .onLatestVersion || reason == .onNewerThanLatestVersion || reason == .unknown {
            manager.handleCheckFoundNothing()
        } else {
            manager.handleCheckFailed(error.localizedDescription)
        }
        acknowledgement()
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        if manager.updateWindowController.window.isVisible {
            manager.handleCheckFailed(error.localizedDescription)
            manager.updateWindowController.showError(error.localizedDescription, acknowledgement: acknowledgement)
        } else {
            manager.handleCheckFailed(error.localizedDescription)
            acknowledgement()
        }
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        manager.updateWindowController.showDownloadStarted(cancellation: cancellation)
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        manager.updateWindowController.setExpectedLength(expectedContentLength)
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        manager.updateWindowController.addReceivedBytes(length)
    }

    func showDownloadDidStartExtractingUpdate() {
        manager.updateWindowController.showExtracting()
    }

    func showExtractionReceivedProgress(_ progress: Double) {
        manager.updateWindowController.setExtractionProgress(progress)
    }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        manager.updateWindowController.showReady(reply: reply)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        manager.updateWindowController.showInstalling()
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        manager.updateWindowController.dismiss()
        acknowledgement()
    }

    func dismissUpdateInstallation() {
        manager.updateWindowController.dismiss()
    }

    func showUpdateInFocus() {
        guard manager.updateWindowController.window.isVisible else { return }
        manager.updateWindowController.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
