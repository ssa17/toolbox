import AppKit
import Foundation
import Sparkle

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
        manager.handleReadyToInstall(reply: reply)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        manager.updateWindowController.showInstalling()
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        manager.updateWindowController.dismiss()
        acknowledgement()
    }

    func dismissUpdateInstallation() {
        manager.promptRevalidator.reset()
        manager.resetInstallConfirmation()
        manager.updateWindowController.dismiss()
    }

    func showUpdateInFocus() {
        guard manager.updateWindowController.window.isVisible else { return }
        manager.updateWindowController.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
