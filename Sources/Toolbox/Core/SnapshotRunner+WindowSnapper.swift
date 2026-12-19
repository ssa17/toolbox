import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Window Snapper settings page and its tabs.
    static func snapshotWindowSnapperSettings(outURL: URL) {
        let configManager = ConfigManager.shared
        let registry = ModuleRegistry.shared

        let prevWindowSnapper = configManager.config.windowSnapper
        configManager.config.windowSnapper.enabled = true
        DisplayRegistry.shared.refresh(gaps: configManager.config.windowSnapper.gaps)
        if configManager.config.windowSnapper.profiles.isEmpty {
            var templates = WorkspaceProfile.defaultTemplates
            if let mainDisp = DisplayRegistry.shared.mainDisplay() ?? DisplayRegistry.shared.connectedDisplays.first,
               !templates.isEmpty {
                templates[0].displayLayoutOverrides = [
                    DisplayLayoutConfig(
                        display: mainDisp.signature,
                        presetID: DisplayPresetKind.leftMainRightStack.rawValue,
                        division: DisplayPresetKind.leftMainRightStack.defaultDivision
                    )
                ]
            }
            configManager.config.windowSnapper.profiles = templates
        }
        configManager.config.windowSnapper.activeProfileID = configManager.config.windowSnapper.profiles.first?.id

        let navWindowSnapper = NavigationState()
        navWindowSnapper.selection = .module("window_snapper")
        navWindowSnapper.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navWindowSnapper),
            size: NSSize(width: 940, height: 1460),
            to: outURL.appendingPathComponent("module_window_snapper.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navWindowSnapper),
            size: NSSize(width: 820, height: 1580),
            to: outURL.appendingPathComponent("module_window_snapper_minwidth.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navWindowSnapper),
            size: NSSize(width: 420, height: 820),
            to: outURL.appendingPathComponent("module_window_snapper_compact.png")
        )
        registry.windowSnapper.setSequoiaConflictStatusForTesting(snapshotTilingAllOn)
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navWindowSnapper),
            size: NSSize(width: 940, height: 760),
            to: outURL.appendingPathComponent("module_window_snapper_macos_tiling_tip.png")
        )
        saveViewSnapshot(
            ScrollView {
                MacOSTilingTipBanner(module: registry.windowSnapper, showsSettingNames: true)
                    .padding(16)
            },
            size: NSSize(width: 760, height: 220),
            to: outURL.appendingPathComponent("macos_tiling_tip_expanded.png")
        )
        saveViewSnapshot(
            ScrollView {
                MacOSTilingTipBanner(module: registry.windowSnapper, showsSettingNames: true)
                    .padding(16)
            },
            size: NSSize(width: 420, height: 280),
            to: outURL.appendingPathComponent("macos_tiling_tip_expanded_narrow.png")
        )
        registry.windowSnapper.setSequoiaConflictStatusForTesting(nil)
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .topEdgePanel
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1660),
            to: outURL.appendingPathComponent("module_window_snapper_top_panel.png")
        )
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .zones
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1960),
            to: outURL.appendingPathComponent("module_window_snapper_zones.png")
        )
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .profiles
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1120),
            to: outURL.appendingPathComponent("module_window_snapper_profiles.png")
        )
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .profiles,
                    awaitingAutoApplyProfilePick: true
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1180),
            to: outURL.appendingPathComponent("module_window_snapper_profiles_auto_pick.png")
        )
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .general,
                    awaitingAutoApplyProfilePick: true
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1060),
            to: outURL.appendingPathComponent("module_window_snapper_general_auto_pick.png")
        )
        if let firstProfile = configManager.config.windowSnapper.profiles.first {
            var dualProfile = firstProfile
            dualProfile.maxDisplayCount = 2
            dualProfile.ensureVariantsUpToMaxDisplayCount()
            saveViewSnapshot(
                ScrollView {
                    WindowSnapperSettingsView(
                        module: ModuleRegistry.shared.windowSnapper,
                        initialTab: .profiles,
                        initialEditingProfile: dualProfile,
                        initialVariantDisplayCount: 2
                    )
                    .padding(22)
                },
                size: NSSize(width: 940, height: 1180),
                to: outURL.appendingPathComponent("module_window_snapper_profile_editor.png")
            )

            configManager.config.windowSnapper.autoApplyProfileID = firstProfile.id
            saveViewSnapshot(
                ScrollView {
                    WindowSnapperSettingsView(
                        module: ModuleRegistry.shared.windowSnapper,
                        initialTab: .profiles
                    )
                    .padding(22)
                },
                size: NSSize(width: 940, height: 1180),
                to: outURL.appendingPathComponent("module_window_snapper_profiles_auto_active.png")
            )
            configManager.config.windowSnapper.autoApplyProfileID = nil
        }
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .keyboard
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1320),
            to: outURL.appendingPathComponent("module_window_snapper_shortcuts.png")
        )
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .general,
                    showFineTuning: true
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 1500),
            to: outURL.appendingPathComponent("module_window_snapper_fine_tuning.png")
        )
        configManager.config.windowSnapper.keyboardSnappingEnabled = false
        saveViewSnapshot(
            ScrollView {
                WindowSnapperSettingsView(
                    module: ModuleRegistry.shared.windowSnapper,
                    initialTab: .keyboard
                )
                .padding(22)
            },
            size: NSSize(width: 940, height: 520),
            to: outURL.appendingPathComponent("module_window_snapper_keyboard_off.png")
        )
        configManager.config.windowSnapper = prevWindowSnapper
    }
}
