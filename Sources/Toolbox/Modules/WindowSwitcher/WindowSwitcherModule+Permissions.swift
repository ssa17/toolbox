import AppKit
import Combine
import SwiftUI

/// WindowSwitcherModule's permissions. Accessibility is required; Screen Recording is optional (thumbnails).
/// The Screen Recording grant itself lives in `PermissionsManager` (one source for every
/// feature); this module keeps its own request, "Waiting…" state, and grant toast.
extension WindowSwitcherModule {
    var screenRecordingGranted: Bool {
        PermissionsManager.shared.isScreenRecordingGranted
    }

    /// Accessibility is required; Screen Recording is optional and only for live
    /// thumbnails (without it the switcher shows app icons).
    func permissionNeeds(in config: ToolboxConfig) -> [ModulePermissionNeed] {
        var needs = defaultPermissionNeeds
        if config.windowSwitcher.showThumbnails {
            needs.append(.optional(.screenRecording, reason: "Live thumbnails need Screen Recording."))
        }
        return needs
    }

    var lastErrorPublisher: AnyPublisher<String?, Never>? {
        $lastError.eraseToAnyPublisher()
    }

    func requestPermission(_ kind: ModulePermissionNeed.Kind) {
        if kind == .screenRecording {
            requestScreenAccess()
        } else {
            PermissionsManager.shared.requestPermission(kind)
        }
    }

    func openPermissionSettings(_ kind: ModulePermissionNeed.Kind) {
        if kind == .screenRecording {
            openScreenSettings()
        } else {
            PermissionsManager.shared.openPermissionSettings(kind)
        }
    }

    func permissionAwaitingPublisher(_ kind: ModulePermissionNeed.Kind) -> AnyPublisher<Bool, Never>? {
        kind == .screenRecording
            ? $isAwaitingScreenPermission.eraseToAnyPublisher()
            : PermissionsManager.shared.awaitingPublisher(kind)
    }

    /// Called once from `init`: redraw with the shared grant and run this module's own
    /// request flow on every check.
    func observeSharedScreenRecording() {
        let permissions = PermissionsManager.shared
        permissions.$isScreenRecordingGranted
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &screenPermissionCancellables)
        permissions.screenRecordingChecks
            .sink { [weak self] check in self?.handleScreenRecordingCheck(check) }
            .store(in: &screenPermissionCancellables)
    }

    func refreshScreenPermission() {
        PermissionsManager.shared.refreshScreenRecording()
    }

    func probeLiveScreenPermission() {
        PermissionsManager.shared.probeScreenRecording()
    }

    /// Finishes this module's own request when the shared grant arrives, and expires its
    /// awaiting window.
    private func handleScreenRecordingCheck(_ check: ScreenRecordingCheck) {
        if check.isGranted {
            let awaiting = awaitingScreenGrantDeadline.map { Date() <= $0 } ?? false
            stopAwaitingScreenGrant()
            if awaiting && !check.wasGranted && !PermissionsManager.isRunningInDiagnosticMode {
                recentScreenGrantUntil = Date().addingTimeInterval(60)
                HUDToast.shared.show(
                    title: "Screen Recording allowed. Window Switcher thumbnails are ready.",
                    symbol: "checkmark.shield.fill",
                    tone: .success
                )
            }
        } else if let deadline = awaitingScreenGrantDeadline, Date() > deadline {
            stopAwaitingScreenGrant()
        }
    }

    func requestScreenAccess() {
        refreshScreenPermission()
        guard !screenRecordingGranted else { return }
        guard !isScreenRequestInFlight else { return }

        beginAwaitingScreenGrant()

        guard !PermissionsManager.isRunningInDiagnosticMode else { return }

        if hasPromptedScreenThisSession {
            openScreenSettings()
            return
        }

        hasPromptedScreenThisSession = true
        isScreenRequestInFlight = true
        if PermissionsManager.hasSystemPermissionPromptWindow() {
            isScreenRequestInFlight = false
            return
        }
        _ = ScreenCapturePermission.requestAccess()

        let appearDeadline = Date().addingTimeInterval(1.1)
        func checkPromptAppearance() {
            MainActor.assumeIsolated {
                self.probeLiveScreenPermission()
                if self.screenRecordingGranted || PermissionsManager.hasSystemPermissionPromptWindow() {
                    self.isScreenRequestInFlight = false
                    return
                }
                if Date() >= appearDeadline {
                    self.isScreenRequestInFlight = false
                    self.openScreenSettings()
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                        checkPromptAppearance()
                    }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            checkPromptAppearance()
        }
    }

    func openScreenSettings() {
        beginAwaitingScreenGrant()
        ScreenCapturePermission.openSystemSettings()
    }

    func beginAwaitingScreenGrant() {
        isAwaitingScreenPermission = true
        awaitingScreenGrantDeadline = Date().addingTimeInterval(120)
        screenPermissionPollTask?.cancel()
        screenPermissionPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 450_000_000)
                if Task.isCancelled { return }
                guard let self,
                      let deadline = self.awaitingScreenGrantDeadline,
                      Date() <= deadline else {
                    self?.stopAwaitingScreenGrant()
                    return
                }
                self.probeLiveScreenPermission()
                if self.screenRecordingGranted {
                    return
                }
            }
        }
    }

    func stopAwaitingScreenGrant() {
        isAwaitingScreenPermission = false
        awaitingScreenGrantDeadline = nil
        screenPermissionPollTask?.cancel()
        screenPermissionPollTask = nil
    }

    func setScreenRecordingGrantedForTesting(_ granted: Bool) {
        PermissionsManager.shared.setSimulatedScreenRecordingGranted(granted)
    }
}
