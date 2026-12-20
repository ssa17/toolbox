import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testWindowSwitcherConfigAndMigration() {
        let defaults = ToolboxConfig()
        expect(defaults.schemaVersion == 22, "ToolboxConfig schemaVersion should be 22")
        expect(!defaults.windowSwitcher.enabled, "WindowSwitcher should default to disabled")
        expect(defaults.windowSwitcher.triggerModifier == .option, "Default triggerModifier should be .option")
        expect(defaults.windowSwitcher.triggerKey == "tab", "Default triggerKey should be 'tab'")
        expect(defaults.windowSwitcher.currentAppOnlyShortcut == .none, "Default currentAppOnlyShortcut should be .none")
        expect(defaults.windowSwitcher.layoutStyle == .strip, "Default layoutStyle should be .strip")
        expect(defaults.windowSwitcher.showThumbnails, "Default showThumbnails should be true")
        expect(defaults.windowSwitcher.includeMinimized, "Default includeMinimized should be true")
        expect(defaults.windowSwitcher.includeHiddenApps, "Default includeHiddenApps should be true")
        expect(!defaults.windowSwitcher.activeSpaceOnly, "Default activeSpaceOnly should be false")
        expect(!defaults.windowSwitcher.activeDisplayOnly, "Default activeDisplayOnly should be false")
        expect(defaults.windowSwitcher.enableQuickActions, "Default enableQuickActions should be true")
        expect(defaults.windowSwitcher.excludedBundleIDs.isEmpty, "Default excludedBundleIDs should be empty")

        var custom = ToolboxConfig()
        custom.windowSwitcher.enabled = true
        custom.windowSwitcher.triggerModifier = .control
        custom.windowSwitcher.triggerKey = "`"
        custom.windowSwitcher.currentAppOnlyShortcut = ShortcutSpec(key: "w", modifiers: [.control, .option, .command])
        custom.windowSwitcher.layoutStyle = .list
        custom.windowSwitcher.showThumbnails = false
        custom.windowSwitcher.includeMinimized = false
        custom.windowSwitcher.includeHiddenApps = false
        custom.windowSwitcher.activeSpaceOnly = true
        custom.windowSwitcher.activeDisplayOnly = true
        custom.windowSwitcher.enableQuickActions = false
        custom.windowSwitcher.excludedBundleIDs = ["com.apple.Terminal"]

        if let data = try? JSONEncoder().encode(custom),
           let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(decoded.windowSwitcher == custom.windowSwitcher, "WindowSwitcherConfig Codable round-trip mismatch")
            expect(decoded.schemaVersion == 22, "Encoded WindowSwitcher config must preserve schemaVersion 22")
        } else {
            failures.append("WindowSwitcherConfig Codable encode/decode failed")
        }

        // Legacy v15 JSON without windowSwitcher key migrates cleanly
        let legacyV15 = "{\"schemaVersion\": 15, \"general\": {\"appEnabled\": true}}"
        if let data = legacyV15.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(migrated.schemaVersion == 22, "v15 config should upgrade to schemaVersion 22")
            expect(migrated.windowSwitcher == WindowSwitcherConfig(), "Migrated windowSwitcher should equal defaults")
        } else {
            failures.append("Failed to decode legacy v15 config")
        }

        // Partial JSON with empty triggerKey and legacy "grid" layoutStyle normalizes cleanly
        let partialJSON = """
        {"schemaVersion": 16, "windowSwitcher": {"enabled": true, "triggerKey": "  ", "layoutStyle": "grid"}}
        """
        if let data = partialJSON.data(using: .utf8),
           let decodedPartial = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(decodedPartial.windowSwitcher.enabled, "Partial windowSwitcher.enabled should decode")
            expect(decodedPartial.windowSwitcher.triggerKey == "tab", "Empty triggerKey should normalize to 'tab'")
            expect(decodedPartial.windowSwitcher.layoutStyle == .strip, "Legacy 'grid' layoutStyle should map to '.strip'")
            expect(decodedPartial.windowSwitcher.includeMinimized, "Partial windowSwitcher should fill includeMinimized default")
        } else {
            failures.append("Failed to decode partial WindowSwitcherConfig JSON")
        }
    }
    static func testWindowEnumeratorFilteringAndMRUOrdering() {
        let primaryDisplay = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let secondaryDisplay = CGRect(x: 1512, y: 0, width: 1920, height: 1080)

        let items: [SwitcherWindowItem] = [
            SwitcherWindowItem(
                id: "win-101-1",
                pid: 101,
                windowNumber: 1,
                bundleIdentifier: "com.apple.Safari",
                appName: "Safari",
                title: "Swift Documentation",
                frameAX: CGRect(x: 80, y: 80, width: 900, height: 600),
                isMinimized: false,
                isHiddenApp: false,
                isOnActiveSpace: true,
                zOrderRank: 0
            ),
            SwitcherWindowItem(
                id: "win-102-2",
                pid: 102,
                windowNumber: 2,
                bundleIdentifier: "com.microsoft.VSCode",
                appName: "Visual Studio Code",
                title: "WindowEnumerator.swift — toolbox",
                frameAX: CGRect(x: 1620, y: 120, width: 1100, height: 740),
                isMinimized: false,
                isHiddenApp: false,
                isOnActiveSpace: false,
                zOrderRank: 1
            ),
            SwitcherWindowItem(
                id: "win-103-3",
                pid: 103,
                windowNumber: 3,
                bundleIdentifier: "com.apple.Terminal",
                appName: "Terminal",
                title: "zsh — build",
                frameAX: CGRect(x: 120, y: 120, width: 700, height: 480),
                isMinimized: true,
                isHiddenApp: false,
                isOnActiveSpace: false,
                zOrderRank: Int.max
            ),
            SwitcherWindowItem(
                id: "win-104-4",
                pid: 104,
                windowNumber: 4,
                bundleIdentifier: "com.apple.Notes",
                appName: "Notes",
                title: "Release Checklist",
                frameAX: CGRect(x: 200, y: 160, width: 640, height: 460),
                isMinimized: false,
                isHiddenApp: true,
                isOnActiveSpace: false,
                zOrderRank: Int.max
            ),
            SwitcherWindowItem(
                id: "win-101-5",
                pid: 101,
                windowNumber: 5,
                bundleIdentifier: "com.apple.Safari",
                appName: "Safari",
                title: "GitHub PR #42",
                frameAX: CGRect(x: 100, y: 100, width: 880, height: 600),
                isMinimized: false,
                isHiddenApp: false,
                isOnActiveSpace: true,
                zOrderRank: 2
            )
        ]

        var tracker = WindowMRUTracker()
        tracker.recordWindowActivation(windowID: "win-103-3", pid: 103)
        tracker.recordWindowActivation(windowID: "win-104-4", pid: 104)

        var cfg = WindowSwitcherConfig()
        let defaultSorted = WindowEnumerator.filterAndSort(
            items: items,
            config: cfg,
            mruTracker: tracker,
            activeDisplayBoundsAX: primaryDisplay,
            currentAppOnlyPID: nil,
            query: ""
        )
        expect(
            defaultSorted.map(\.id) == ["win-101-1", "win-102-2", "win-101-5", "win-104-4", "win-103-3"],
            "Default sort should order on-screen z-order first, then off-screen MRU (got \(defaultSorted.map(\.id)))"
        )

        cfg.includeMinimized = false
        let noMin = WindowEnumerator.filterAndSort(
            items: items,
            config: cfg,
            mruTracker: tracker,
            activeDisplayBoundsAX: primaryDisplay,
            currentAppOnlyPID: nil,
            query: ""
        )
        expect(!noMin.contains(where: { $0.isMinimized }), "includeMinimized = false must exclude minimized windows")

        cfg.includeMinimized = true
        cfg.includeHiddenApps = false
        let noHidden = WindowEnumerator.filterAndSort(
            items: items,
            config: cfg,
            mruTracker: tracker,
            activeDisplayBoundsAX: primaryDisplay,
            currentAppOnlyPID: nil,
            query: ""
        )
        expect(!noHidden.contains(where: { $0.isHiddenApp }), "includeHiddenApps = false must exclude hidden app windows")

        cfg.includeHiddenApps = true
        cfg.activeSpaceOnly = true
        let activeSpace = WindowEnumerator.filterAndSort(
            items: items,
            config: cfg,
            mruTracker: tracker,
            activeDisplayBoundsAX: primaryDisplay,
            currentAppOnlyPID: nil,
            query: ""
        )
        expect(activeSpace.map(\.id) == ["win-101-1", "win-101-5"], "activeSpaceOnly must retain only active-space windows")

        cfg.activeSpaceOnly = false
        cfg.activeDisplayOnly = true
        let onSecondary = WindowEnumerator.filterAndSort(
            items: items,
            config: cfg,
            mruTracker: tracker,
            activeDisplayBoundsAX: secondaryDisplay,
            currentAppOnlyPID: nil,
            query: ""
        )
        expect(onSecondary.map(\.id) == ["win-102-2"], "activeDisplayOnly must filter by active display bounds")

        cfg.activeDisplayOnly = false
        cfg.excludedBundleIDs = ["COM.APPLE.NOTES"]
        let excludedFiltered = WindowEnumerator.filterAndSort(
            items: items,
            config: cfg,
            mruTracker: tracker,
            activeDisplayBoundsAX: primaryDisplay,
            currentAppOnlyPID: nil,
            query: ""
        )
        expect(!excludedFiltered.contains(where: { $0.bundleIdentifier == "com.apple.Notes" }), "Excluded bundle IDs must filter case-insensitively")

        cfg.excludedBundleIDs = []
        let currentAppOnly = WindowEnumerator.filterAndSort(
            items: items,
            config: cfg,
            mruTracker: tracker,
            activeDisplayBoundsAX: primaryDisplay,
            currentAppOnlyPID: 101,
            query: ""
        )
        expect(currentAppOnly.map(\.id) == ["win-101-1", "win-101-5"], "currentAppOnlyPID must limit results to that PID")

        let queryFiltered = WindowEnumerator.filterAndSort(
            items: items,
            config: cfg,
            mruTracker: tracker,
            activeDisplayBoundsAX: primaryDisplay,
            currentAppOnlyPID: nil,
            query: "safari swift"
        )
        expect(queryFiltered.map(\.id) == ["win-101-1"], "Multi-token query should match across appName and title")

        let thumbSize = WindowThumbnailProvider.scaledThumbnailSize(for: CGSize(width: 1920, height: 1080))
        expect(
            thumbSize.width <= 320 && thumbSize.height <= 200 && thumbSize.width % 2 == 0 && thumbSize.height % 2 == 0,
            "Scaled thumbnail size must fit within 320x200 with even pixel dimensions (got \(thumbSize))"
        )
    }
    static func testWindowSwitcherSelectionStateMachineAndTapDecisions() {
        let windows = (0..<5).map { idx in
            SwitcherWindowItem(
                id: "win-\(idx)",
                pid: pid_t(200 + idx),
                windowNumber: 100 + idx,
                bundleIdentifier: "com.example.app\(idx)",
                appName: "App \(idx)",
                title: idx == 2 ? "Xcode Project" : "Document \(idx)",
                frameAX: CGRect(x: 0, y: 0, width: 800, height: 600),
                isMinimized: false,
                isHiddenApp: false,
                isOnActiveSpace: true,
                zOrderRank: idx
            )
        }

        // 1. Selection state machine: open selects index 1, forward/backward wrap, grid navigation, filter, cancel/commit
        var state = WindowSwitcherSelectionState()
        state.open(windows: windows, reverse: false, layoutStyle: .list)
        expect(state.isOpen && state.selectedIndex == 1, "Opening switcher with >=2 windows must pre-select index 1")

        state.cycleForward()
        expect(state.selectedIndex == 2, "cycleForward must advance index")
        state.selectedIndex = 4
        state.cycleForward()
        expect(state.selectedIndex == 0, "cycleForward at end must wrap to 0")
        state.cycleBackward()
        expect(state.selectedIndex == 4, "cycleBackward at 0 must wrap to count - 1")

        state.open(windows: windows, reverse: false, layoutStyle: .list)
        state.applyCycleDelta(2)
        expect(state.selectedIndex == 3, "applyCycleDelta(+2) from index 1 must advance to index 3")
        state.applyCycleDelta(-5)
        expect(state.selectedIndex == 3, "applyCycleDelta(-5) across 5 windows must wrap back to index 3")
        state.applyCycleDelta(-4)
        expect(state.selectedIndex == 4, "applyCycleDelta(-4) from index 3 across 5 windows must wrap to index 4")

        state.open(windows: windows, reverse: true, layoutStyle: .strip)
        expect(state.selectedIndex == 4, "Reverse open must pre-select last window")
        state.selectedIndex = 1
        state.navigate(.right)
        expect(state.selectedIndex == 2, "Strip right navigation from index 1 must move to index 2")
        state.navigate(.left)
        expect(state.selectedIndex == 1, "Strip left navigation from index 2 must move back to index 1")

        // Enriched AX merge preserves selected window identity even when new off-screen windows arrive
        var reordered = windows.reversed() as [SwitcherWindowItem]
        reordered.append(
            SwitcherWindowItem(
                id: "win-min",
                pid: 299,
                windowNumber: 199,
                bundleIdentifier: "com.example.min",
                appName: "Minimized App",
                title: "Hidden Doc",
                frameAX: .zero,
                isMinimized: true,
                isHiddenApp: false,
                isOnActiveSpace: false,
                zOrderRank: Int.max
            )
        )
        state.selectedIndex = 2 // win-2
        state.mergeEnrichedWindows(reordered)
        expect(state.selectedWindow?.id == "win-2", "mergeEnrichedWindows must preserve selected window ID")

        state.open(windows: windows, reverse: false, layoutStyle: .strip)
        state.appendFilterCharacter("x")
        state.appendFilterCharacter("c")
        expect(state.isFilterModeActive && state.filteredWindows.map(\.id) == ["win-2"], "Filter query must narrow candidates")
        state.backspaceFilter()
        state.backspaceFilter()
        expect(state.filteredWindows.count == 5, "Clearing filter query via backspace must restore full window list")

        let committed = state.commit()
        expect(committed?.id == "win-2" && !state.isOpen, "commit() must return selected item and close state")

        state.open(windows: [windows[0]], reverse: false, layoutStyle: .list)
        expect(state.selectedIndex == 0, "Single window list must select index 0")
        state.cancel()
        expect(!state.isOpen && state.selectedWindow == nil, "cancel() must reset state cleanly")

        // 2. CGEventTap pure decision matrix
        var tapState = WindowSwitcherTapState(
            triggerModifier: .option,
            triggerKeyCode: UInt16(kVK_Tab),
            enableQuickActions: true,
            isHUDOpen: false,
            isHoldTriggeredSession: false,
            isFilterModeActive: false
        )

        // ⌘ Tab must pass through untouched when triggerModifier == .option
        let cmdTab = WindowSwitcherEventTap.decideKeyDown(
            keyCode: UInt16(kVK_Tab),
            flags: .maskCommand,
            characters: nil,
            isAutoRepeat: false,
            userData: 0,
            state: &tapState
        )
        expect(cmdTab == .passThrough && !tapState.isHUDOpen, "⌘ Tab must pass through when triggerModifier is .option")

        // ⌥ Tab opens HUD synchronously inside tapState
        let optTab = WindowSwitcherEventTap.decideKeyDown(
            keyCode: UInt16(kVK_Tab),
            flags: .maskAlternate,
            characters: nil,
            isAutoRepeat: false,
            userData: 0,
            state: &tapState
        )
        expect(optTab == .openAndCycle(reverse: false) && tapState.isHUDOpen && tapState.isHoldTriggeredSession, "⌥ Tab must open HUD and mark hold session")

        // ⌥ ⇧ Tab cycles backward
        let optShiftTab = WindowSwitcherEventTap.decideKeyDown(
            keyCode: UInt16(kVK_Tab),
            flags: [.maskAlternate, .maskShift],
            characters: nil,
            isAutoRepeat: false,
            userData: 0,
            state: &tapState
        )
        expect(optShiftTab == .cycleBackward, "⌥ ⇧ Tab while open must cycle backward")

        // ⌥ W triggers close quick action while not filtering
        let optW = WindowSwitcherEventTap.decideKeyDown(
            keyCode: UInt16(kVK_ANSI_W),
            flags: .maskAlternate,
            characters: "w",
            isAutoRepeat: false,
            userData: 0,
            state: &tapState
        )
        expect(optW == .quickAction(.close), "⌥ W while HUD open must trigger .close quick action")

        // Releasing ⌥ commits selection
        let releaseOpt = WindowSwitcherEventTap.decideFlagsChanged(
            flags: [],
            userData: 0,
            state: &tapState
        )
        expect(releaseOpt == .commit && !tapState.isHUDOpen, "Releasing trigger modifier must commit and close tapState")

        // Filter mode pins session across modifier release and turns W into filter text
        _ = WindowSwitcherEventTap.decideKeyDown(
            keyCode: UInt16(kVK_Tab),
            flags: .maskAlternate,
            characters: nil,
            isAutoRepeat: false,
            userData: 0,
            state: &tapState
        )
        let slash = WindowSwitcherEventTap.decideKeyDown(
            keyCode: UInt16(kVK_ANSI_Slash),
            flags: .maskAlternate,
            characters: "/",
            isAutoRepeat: false,
            userData: 0,
            state: &tapState
        )
        expect(slash == .enterFilterMode && tapState.isFilterModeActive, "/ must enter pinned filter mode")
        let releaseDuringFilter = WindowSwitcherEventTap.decideFlagsChanged(
            flags: [],
            userData: 0,
            state: &tapState
        )
        expect(releaseDuringFilter == .passThrough && tapState.isHUDOpen, "Modifier release during filter mode must keep HUD open")
        let bareWInFilter = WindowSwitcherEventTap.decideKeyDown(
            keyCode: UInt16(kVK_ANSI_W),
            flags: [],
            characters: "w",
            isAutoRepeat: false,
            userData: 0,
            state: &tapState
        )
        expect(bareWInFilter == .appendFilterChar("w"), "Typing 'w' in filter mode must append character instead of closing window")
        let esc = WindowSwitcherEventTap.decideKeyDown(
            keyCode: UInt16(kVK_Escape),
            flags: [],
            characters: nil,
            isAutoRepeat: false,
            userData: 0,
            state: &tapState
        )
        expect(esc == .cancel && !tapState.isHUDOpen, "Esc must cancel and clear tapState")
    }
    static func testWindowSwitcherModuleLifecycleAndRegistry() {
        let registry = ModuleRegistry.shared
        guard let registered = registry.module(withID: "window_switcher") as? WindowSwitcherModule else {
            failures.append("ModuleRegistry must expose WindowSwitcherModule under id 'window_switcher'")
            return
        }
        expect(registered.category == .windowAndDock, "WindowSwitcher category must be .windowAndDock")
        expect(registered.requiresAccessibility, "WindowSwitcher must require Accessibility")
        expect(registered.supportsMenuBar && registered.supportsEnableToggle, "WindowSwitcher must support menu bar and toggle")

        var cfg = ToolboxConfig()
        expect(!registered.isEnabled(in: cfg), "WindowSwitcher must start disabled in default config")
        expect(registered.statusText(in: cfg, accessibilityGranted: true) == "Disabled", "Disabled status text mismatch")
        expect(registered.shortcutText(in: cfg) == "⌥ ⇥", "Default shortcutText mismatch: \(registered.shortcutText(in: cfg) ?? "nil")")

        registered.setEnabled(true, in: &cfg)
        expect(cfg.windowSwitcher.enabled, "setEnabled(true) must mutate config.windowSwitcher.enabled")
        expect(registered.statusText(in: cfg, accessibilityGranted: false) == "Needs Accessibility", "Missing AX status text mismatch")

        cfg.general.appEnabled = false
        expect(registered.statusText(in: cfg, accessibilityGranted: true) == "Paused", "Master pause status text mismatch")

        // Conflict detection wiring for currentAppOnlyShortcut
        let conflictSpec = ShortcutSpec(key: "k", modifiers: [.control, .option, .command])
        var conflictCfg = ToolboxConfig()
        conflictCfg.windowSwitcher.enabled = true
        conflictCfg.windowSwitcher.currentAppOnlyShortcut = conflictSpec
        expect(
            HotKeyManager.shared.inAppConflictDescription(
                for: conflictSpec,
                excludingSourceID: "clipboard",
                in: conflictCfg
            )?.contains("Window Switcher") == true,
            "HotKeyManager.inAppConflictDescription must detect Window Switcher currentAppOnlyShortcut conflicts"
        )
        HotKeyManager.shared.clearConflictingShortcuts(
            matching: conflictSpec,
            excludingSourceID: "clipboard",
            in: &conflictCfg
        )
        expect(
            conflictCfg.windowSwitcher.currentAppOnlyShortcut.isEmpty,
            "clearConflictingShortcuts must clear colliding Window Switcher shortcut"
        )

        // Lifecycle start / reload / master pause / stop
        let testModule = WindowSwitcherModule()
        var activeCfg = ToolboxConfig()
        activeCfg.general.appEnabled = true
        activeCfg.windowSwitcher.enabled = true
        activeCfg.windowSwitcher.currentAppOnlyShortcut = ShortcutSpec(key: "j", modifiers: [.control, .option, .command])
        testModule.reload(with: activeCfg)
        expect(testModule.isRunning, "WindowSwitcherModule must report isRunning = true when enabled")
        if PermissionsManager.isProcessTrusted() {
            expect(testModule.isTapInstalled, "Event tap must install when Accessibility is granted")
            expect(testModule.runsTapOnBackgroundThreadForTesting, "WindowSwitcherEventTap must run on a dedicated background thread & CFRunLoop")
            expect(HotKeyManager.shared.isRegistered(name: testModule.currentAppHotKeyName), "currentAppOnlyShortcut must register when enabled")
        }

        activeCfg.general.appEnabled = false
        testModule.reload(with: activeCfg)
        expect(
            !testModule.isRunning && !testModule.isTapInstalled && !HotKeyManager.shared.isRegistered(name: testModule.currentAppHotKeyName),
            "Master pause must stop WindowSwitcherModule and uninstall tap + hotkey"
        )

        activeCfg.general.appEnabled = true
        testModule.reload(with: activeCfg)
        expect(testModule.isRunning, "Master resume must restart enabled WindowSwitcherModule")
        testModule.stop()
        expect(
            !testModule.isRunning && !testModule.isTapInstalled && !HotKeyManager.shared.isRegistered(name: testModule.currentAppHotKeyName),
            "stop() must tear down WindowSwitcherModule cleanly"
        )

        // Screen Recording request must remain isolated from ScreenOCRModule
        PermissionsManager.shared.setSimulatedScreenRecordingGranted(nil)
        let prevOCRAwaiting = registry.screenOCR.isAwaitingScreenPermission
        testModule.requestScreenAccess()
        if PermissionsManager.shared.isScreenRecordingGranted {
            expect(
                testModule.screenRecordingGranted && !testModule.isAwaitingScreenPermission,
                "requestScreenAccess should not await when Screen Recording is already granted"
            )
        } else {
            expect(
                testModule.isAwaitingScreenPermission,
                "WindowSwitcherModule.requestScreenAccess must track awaiting state locally"
            )
        }
        expect(
            registry.screenOCR.isAwaitingScreenPermission == prevOCRAwaiting,
            "WindowSwitcherModule.requestScreenAccess must not mutate ScreenOCRModule.isAwaitingScreenPermission"
        )
        testModule.openScreenSettings()
        expect(
            testModule.isAwaitingScreenPermission,
            "WindowSwitcherModule.openScreenSettings must set local isAwaitingScreenPermission"
        )
        expect(
            registry.screenOCR.isAwaitingScreenPermission == prevOCRAwaiting,
            "WindowSwitcherModule.openScreenSettings must not mutate ScreenOCRModule"
        )
        testModule.stop()
        expect(!testModule.isAwaitingScreenPermission, "stop() must cancel pending Screen Recording polling")

        expect(
            ToolboxConfigSection.allCases.contains(.windowSwitcher),
            "ToolboxConfigSection must include .windowSwitcher"
        )
        expect(
            DeveloperEventCategory.allCases.contains(.windowSwitcher),
            "DeveloperEventCategory must include .windowSwitcher"
        )
    }

    // MARK: - Keyboard Shortcuts Hub & Hyper Key Tests
    static func testHyperKeyConfigAndCapsLockRemapperLogic() {
        let defaults = ToolboxConfig()
        expect(defaults.schemaVersion == 22, "ToolboxConfig schemaVersion must be 22")
        expect(!defaults.hyperKey.enabled, "HyperKey must default to disabled")
        expect(defaults.hyperKey.tapThresholdMs == 250, "HyperKey tapThresholdMs must default to 250")

        var custom = ToolboxConfig()
        custom.hyperKey.enabled = true
        custom.hyperKey.tapThresholdMs = 310
        if let data = try? JSONEncoder().encode(custom),
           let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(decoded.hyperKey == custom.hyperKey, "HyperKeyConfig Codable round-trip mismatch")
            expect(decoded.schemaVersion == 22, "Encoded HyperKey config must preserve schemaVersion 22")
        } else {
            failures.append("HyperKeyConfig Codable encode/decode failed")
        }

        let legacyV16 = "{\"schemaVersion\": 16, \"general\": {\"appEnabled\": true}}"
        if let data = legacyV16.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(migrated.schemaVersion == 22, "v16 config must upgrade to schemaVersion 22")
            expect(migrated.hyperKey == HyperKeyConfig(), "Migrated hyperKey should equal defaults")
        } else {
            failures.append("Failed to decode legacy v16 config")
        }

        let partialJSON = """
        {"schemaVersion": 17, "hyperKey": {"enabled": true, "tapThresholdMs": 900}}
        """
        if let data = partialJSON.data(using: .utf8),
           let decodedPartial = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(decodedPartial.hyperKey.enabled, "Partial hyperKey.enabled should decode")
            expect(
                decodedPartial.hyperKey.tapThresholdMs == HyperKeyConfig.maxTapThresholdMs,
                "Out-of-range tapThresholdMs must clamp to \(HyperKeyConfig.maxTapThresholdMs)"
            )
        } else {
            failures.append("Failed to decode partial HyperKeyConfig JSON")
        }

        // CapsLockRemapper pure merge/remove/conflict detection
        let existingUserMap = [
            HIDKeyMappingEntry(src: 0x700000035, dst: 0x700000029), // Grave -> Escape
            HIDKeyMappingEntry(src: CapsLockRemapper.hidCapsLockUsage, dst: 0x7000000E0) // CapsLock -> Control
        ]
        let detected = CapsLockRemapper.detectExternalCapsLockMapping(in: existingUserMap)
        expect(detected?.destinationUsage == 0x7000000E0, "detectExternalCapsLockMapping must detect CapsLock -> Control")

        let merged = CapsLockRemapper.mergingHyperKeyMapping(into: existingUserMap)
        expect(
            merged.contains(HIDKeyMappingEntry(src: 0x700000035, dst: 0x700000029)),
            "mergingHyperKeyMapping must preserve unrelated user key mappings"
        )
        expect(
            merged.contains(HIDKeyMappingEntry(src: CapsLockRemapper.hidCapsLockUsage, dst: CapsLockRemapper.hidF18Usage)),
            "mergingHyperKeyMapping must add CapsLock -> F18"
        )
        expect(
            merged.filter { CapsLockRemapper.isCapsLockUsage($0.src) }.count == 1,
            "mergingHyperKeyMapping must replace prior CapsLock entry without duplicates"
        )

        let restored = CapsLockRemapper.removingHyperKeyMapping(from: merged)
        expect(
            restored == [HIDKeyMappingEntry(src: 0x700000035, dst: 0x700000029)],
            "removingHyperKeyMapping must strip only CapsLock -> F18 and preserve unrelated mappings"
        )

        expect(ToolboxConfigSection.allCases.contains(.hyperKey), "ToolboxConfigSection must include .hyperKey")
        expect(DeveloperEventCategory.allCases.contains(.hyperKey), "DeveloperEventCategory must include .hyperKey")
    }
    static func testHyperKeyStateMachineDirectDispatchAndRollover() {
        let portBinding = ActiveHotKeyBinding(
            name: "port_killer.toggle",
            shortcut: ShortcutSpec(key: "p", modifiers: [.control, .option, .command]),
            keyCode: UInt32(kVK_ANSI_P),
            modifiers: [.control, .option, .command],
            isArmed: true
        )
        let callBindings = HyperKeyCallControlsBindings(
            enabled: true,
            micShortcut: CallControlsConfig.defaultMicShortcut,
            videoShortcut: CallControlsConfig.defaultVideoShortcut
        )

        var machine = HyperKeyStateMachine(tapThresholdMs: 250)

        // 1. Quick tap (< 250 ms) triggers tap action
        let d1 = machine.handleKeyDown(
            keyCode: HyperKeyStateMachine.f18KeyCode,
            flags: [],
            isAutoRepeat: false,
            userData: 0,
            timestampNs: 1_000_000_000,
            registeredHotKeys: [portBinding],
            callControls: callBindings
        )
        expect(d1 == .swallowOnly && machine.isHeld, "F18 down must swallow and mark isHeld")
        let u1 = machine.handleKeyUp(
            keyCode: HyperKeyStateMachine.f18KeyCode,
            flags: [],
            userData: 0,
            timestampNs: 1_120_000_000
        )
        expect(u1 == .toggleCapsLock && !machine.isHeld, "Quick F18 release must trigger the Caps Lock tap")

        // 2. Slow hold (> tapThresholdMs) without chord must NOT toggle Caps Lock
        _ = machine.handleKeyDown(keyCode: HyperKeyStateMachine.f18KeyCode, flags: [], isAutoRepeat: false, userData: 0, timestampNs: 4_000_000_000, registeredHotKeys: [], callControls: callBindings)
        let slowUp = machine.handleKeyUp(keyCode: HyperKeyStateMachine.f18KeyCode, flags: [], userData: 0, timestampNs: 4_400_000_000)
        expect(slowUp == .heldReleasedWithoutChord, "Slow hold release must not trigger tap action")

        // 3. Hold + registered Toolbox key ('P') -> direct dispatch, swallow keyUp, no tap action on F18 release
        _ = machine.handleKeyDown(keyCode: HyperKeyStateMachine.f18KeyCode, flags: [], isAutoRepeat: false, userData: 0, timestampNs: 5_000_000_000, registeredHotKeys: [portBinding], callControls: callBindings)
        let pDown = machine.handleKeyDown(
            keyCode: UInt16(kVK_ANSI_P),
            flags: [],
            isAutoRepeat: false,
            userData: 0,
            timestampNs: 5_050_000_000,
            registeredHotKeys: [portBinding],
            callControls: callBindings
        )
        expect(
            pDown == .dispatchToolboxHotKey(name: "port_killer.toggle", shortcut: portBinding.shortcut),
            "F18 + P must directly dispatch port_killer.toggle"
        )
        expect(
            machine.handleKeyUp(keyCode: UInt16(kVK_ANSI_P), flags: [], userData: 0, timestampNs: 5_080_000_000) == .swallowOnly,
            "Swallowed Toolbox hotkey keyUp must return .swallowOnly"
        )
        expect(
            machine.handleKeyUp(keyCode: HyperKeyStateMachine.f18KeyCode, flags: [], userData: 0, timestampNs: 5_110_000_000) == .swallowOnly,
            "Releasing F18 after chord must NOT toggle Caps Lock even within tapThresholdMs"
        )

        // 4. Hold + Call Controls key (Space) -> direct dispatch to Call Controls Mic
        _ = machine.handleKeyDown(keyCode: HyperKeyStateMachine.f18KeyCode, flags: [], isAutoRepeat: false, userData: 0, timestampNs: 6_000_000_000, registeredHotKeys: [portBinding], callControls: callBindings)
        let mDown = machine.handleKeyDown(
            keyCode: UInt16(kVK_Space),
            flags: [],
            isAutoRepeat: false,
            userData: 0,
            timestampNs: 6_040_000_000,
            registeredHotKeys: [portBinding],
            callControls: callBindings
        )
        expect(
            mDown == .dispatchCallControls(action: .mic, shortcut: CallControlsConfig.defaultMicShortcut),
            "F18 + Space must directly dispatch Call Controls Mic"
        )
        _ = machine.handleKeyUp(keyCode: UInt16(kVK_Space), flags: [], userData: 0, timestampNs: 6_070_000_000)
        _ = machine.handleKeyUp(keyCode: HyperKeyStateMachine.f18KeyCode, flags: [], userData: 0, timestampNs: 6_100_000_000)

        // 5. Unmatched key ('L') + rollover (F18 released BEFORE L keyUp)
        _ = machine.handleKeyDown(keyCode: HyperKeyStateMachine.f18KeyCode, flags: [], isAutoRepeat: false, userData: 0, timestampNs: 7_000_000_000, registeredHotKeys: [portBinding], callControls: callBindings)
        let lDown = machine.handleKeyDown(
            keyCode: UInt16(kVK_ANSI_L),
            flags: [],
            isAutoRepeat: false,
            userData: 0,
            timestampNs: 7_040_000_000,
            registeredHotKeys: [portBinding],
            callControls: callBindings
        )
        if case .synthesizeThirdPartyKeyDown(let kc, let mods, _) = lDown {
            expect(kc == UInt16(kVK_ANSI_L) && mods == [.control, .option, .command], "Unmatched F18+L must synthesize ⌃⌥⌘L")
        } else {
            failures.append("Expected .synthesizeThirdPartyKeyDown for unmatched F18+L")
        }
        // Release F18 first (rollover)
        let f18EarlyUp = machine.handleKeyUp(keyCode: HyperKeyStateMachine.f18KeyCode, flags: [], userData: 0, timestampNs: 7_080_000_000)
        expect(f18EarlyUp == .swallowOnly && !machine.isHeld, "Early F18 release during rollover must swallow without tapping")
        let lUp = machine.handleKeyUp(keyCode: UInt16(kVK_ANSI_L), flags: [], userData: 0, timestampNs: 7_110_000_000)
        if case .synthesizeThirdPartyKeyUp(let kc, _, _) = lUp {
            expect(kc == UInt16(kVK_ANSI_L), "Rollover L keyUp must still emit .synthesizeThirdPartyKeyUp")
        } else {
            failures.append("Expected .synthesizeThirdPartyKeyUp on rollover")
        }

        // 6. Synthetic 0x544C4258 events pass through & resetTransientState clears stuck hold
        let synthDown = machine.handleKeyDown(
            keyCode: HyperKeyStateMachine.f18KeyCode,
            flags: [],
            isAutoRepeat: false,
            userData: HyperKeyStateMachine.syntheticEventTag,
            timestampNs: 8_000_000_000,
            registeredHotKeys: [],
            callControls: callBindings
        )
        expect(synthDown == .passThrough, "Synthetic 0x544C4258 events must passThrough")
        _ = machine.handleKeyDown(keyCode: HyperKeyStateMachine.f18KeyCode, flags: [], isAutoRepeat: false, userData: 0, timestampNs: 9_000_000_000, registeredHotKeys: [], callControls: callBindings)
        let syntheticPasteWhileHeld = machine.handleKeyDown(
            keyCode: UInt16(kVK_ANSI_V),
            flags: .maskCommand,
            isAutoRepeat: false,
            userData: HyperKeyStateMachine.syntheticEventTag,
            timestampNs: 9_020_000_000,
            registeredHotKeys: [],
            callControls: callBindings
        )
        expect(syntheticPasteWhileHeld == .passThrough, "Synthetic ⌘V paste carrying syntheticEventTag must pass through while Caps Lock is held")
        machine.resetTransientState()
        expect(!machine.isHeld, "resetTransientState must clear isHeld (Secure Input safety)")

        // 7. Window Snapper hold-to-preview honors held Hyper Key virtual modifiers
        let hyperHeldFlags = WindowSnapperModule.combinedLiveModifierFlags(
            systemFlags: [],
            hyperKeyFlags: HyperKeyStateMachine.chordFlags
        )
        expect(
            KeyboardPreviewState.modifiersStillHeld([.control, .option, .command], liveFlags: hyperHeldFlags),
            "Holding Caps Lock (Toolbox Chord) must keep Window Snapper preview held open"
        )
        let hyperReleasedFlags = WindowSnapperModule.combinedLiveModifierFlags(systemFlags: [], hyperKeyFlags: [])
        expect(
            !KeyboardPreviewState.modifiersStillHeld([.control, .option, .command], liveFlags: hyperReleasedFlags),
            "Releasing Caps Lock must end Window Snapper modifier hold so it commits"
        )
        let hyperPlusShiftFlags = WindowSnapperModule.combinedLiveModifierFlags(
            systemFlags: .maskShift,
            hyperKeyFlags: HyperKeyStateMachine.chordFlags
        )
        expect(
            KeyboardPreviewState.modifiersStillHeld([.control, .option, .shift, .command], liveFlags: hyperPlusShiftFlags),
            "Holding Caps Lock + Shift must satisfy the Hyper + Shift modifier hold checks"
        )

        // Numpad digits dispatch the same binding as the number row (and vice versa).
        let snapBinding = ActiveHotKeyBinding(
            name: "window_snapper.zone4",
            shortcut: ShortcutSpec(key: "4", modifiers: [.control, .option, .command]),
            keyCode: UInt32(kVK_ANSI_4),
            modifiers: [.control, .option, .command],
            isArmed: true
        )
        var numpadMachine = HyperKeyStateMachine(tapThresholdMs: 250)
        _ = numpadMachine.handleKeyDown(
            keyCode: HyperKeyStateMachine.f18KeyCode, flags: [], isAutoRepeat: false,
            userData: 0, timestampNs: 9_000_000_000, registeredHotKeys: [snapBinding], callControls: callBindings
        )
        let numpad4 = numpadMachine.handleKeyDown(
            keyCode: UInt16(kVK_ANSI_Keypad4), flags: [], isAutoRepeat: false,
            userData: 0, timestampNs: 9_050_000_000, registeredHotKeys: [snapBinding], callControls: callBindings
        )
        expect(
            numpad4 == .dispatchToolboxHotKey(name: "window_snapper.zone4", shortcut: snapBinding.shortcut),
            "Hyper + numpad 4 must dispatch the number-row 4 binding"
        )
        expectEqual(
            ShortcutSpec.mainRowKeyCode(for: UInt32(kVK_ANSI_Keypad4)), UInt32(kVK_ANSI_4),
            "Keypad 4 normalizes to number-row 4"
        )
        expectEqual(
            ShortcutSpec.mainRowKeyCode(for: UInt32(kVK_ANSI_4)), UInt32(kVK_ANSI_4),
            "Number-row 4 is unchanged by normalization"
        )
        expectEqual(
            ShortcutSpec.alternateDigitKeyCode(for: UInt32(kVK_ANSI_4)), UInt32(kVK_ANSI_Keypad4),
            "Number-row 4 alternates to keypad 4 so Carbon can arm both"
        )
        expectEqual(
            ShortcutSpec.alternateDigitKeyCode(for: UInt32(kVK_ANSI_Keypad4)), UInt32(kVK_ANSI_4),
            "Keypad 4 alternates back to number-row 4"
        )
        expect(
            ShortcutSpec.alternateDigitKeyCode(for: UInt32(kVK_ANSI_P)) == nil,
            "Non-digit keys have no alternate"
        )
    }
    static func testHyperKeyModuleLifecycleAndShortcutsNavigation() {
        let registry = ModuleRegistry.shared
        guard let registered = registry.module(withID: "hyper_key") as? HyperKeyModule else {
            failures.append("ModuleRegistry must expose HyperKeyModule under id 'hyper_key'")
            return
        }
        expect(registered.category == .automation, "HyperKey category must be .automation")
        expect(!registered.requiresAccessibility, "HyperKeyModule.requiresAccessibility must be false so Shortcuts Hub stays accessible")
        expect(!registered.supportsMenuBar && registered.supportsEnableToggle, "HyperKeyModule must keep its enable toggle but leave the menu bar (Keyboard Shortcuts hub is its home)")

        let prevSimInput = PermissionsManager.shared.simulatedInputMonitoringGranted
        defer { PermissionsManager.shared.setSimulatedInputMonitoringGranted(prevSimInput) }

        var cfg = ToolboxConfig()
        expect(!registered.isEnabled(in: cfg), "HyperKey must start disabled")
        expect(registered.statusText(in: cfg, accessibilityGranted: true) == "Disabled", "Disabled status text mismatch")
        expect(registered.shortcutText(in: cfg) == nil, "Disabled HyperKey shortcutText must be nil")

        registered.setEnabled(true, in: &cfg)
        expect(cfg.hyperKey.enabled, "setEnabled(true) must mutate config.hyperKey.enabled")
        expect(registered.shortcutText(in: cfg) == "⇪ → ⌃ ⌥ ⌘", "Enabled HyperKey shortcutText mismatch: \(registered.shortcutText(in: cfg) ?? "nil")")

        PermissionsManager.shared.setSimulatedInputMonitoringGranted(false)
        expect(registered.statusText(in: cfg, accessibilityGranted: true) == "Needs Permissions", "Missing Input Monitoring must report 'Needs Permissions'")
        PermissionsManager.shared.setSimulatedInputMonitoringGranted(true)
        expect(registered.statusText(in: cfg, accessibilityGranted: false) == "Needs Permissions", "Missing Accessibility must report 'Needs Permissions'")

        cfg.general.appEnabled = false
        expect(registered.statusText(in: cfg, accessibilityGranted: true) == "Paused", "Paused status text mismatch")

        // Lifecycle reload / pause / stop
        let testModule = HyperKeyModule()
        let prevSimAX = PermissionsManager.shared.simulatedAccessibilityGranted
        PermissionsManager.shared.setSimulatedAccessibilityGranted(true)
        PermissionsManager.shared.setSimulatedInputMonitoringGranted(true)
        defer { PermissionsManager.shared.setSimulatedAccessibilityGranted(prevSimAX) }

        var activeCfg = ToolboxConfig()
        activeCfg.general.appEnabled = true
        activeCfg.hyperKey.enabled = true
        testModule.reload(with: activeCfg)
        expect(testModule.isRunning, "HyperKeyModule must report isRunning = true when enabled with simulated permissions")

        activeCfg.general.appEnabled = false
        testModule.reload(with: activeCfg)
        expect(!testModule.isRunning && !testModule.isTapInstalled && !testModule.isHIDRemapActive, "Master pause must stop HyperKeyModule cleanly")

        testModule.stop()
        expect(!testModule.isRunning, "stop() must leave HyperKeyModule inactive")

        // NavigationState round-trip with SidebarDestination.shortcuts
        let nav = NavigationState()
        nav.navigate(to: .shortcuts)
        expect(nav.selection == .shortcuts && nav.selection.title == "Keyboard Shortcuts", "SidebarDestination.shortcuts navigation mismatch")
        nav.navigate(to: .module("clipboard"))
        expect(nav.goBack() && nav.selection == .shortcuts, "goBack() must return to .shortcuts")
        expect(nav.goForward() && nav.selection == .module("clipboard"), "goForward() must return to .module(\"clipboard\")")

        // Targeted navigation to module keybind anchor
        nav.navigate(toModule: "window_snapper", focusing: .shortcuts)
        expect(nav.selection == .module("window_snapper"), "navigate(toModule:focusing:) must select target module")
        expect(
            nav.pendingModuleFocus?.moduleID == "window_snapper" && nav.pendingModuleFocus?.anchor == .shortcuts,
            "navigate(toModule:focusing:) must set pendingModuleFocus for shortcuts anchor"
        )

        // Targeted navigation to Call Controls floating pill anchor
        nav.navigate(toModule: "call_controls", focusing: .floatingPill)
        expect(nav.selection == .module("call_controls"), "navigate(toModule:focusing:.floatingPill) must select call_controls")
        expect(
            nav.pendingModuleFocus?.moduleID == "call_controls" && nav.pendingModuleFocus?.anchor == .floatingPill,
            "navigate(toModule:focusing:.floatingPill) must set pendingModuleFocus for floatingPill anchor"
        )

        // Targeted navigation to Settings section anchors
        nav.navigate(toSettingsAnchor: SoftwareUpdatesAnchorID)
        expect(nav.selection == .settings, "navigate(toSettingsAnchor:) must select .settings")
        expect(
            nav.pendingSettingsAnchor?.anchorID == SoftwareUpdatesAnchorID,
            "navigate(toSettingsAnchor:) must set pendingSettingsAnchor for SoftwareUpdatesAnchorID"
        )

        nav.navigate(toMenuCustomizer: StatusBarMenuAnchorID)
        expect(nav.selection == .settings, "navigate(toMenuCustomizer:) must keep .settings selected")
        expect(
            nav.pendingSettingsAnchor?.anchorID == StatusBarMenuAnchorID,
            "navigate(toMenuCustomizer:) must set pendingSettingsAnchor for StatusBarMenuAnchorID"
        )

        // Targeted navigation to Shortcuts Hub section anchors
        nav.navigate(toShortcutsAnchor: .hyperKey)
        expect(nav.selection == .shortcuts, "navigate(toShortcutsAnchor:) must select .shortcuts")
        expect(
            nav.pendingShortcutsAnchor?.anchor == .hyperKey,
            "navigate(toShortcutsAnchor:) must set pendingShortcutsAnchor for .hyperKey"
        )

        nav.resetHistoryForTesting()
        expect(
            nav.pendingModuleFocus == nil && nav.pendingSettingsAnchor == nil && nav.pendingShortcutsAnchor == nil,
            "resetHistoryForTesting must clear all pending focus anchors"
        )

        // AnchorHighlightState key builders, immediate flash, and clear on navigation
        let modKey = AnchorHighlightState.moduleKey(moduleID: "port_killer", anchor: .shortcuts)
        let settingsKey = AnchorHighlightState.settingsKey(SoftwareUpdatesAnchorID)
        let shortcutsKey = AnchorHighlightState.shortcutsKey(.hyperKey)
        expect(modKey == "port_killer.\(ModuleFocusAnchor.shortcuts.rawValue)", "AnchorHighlightState.moduleKey format mismatch")
        expect(settingsKey == "settings.\(SoftwareUpdatesAnchorID)", "AnchorHighlightState.settingsKey format mismatch")
        expect(shortcutsKey == "shortcuts.\(ShortcutsHubAnchor.hyperKey.rawValue)", "AnchorHighlightState.shortcutsKey format mismatch")

        let highlightState = AnchorHighlightState.shared
        highlightState.flash(key: modKey, delay: .zero, hold: .seconds(5))
        expect(highlightState.activeKey == modKey, "AnchorHighlightState.flash(delay: .zero) must activate activeKey immediately")
        nav.navigate(to: .module("clipboard"))
        expect(highlightState.activeKey == nil, "NavigationState.navigate must clear AnchorHighlightState.activeKey")
        highlightState.flash(key: settingsKey, delay: .zero, hold: .seconds(5))
        expect(highlightState.activeKey == settingsKey, "AnchorHighlightState.flash(delay: .zero) must activate settingsKey")
        highlightState.clear()
        expect(highlightState.activeKey == nil, "AnchorHighlightState.clear() must reset activeKey to nil")
        nav.resetHistoryForTesting()

        // Input Monitoring awaiting / quit-and-reopen guard under diagnostic mode
        let pm = PermissionsManager.shared
        expect(PermissionsManager.isRunningInDiagnosticMode, "--self-test must run under isRunningInDiagnosticMode")
        if !pm.actualInputMonitoringGranted {
            pm.requestInputMonitoringAccess()
            expect(pm.isAwaitingInputMonitoringGrant, "requestInputMonitoringAccess must mark isAwaitingInputMonitoringGrant")
            expect(pm.shouldAllowSystemQuitAndReopenForInputMonitoring, "Awaiting Input Monitoring must allow Quit & Reopen")
            pm.stopAwaitingInputMonitoringGrantForTesting()
            expect(!pm.isAwaitingInputMonitoringGrant, "stopAwaitingInputMonitoringGrantForTesting must clear awaiting flag")
        }
    }

    // MARK: - Quick Screenshot Tests
}
