import AppKit
import Combine

/// One Screen Recording check: the shared grant before and after it. Sent on every check
/// (not only changes) so feature modules can also expire their own awaiting windows.
struct ScreenRecordingCheck: Equatable {
    let wasGranted: Bool
    let isGranted: Bool
}

/// Screen Recording, held once for every feature (feature pages upgrade, S1). Screen OCR,
/// Quick Screenshot, and Window Switcher keep their own request flows and "ready" toasts,
/// driven by `screenRecordingChecks`; their `screenRecordingGranted` reads from here.
extension PermissionsManager {
    /// Re-reads the (process-cached) grant.
    func refreshScreenRecording() {
        applyScreenRecordingCheck(ScreenCapturePermission.isGranted)
    }

    /// Asks a fresh `--check-screen-recording` child process, which sees live grants and
    /// revocations; the result is applied when it returns.
    func probeScreenRecording() {
        ScreenCapturePermission.probeUncachedAsync { [weak self] granted in
            self?.applyScreenRecordingCheck(granted)
        }
    }

    /// Applies a real check result. The simulated value, when set, wins.
    func applyScreenRecordingCheck(_ actual: Bool) {
        let wasGranted = isScreenRecordingGranted
        lastActualScreenRecordingGranted = actual
        let effective = simulatedScreenRecordingGranted ?? actual
        if effective != isScreenRecordingGranted {
            isScreenRecordingGranted = effective
        }
        if effective {
            stopAwaitingScreenRecordingGrant()
        } else if let deadline = screenRecordingAwaitingDeadline, Date() > deadline {
            stopAwaitingScreenRecordingGrant()
        }
        screenRecordingChecks.send(ScreenRecordingCheck(wasGranted: wasGranted, isGranted: effective))
    }

    /// Overrides the reported Screen Recording grant for tests and snapshots (nil = real).
    func setSimulatedScreenRecordingGranted(_ simulated: Bool?) {
        simulatedScreenRecordingGranted = simulated
        applyScreenRecordingCheck(lastActualScreenRecordingGranted)
    }

    /// Default "Allow…" for features without their own Screen Recording flow: opens the
    /// Screen Recording pane and watches for the grant for two minutes.
    func openScreenRecordingSettingsAndAwait() {
        beginAwaitingScreenRecordingGrant()
        ScreenCapturePermission.openSystemSettings()
    }

    func beginAwaitingScreenRecordingGrant() {
        guard !isScreenRecordingGranted else { return }
        isAwaitingScreenRecordingGrant = true
        screenRecordingAwaitingDeadline = Date().addingTimeInterval(120)
        screenRecordingPollTask?.cancel()
        guard !Self.isRunningInDiagnosticMode else { return }
        screenRecordingPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 450_000_000)
                if Task.isCancelled { return }
                guard let self, self.isAwaitingScreenRecordingGrant else { return }
                self.probeScreenRecording()
            }
        }
    }

    func stopAwaitingScreenRecordingGrant() {
        guard isAwaitingScreenRecordingGrant || screenRecordingPollTask != nil else { return }
        isAwaitingScreenRecordingGrant = false
        screenRecordingAwaitingDeadline = nil
        screenRecordingPollTask?.cancel()
        screenRecordingPollTask = nil
    }
}
