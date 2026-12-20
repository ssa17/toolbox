import Combine
import SwiftUI

/// A macOS permission a feature needs (feature pages upgrade, S1). Modules list their
/// needs with `ToolboxModule.permissionNeeds(in:)`; the module detail container shows one
/// `ModulePermissionBanner` for them, and status badges turn orange only for missing
/// required needs.
struct ModulePermissionNeed: Equatable, Identifiable {
    enum Kind: String, CaseIterable, Identifiable {
        case accessibility
        case screenRecording
        case inputMonitoring

        var id: String { rawValue }

        /// Name as macOS shows it in Privacy & Security.
        var title: String {
            switch self {
            case .accessibility: return "Accessibility"
            case .screenRecording: return "Screen Recording"
            case .inputMonitoring: return "Input Monitoring"
            }
        }

        /// Only TCC grants Toolbox can reset with `tccutil` offer "Reset Permission".
        var supportsReset: Bool {
            switch self {
            case .accessibility, .inputMonitoring: return true
            case .screenRecording: return false
            }
        }
    }

    enum Importance: String, Equatable {
        /// The feature can't work without it: orange banner, orange status badge.
        case required
        /// One part of the feature needs it: slim line, badge unaffected.
        case optional
    }

    let kind: Kind
    let importance: Importance
    /// One short line: what the permission is for.
    let reason: String

    var id: String { "\(kind.rawValue).\(importance.rawValue)" }

    static func required(_ kind: Kind, reason: String) -> ModulePermissionNeed {
        ModulePermissionNeed(kind: kind, importance: .required, reason: reason)
    }

    static func optional(_ kind: Kind, reason: String) -> ModulePermissionNeed {
        ModulePermissionNeed(kind: kind, importance: .optional, reason: reason)
    }
}

// MARK: - PermissionsManager by kind

extension PermissionsManager {
    func isGranted(_ kind: ModulePermissionNeed.Kind) -> Bool {
        switch kind {
        case .accessibility: return isAccessibilityGranted
        case .screenRecording: return isScreenRecordingGranted
        case .inputMonitoring: return isInputMonitoringGranted
        }
    }

    /// The real macOS grant, ignoring any Developer Tools override.
    func actualGrant(_ kind: ModulePermissionNeed.Kind) -> Bool {
        switch kind {
        case .accessibility: return actualAccessibilityGranted
        case .screenRecording: return lastActualScreenRecordingGranted
        case .inputMonitoring: return actualInputMonitoringGranted
        }
    }

    /// Developer Tools override of the grant the UI shows (nil = live).
    func simulatedGrant(_ kind: ModulePermissionNeed.Kind) -> Bool? {
        switch kind {
        case .accessibility: return simulatedAccessibilityGranted
        case .screenRecording: return simulatedScreenRecordingGranted
        case .inputMonitoring: return simulatedInputMonitoringGranted
        }
    }

    func setSimulatedGrant(_ kind: ModulePermissionNeed.Kind, _ simulated: Bool?) {
        switch kind {
        case .accessibility: setSimulatedAccessibilityGranted(simulated)
        case .screenRecording: setSimulatedScreenRecordingGranted(simulated)
        case .inputMonitoring: setSimulatedInputMonitoringGranted(simulated)
        }
    }

    var hasSimulatedGrant: Bool {
        ModulePermissionNeed.Kind.allCases.contains { simulatedGrant($0) != nil }
    }

    /// Whether "Not working?" should offer Reset for `kind` (ad-hoc builds, or a grant that
    /// didn't take).
    func canResetPermission(_ kind: ModulePermissionNeed.Kind) -> Bool {
        switch kind {
        case .accessibility: return isAdHocSigned || hasAttemptedGrantWithoutSuccess
        case .inputMonitoring: return isAdHocSigned || hasAttemptedInputMonitoringGrantWithoutSuccess
        case .screenRecording: return false
        }
    }

    func isResettingPermission(_ kind: ModulePermissionNeed.Kind) -> Bool {
        switch kind {
        case .accessibility: return isResettingAccessibility
        case .inputMonitoring: return isResettingInputMonitoring
        case .screenRecording: return false
        }
    }

    /// Default "Grant Access…": the system prompt, then System Settings, then wait for the grant.
    func requestPermission(_ kind: ModulePermissionNeed.Kind) {
        switch kind {
        case .accessibility: promptAndOpenSettings()
        case .inputMonitoring: requestInputMonitoringAccess()
        case .screenRecording: openScreenRecordingSettingsAndAwait()
        }
    }

    /// Default "Open Settings": the matching Privacy & Security pane.
    func openPermissionSettings(_ kind: ModulePermissionNeed.Kind) {
        switch kind {
        case .accessibility: openAccessibilitySettings()
        case .inputMonitoring: openInputMonitoringSettings()
        case .screenRecording: openScreenRecordingSettingsAndAwait()
        }
    }

    func resetPermission(_ kind: ModulePermissionNeed.Kind) {
        switch kind {
        case .accessibility: resetAndRegrantAccessibility()
        case .inputMonitoring: resetAndRegrantInputMonitoring()
        case .screenRecording: break
        }
    }

    /// Default "Waiting…" state for `kind`.
    func awaitingPublisher(_ kind: ModulePermissionNeed.Kind) -> AnyPublisher<Bool, Never> {
        switch kind {
        case .accessibility: return $isAwaitingAccessibilityGrant.eraseToAnyPublisher()
        case .inputMonitoring: return $isAwaitingInputMonitoringGrant.eraseToAnyPublisher()
        case .screenRecording: return $isAwaitingScreenRecordingGrant.eraseToAnyPublisher()
        }
    }
}

// MARK: - Module helpers

extension ToolboxModule {
    /// The default need list: one required Accessibility need when `requiresAccessibility`.
    /// Overrides that add needs start from this.
    var defaultPermissionNeeds: [ModulePermissionNeed] {
        requiresAccessibility ? [.required(.accessibility, reason: accessibilityReason)] : []
    }

    /// Needs from `permissionNeeds(in:)` that aren't granted yet.
    func missingPermissionNeeds(in config: ToolboxConfig) -> [ModulePermissionNeed] {
        permissionNeeds(in: config).filter { !isPermissionGranted($0.kind) }
    }

    /// True when a required permission is missing. Drives the orange status badge and dot,
    /// and hides the module's error notice (the banner already explains the problem).
    func isMissingRequiredPermission(in config: ToolboxConfig) -> Bool {
        missingPermissionNeeds(in: config).contains { $0.importance == .required }
    }

    /// Status badge/dot needs attention: an enabled module while Toolbox is paused or a
    /// required permission is missing (`attentionTint` picks the colour). Optional
    /// permissions never flag it.
    func needsAttention(in config: ToolboxConfig) -> Bool {
        guard isEnabled(in: config) else { return false }
        return !config.general.appEnabled || isMissingRequiredPermission(in: config)
    }
}
