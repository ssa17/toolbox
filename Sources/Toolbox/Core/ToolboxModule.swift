import Combine
import SwiftUI

enum ModuleCategory: String, CaseIterable, Identifiable {
    case windowAndDock = "Window & Dock"
    case productivity = "Clipboard & Text"
    case developer = "Developer Tools"
    case system = "System & Power"
    case automation = "Commands & Shortcuts"

    var id: String { rawValue }
}

/// Protocol for all Toolbox utility modules.
/// Adding a new feature only requires implementing this protocol and registering it in `ModuleRegistry`.
@MainActor
protocol ToolboxModule: AnyObject {
    var id: String { get }
    var name: String { get }
    var tagline: String { get }
    var aboutSummary: String { get }
    var featureTips: [String] { get }
    var symbolName: String { get }
    var accentColor: Color { get }
    var category: ModuleCategory { get }

    var requiresAccessibility: Bool { get }
    var accessibilityReason: String { get }
    var supportsMenuBar: Bool { get }
    var supportsEnableToggle: Bool { get }

    var isRunning: Bool { get }

    func isEnabled(in config: ToolboxConfig) -> Bool
    func setEnabled(_ enabled: Bool, in config: inout ToolboxConfig)

    func statusText(in config: ToolboxConfig, accessibilityGranted: Bool) -> String
    func shortcutText(in config: ToolboxConfig) -> String?

    func start()
    func stop()
    func reload(with config: ToolboxConfig)

    /// Return the module's SwiftUI customization view.
    func makeSettingsView() -> AnyView

    // MARK: Permissions (feature pages upgrade, S1)

    /// macOS permissions this module needs with `config`. Default: one required
    /// Accessibility need when `requiresAccessibility` (see `defaultPermissionNeeds`).
    func permissionNeeds(in config: ToolboxConfig) -> [ModulePermissionNeed]
    /// Whether `kind` is granted. Default: `PermissionsManager`.
    func isPermissionGranted(_ kind: ModulePermissionNeed.Kind) -> Bool
    /// "Grant Access…" / "Allow…". Default: `PermissionsManager.requestPermission(_:)`.
    func requestPermission(_ kind: ModulePermissionNeed.Kind)
    /// "Open Settings". Default: `PermissionsManager.openPermissionSettings(_:)`.
    func openPermissionSettings(_ kind: ModulePermissionNeed.Kind)
    /// "Reset Permission" (Accessibility and Input Monitoring only). Default: `PermissionsManager`.
    func resetPermission(_ kind: ModulePermissionNeed.Kind)
    /// Drives the banner's "Waiting…" badge. Default: `PermissionsManager`'s awaiting state;
    /// modules with their own request flow return theirs.
    func permissionAwaitingPublisher(_ kind: ModulePermissionNeed.Kind) -> AnyPublisher<Bool, Never>?

    // MARK: Errors (feature pages upgrade, S2)

    /// The module's last runtime error (e.g. an event tap that failed to install), shown
    /// as one neutral line by the module detail container. Default: nil (no errors).
    var lastErrorPublisher: AnyPublisher<String?, Never>? { get }
}

extension ToolboxModule {
    var aboutSummary: String { tagline }
    var featureTips: [String] { [] }
    var supportsMenuBar: Bool { true }
    var supportsEnableToggle: Bool { true }

    var accessibilityReason: String {
        "Required to observe system-wide events for this module."
    }

    func shortcutText(in config: ToolboxConfig) -> String? {
        nil
    }

    func statusText(in config: ToolboxConfig, accessibilityGranted: Bool) -> String {
        if !isEnabled(in: config) { return "Disabled" }
        if !config.general.appEnabled { return "Paused" }
        if requiresAccessibility && !accessibilityGranted { return "Needs Accessibility" }
        return isRunning ? "Active" : "Standby"
    }

    func permissionNeeds(in config: ToolboxConfig) -> [ModulePermissionNeed] {
        defaultPermissionNeeds
    }

    func isPermissionGranted(_ kind: ModulePermissionNeed.Kind) -> Bool {
        PermissionsManager.shared.isGranted(kind)
    }

    func requestPermission(_ kind: ModulePermissionNeed.Kind) {
        PermissionsManager.shared.requestPermission(kind)
    }

    func openPermissionSettings(_ kind: ModulePermissionNeed.Kind) {
        PermissionsManager.shared.openPermissionSettings(kind)
    }

    func resetPermission(_ kind: ModulePermissionNeed.Kind) {
        PermissionsManager.shared.resetPermission(kind)
    }

    func permissionAwaitingPublisher(_ kind: ModulePermissionNeed.Kind) -> AnyPublisher<Bool, Never>? {
        PermissionsManager.shared.awaitingPublisher(kind)
    }

    var lastErrorPublisher: AnyPublisher<String?, Never>? { nil }
}
