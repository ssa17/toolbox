import Foundation

extension SelfTestRunner {
    /// The reorganized Window Snapper settings: deep links land on the right tab, every
    /// hotkey shows up exactly once on the Keyboard tab, and the preset chips track edits.
    static func testWindowSnapperSettingsLayout() {
        // The Keyboard Shortcuts hub's "shortcuts" deep link opens the Keyboard tab.
        expectEqual(
            WindowSnapperSettingsTab.tab(focusing: .shortcuts),
            .keyboard,
            "Shortcuts anchor must open the Keyboard tab"
        )
        expectEqual(
            WindowSnapperSettingsTab.tab(focusing: .floatingPill),
            nil,
            "Anchors Window Snapper doesn't own must not switch tabs"
        )
        expectEqual(
            WindowSnapperSettingsTab.allCases,
            [.general, .topEdgePanel, .zones, .keyboard, .profiles],
            "Tabs must follow the General > methods > Profiles order"
        )

        // Every hotkey action appears in exactly one Keyboard-tab group.
        let grouped = WindowSnapperShortcutGroup.allCases.flatMap(\.actions)
        expectEqual(grouped.count, WindowSnapperHotKeyAction.allCases.count, "Each hotkey action must appear once")
        expectEqual(
            Set(grouped),
            Set(WindowSnapperHotKeyAction.allCases),
            "Keyboard tab groups must cover every hotkey action"
        )

        // Preset chips: each preset matches its own bindings; any edit drops the match.
        for preset in WindowSnapperShortcutPreset.allCases {
            expectEqual(
                WindowSnapperShortcutPreset.matching(preset.hotKeys),
                preset,
                "Preset \(preset.rawValue) must match its own bindings"
            )
        }
        expectEqual(
            WindowSnapperShortcutPreset.matching(ToolboxConfig().windowSnapper.hotKeys),
            .toolboxSafe,
            "Fresh config must show the Toolbox preset as selected"
        )
        var customized = WindowSnapperHotKeys.toolboxSafe
        customized.setShortcut(ShortcutSpec(key: "k", modifiers: [.control, .option]), for: .center)
        expectEqual(
            WindowSnapperShortcutPreset.matching(customized),
            nil,
            "A customized shortcut set must not highlight any preset"
        )

        // General tab's Keyboard card summarizes the bindings in one line.
        let actionCount = WindowSnapperHotKeyAction.allCases.count
        expectEqual(
            WindowSnapperShortcutPreset.statusSummary(for: .toolboxSafe),
            "Toolbox ⌃⌥⌘ keys",
            "Toolbox preset summary"
        )
        expectEqual(
            WindowSnapperShortcutPreset.statusSummary(for: .rectangleStyle),
            "Rectangle ⌃⌥ keys",
            "Rectangle preset summary"
        )
        expectEqual(
            WindowSnapperShortcutPreset.statusSummary(for: .unbound),
            "No shortcuts set",
            "Unbound shortcuts summary"
        )
        var partlyCleared = WindowSnapperHotKeys.toolboxSafe
        partlyCleared.setShortcut(.none, for: .center)
        partlyCleared.setShortcut(.none, for: .nextDisplay)
        expectEqual(
            WindowSnapperShortcutPreset.statusSummary(for: partlyCleared),
            "Custom · \(actionCount - 2) of \(actionCount) set",
            "Customized shortcuts summary counts bound actions"
        )

        // Layout pickers offer every built-in layout; the Top Panel leaves Maximize fixed in the middle.
        expect(
            !DisplayPresetKind.builtInTemplates.contains(.custom),
            "Zones layout picker must not offer the internal custom preset"
        )
        expect(
            !DisplayPresetKind.topEdgeSlotTemplates.contains(.maximized),
            "Top Panel layout picker must not offer Maximize (it is fixed in the middle)"
        )

        // Display connect copy stays one short line.
        for mode in DisplayConnectMode.allCases {
            expect(mode.explanation.count <= 50, "DisplayConnectMode \(mode.rawValue) explanation should stay short: \(mode.explanation)")
            expect(!mode.shortLabel.isEmpty, "DisplayConnectMode \(mode.rawValue) needs a short label")
        }

        // Higher-level Apply-on-Connect toggle state machine: turning on requires picking a profile.
        let sampleProfiles = WorkspaceProfile.defaultTemplates
        let firstProfile = sampleProfiles[0]

        expectEqual(
            AutoApplyOnConnectState.resolve(profiles: [], autoApplyProfileID: nil, awaitingProfilePick: false),
            .unavailable,
            "No profiles must disable the Apply-on-Connect toggle"
        )
        expectEqual(
            AutoApplyOnConnectState.resolve(profiles: [], autoApplyProfileID: firstProfile.id, awaitingProfilePick: true),
            .unavailable,
            "Empty profile list must stay unavailable even if stale ID or awaiting flag is set"
        )
        let offState = AutoApplyOnConnectState.resolve(
            profiles: sampleProfiles,
            autoApplyProfileID: nil,
            awaitingProfilePick: false
        )
        expectEqual(offState, .off, "Nil autoApplyProfileID with toggle off resolves to .off")
        expect(!offState.isToggleOn && !offState.needsProfilePick, ".off must keep toggle off and picker hidden")

        let awaitingState = AutoApplyOnConnectState.resolve(
            profiles: sampleProfiles,
            autoApplyProfileID: nil,
            awaitingProfilePick: true
        )
        expectEqual(awaitingState, .awaitingProfilePick, "Turning toggle on without a chosen profile enters .awaitingProfilePick")
        expect(awaitingState.isToggleOn && awaitingState.needsProfilePick && awaitingState.selectedProfile == nil, "Awaiting state keeps toggle on and prompts user to pick a profile")

        let activeState = AutoApplyOnConnectState.resolve(
            profiles: sampleProfiles,
            autoApplyProfileID: firstProfile.id,
            awaitingProfilePick: false
        )
        expectEqual(activeState, .active(firstProfile), "Valid autoApplyProfileID resolves to .active(profile)")
        expect(activeState.isToggleOn && !activeState.needsProfilePick && activeState.selectedProfile == firstProfile, "Active state reflects selected profile cleanly")

        expectEqual(
            AutoApplyOnConnectState.resolve(profiles: sampleProfiles, autoApplyProfileID: "deleted-id", awaitingProfilePick: false),
            .off,
            "Stale deleted autoApplyProfileID must resolve cleanly to .off"
        )
    }
}
