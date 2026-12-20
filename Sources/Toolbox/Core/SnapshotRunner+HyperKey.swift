import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Hyper Key section on the Keyboard Shortcuts hub. `navShortcuts` is the hub's
    /// navigation state from `snapshotShortcutsHub`. Besides the two hub images, renders the
    /// section alone in each state: on, off, permissions missing, external Caps Lock remap,
    /// "Not working?" open, and a narrow window.
    static func snapshotHyperKey(outURL: URL, navShortcuts: NavigationState) {
        let configManager = ConfigManager.shared
        let permissions = PermissionsManager.shared

        let prevHyperKey = configManager.config.hyperKey
        let prevSimAXHyper = permissions.simulatedAccessibilityGranted
        let prevSimInputHyper = permissions.simulatedInputMonitoringGranted
        permissions.setSimulatedAccessibilityGranted(true)
        permissions.setSimulatedInputMonitoringGranted(true)
        configManager.config.hyperKey.enabled = true
        configManager.config.hyperKey.tapThresholdMs = HyperKeyConfig.defaultTapThresholdMs
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 940, height: 1400),
            to: outURL.appendingPathComponent("shortcuts_hub_hyperkey_expanded.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navShortcuts),
            size: NSSize(width: 980, height: 960),
            to: outURL.appendingPathComponent("shortcuts_hub_readme.png")
        )

        // Section alone: on with permissions granted.
        saveFullHeightSnapshot(
            CapsLockHyperKeySectionView(),
            file: "hyperkey_section",
            outURL: outURL
        )

        // "Not working?" open, with a custom tap speed so the Custom field shows.
        configManager.config.hyperKey.tapThresholdMs = 300
        saveFullHeightSnapshot(
            CapsLockHyperKeySectionView(showTroubleshooting: true),
            file: "hyperkey_section_troubleshooting",
            outURL: outURL
        )
        saveFullHeightSnapshot(
            CapsLockHyperKeySectionView(showTroubleshooting: true),
            file: "hyperkey_section_narrow",
            outURL: outURL,
            width: 520
        )
        configManager.config.hyperKey.tapThresholdMs = HyperKeyConfig.defaultTapThresholdMs

        // Something else remaps Caps Lock (text as the remapper writes it).
        let conflict = CapsLockRemapper.detectExternalCapsLockMapping(in: [
            HIDKeyMappingEntry(src: CapsLockRemapper.hidCapsLockUsage, dst: 0x7000000E0)
        ])
        saveFullHeightSnapshot(
            CapsLockHyperKeySectionView(previewExternalWarning: conflict?.description ?? "Caps Lock is remapped."),
            file: "hyperkey_section_external_remap",
            outURL: outURL
        )

        // Permissions missing: the shared banner inside the section.
        permissions.setSimulatedAccessibilityGranted(false)
        permissions.setSimulatedInputMonitoringGranted(false)
        saveFullHeightSnapshot(
            CapsLockHyperKeySectionView(),
            file: "hyperkey_section_permissions",
            outURL: outURL
        )
        saveFullHeightSnapshot(
            CapsLockHyperKeySectionView(showTroubleshooting: true),
            file: "hyperkey_section_permissions_narrow",
            outURL: outURL,
            width: 520
        )
        permissions.setSimulatedAccessibilityGranted(true)
        permissions.setSimulatedInputMonitoringGranted(true)

        // Off: switch and tap speed only.
        configManager.config.hyperKey.enabled = false
        saveFullHeightSnapshot(
            CapsLockHyperKeySectionView(),
            file: "hyperkey_section_off",
            outURL: outURL
        )

        configManager.config.hyperKey = prevHyperKey
        permissions.setSimulatedAccessibilityGranted(prevSimAXHyper)
        permissions.setSimulatedInputMonitoringGranted(prevSimInputHyper)
    }
}
