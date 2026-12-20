import AppKit
import Combine
import SwiftUI

/// ScreenOCRModule's permissions. Screen Recording is required while the capture shortcut is on.
/// The Screen Recording grant itself lives in `PermissionsManager` (one source for every
/// feature); this module keeps its own request, "Waiting…" state, and grant toast.
extension ScreenOCRModule {
    var screenRecordingGranted: Bool {
        PermissionsManager.shared.isScreenRecordingGranted
    }

    /// Screen Recording is required while the capture shortcut is on.
    func permissionNeeds(in config: ToolboxConfig) -> [ModulePermissionNeed] {
        // Shortcut on: required (badge turns orange). Shortcut off: Capture Now still needs it,
        // so it stays asked for as an optional, slim line without an orange badge.
        config.screenOCR.enabled
            ? [.required(.screenRecording, reason: "Screen OCR needs it to read the area you select.")]
            : [.optional(.screenRecording, reason: "Capture Now needs Screen Recording.")]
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
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.pendingReopenToastKey)
                UserDefaults.standard.set(screenRequestFromDashboard, forKey: ScreenOCRModule.pendingReopenFromDashboardKey)
                waitForSystemSettingsSheetAndReturnToApp()
            }
        } else if let deadline = awaitingScreenGrantDeadline, Date() > deadline {
            stopAwaitingScreenGrant()
        }
    }

    /// Waits for macOS System Settings' "Quit & Reopen / Later" sheet to be dismissed before
    /// focusing Toolbox, so Toolbox never jumps in front of the macOS dialog while the user is
    /// choosing "Quit & Reopen" or "Later".
    func waitForSystemSettingsSheetAndReturnToApp() {
        sheetWaitTask?.cancel()
        sheetWaitTask = Task { @MainActor [weak self] in
            // Give System Settings ~350ms to present its post-toggle "Quit & Reopen / Later" sheet.
            try? await Task.sleep(nanoseconds: 350_000_000)
            if Task.isCancelled { return }

            let deadline = Date().addingTimeInterval(30)
            while !Task.isCancelled && Date() <= deadline {
                let hasSheet = PermissionsManager.hasSystemSettingsAlertSheet()
                    || PermissionsManager.hasSystemPermissionPromptWindow()
                if !hasSheet {
                    break
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            if Task.isCancelled { return }
            guard let self, self.screenRecordingGranted else { return }
            UserDefaults.standard.removeObject(forKey: Self.pendingReopenToastKey)
            UserDefaults.standard.removeObject(forKey: ScreenOCRModule.pendingReopenFromDashboardKey)
            // From a capture shortcut or the menu bar, just the toast: the Dashboard opens only when
            // the request started there.
            if self.screenRequestFromDashboard {
                MainWindowController.shared.show(destination: nil)
            }
            HUDToast.shared.show(
                title: "Screen Recording allowed. Screen OCR is ready.",
                symbol: "checkmark.shield.fill",
                tone: .success
            )
        }
    }

    func requestScreenAccess() {
        refreshScreenPermission()
        guard !screenRecordingGranted else { return }
        guard !isScreenRequestInFlight else { return }

        screenRequestFromDashboard = MainWindowController.shared.isDashboardFocused
        beginAwaitingScreenGrant()

        guard !PermissionsManager.isRunningInDiagnosticMode else { return }

        if hasPromptedScreenThisSession {
            openScreenSettingsForPendingRequest()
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
                    self.openScreenSettingsForPendingRequest()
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

    /// "Open Settings" buttons: a new request, so remember whether it came from the Dashboard.
    func openScreenSettings() {
        screenRequestFromDashboard = MainWindowController.shared.isDashboardFocused
        openScreenSettingsForPendingRequest()
    }

    /// Falls back to System Settings for a request `requestScreenAccess()` already started (and
    /// already recorded the origin for).
    func openScreenSettingsForPendingRequest() {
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

    /// Test hook to force the Screen Recording permission UI state.
    func setScreenRecordingGrantedForTesting(_ granted: Bool) {
        PermissionsManager.shared.setSimulatedScreenRecordingGranted(granted)
    }
}
