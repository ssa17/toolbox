import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testWindowSnapperHotKeysAndLifecycle() {
        // 2. Sequoia native tiling preference parser & flash auto-hide regression check
        let allOnConflict = SnapGeometry.evaluateSequoiaTilingConflict(
            windowManagerDefaults: [
                "EnableTilingByEdgeDrag": true,
                "EnableTopTilingByEdgeDrag": true,
                "EnableTilingOptionAccelerator": true
            ],
            macOSMajorVersion: 15
        )
        expect(
            allOnConflict.hasConflictWithToolboxDrag && allOnConflict.activeSettingLabels.count == 3,
            "All 3 Sequoia tiling options enabled must flag conflict with 3 active labels (got \(allOnConflict.activeSettingLabels.count))"
        )
        let optionOnlyConflict = SnapGeometry.evaluateSequoiaTilingConflict(
            windowManagerDefaults: [
                "EnableTilingByEdgeDrag": false,
                "EnableTopTilingByEdgeDrag": false,
                "EnableTilingOptionAccelerator": true
            ],
            macOSMajorVersion: 15
        )
        expect(
            optionOnlyConflict.hasConflictWithToolboxDrag && optionOnlyConflict.activeSettingLabels.count == 1,
            "Option-key-only Sequoia tiling must still flag conflict with 1 active label"
        )
        let appleDefaultConflict = SnapGeometry.evaluateSequoiaTilingConflict(
            windowManagerDefaults: [:],
            macOSMajorVersion: 15
        )
        expect(
            appleDefaultConflict.hasConflictWithToolboxDrag && appleDefaultConflict.activeSettingLabels.count == 3,
            "Missing keys on macOS 15+ must treat Apple defaults as enabled"
        )
        let allDisabledConflict = SnapGeometry.evaluateSequoiaTilingConflict(
            windowManagerDefaults: [
                "EnableTilingByEdgeDrag": false,
                "EnableTopTilingByEdgeDrag": false,
                "EnableTilingOptionAccelerator": false
            ],
            macOSMajorVersion: 15
        )
        expect(
            !allDisabledConflict.hasConflictWithToolboxDrag && allDisabledConflict.activeSettingLabels.isEmpty,
            "Disabled Sequoia tiling options must NOT flag conflict"
        )
        expect(
            !SnapGeometry.evaluateSequoiaTilingConflict(
                windowManagerDefaults: [
                    "EnableTilingByEdgeDrag": true,
                    "EnableTopTilingByEdgeDrag": true,
                    "EnableTilingOptionAccelerator": true
                ],
                macOSMajorVersion: 14
            ).hasConflictWithToolboxDrag,
            "Pre-Sequoia macOS 14 must NOT flag Sequoia tiling conflict"
        )

        // 3. HotKeyManager conflict detection & one-click resolution across built-in actions, custom zones, and profiles
        let hk = HotKeyManager.shared
        var conflictCfg = ToolboxConfig()
        conflictCfg.windowSnapper.enabled = true
        conflictCfg.clipboard.enabled = true
        conflictCfg.clipboard.shortcut = conflictCfg.windowSnapper.hotKeys.leftHalf
        expect(
            hk.inAppConflictDescription(
                for: conflictCfg.windowSnapper.hotKeys.leftHalf,
                excludingSourceID: WindowSnapperHotKeyAction.leftHalf.sourceID,
                in: conflictCfg
            ) != nil,
            "HotKeyManager must detect collision between Window Snapper Left Half and Clipboard"
        )
        hk.clearConflictingShortcuts(
            matching: conflictCfg.windowSnapper.hotKeys.leftHalf,
            excludingSourceID: WindowSnapperHotKeyAction.leftHalf.sourceID,
            in: &conflictCfg
        )
        expect(conflictCfg.clipboard.shortcut.isEmpty, "clearConflictingShortcuts must clear colliding Clipboard shortcut")
        expect(!conflictCfg.windowSnapper.hotKeys.leftHalf.isEmpty, "clearConflictingShortcuts must preserve excluded Left Half shortcut")

        // 4. ProfileEngine dry-run preview builder (Ready, Will launch, Already placed, Main display fallback)
        let mainSig = DisplaySignature(uuidString: "MAIN-1", localizedName: "Built-in", arrangementIndex: 0)
        let extSig = DisplaySignature(uuidString: "EXT-1", localizedName: "Studio Display", arrangementIndex: 1)
        let mainDisp = ConnectedDisplay(
            displayID: 1,
            signature: mainSig,
            frameAppKit: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrameAppKit: CGRect(x: 0, y: 0, width: 1440, height: 875),
            frameAX: CGRect(x: 0, y: 0, width: 1440, height: 900),
            usableAppKit: CGRect(x: 0, y: 0, width: 1440, height: 875),
            usableAX: CGRect(x: 0, y: 25, width: 1440, height: 875),
            safeAreaInsets: SafeAreaInsets(),
            isMain: true,
            primaryScreenHeight: 900
        )

        let wsCfg = WindowSnapperConfig()
        let leftZone = SnapGeometry.resolveZones(
            layout: nil,
            usableAXRect: mainDisp.usableAX,
            primaryScreenHeight: 900,
            gaps: wsCfg.gaps
        ).first!

        let dummyElement = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        let visibleWins = [
            DiscoveredAXWindow(
                pid: 10,
                windowNumber: 1,
                bundleIdentifier: "com.apple.Safari",
                appName: "Safari",
                title: "Docs",
                frameAX: leftZone.frameInAX,
                isFullscreen: false,
                isMinimized: false,
                elementBox: AXElementBox(dummyElement)
            )
        ]

        let profile = WorkspaceProfile(
            name: "Dry Run Test",
            appRules: [
                ProfileAppRule(bundleIdentifier: "com.apple.Safari", appName: "Safari", targetDisplay: .main, targetZoneID: "cell:0:0"),
                ProfileAppRule(bundleIdentifier: "com.apple.Notes", appName: "Notes", targetDisplay: .main, targetZoneID: "cell:1:0", launchIfNotRunning: true),
                ProfileAppRule(bundleIdentifier: "com.apple.Terminal", appName: "Terminal", targetDisplay: .specific(extSig), targetZoneID: "cell:1:0")
            ],
            disconnectedFallback: .moveToMainDisplay
        )

        let dryRun = ProfileEngine.buildDryRunPreview(
            profile: profile,
            displays: [mainDisp],
            visibleWindows: visibleWins,
            runningBundleIDs: ["com.apple.Safari"],
            config: wsCfg
        )
        let mainItems = dryRun[mainDisp.displayID] ?? []
        expect(mainItems.count == 3, "Dry-run preview should map all 3 rules onto main display (got \(mainItems.count))")
        expect(mainItems.first { $0.appName == "Safari" }?.status == .alreadyPlaced, "Safari already inside target zone must report .alreadyPlaced")
        expect(mainItems.first { $0.appName == "Notes" }?.status == .willLaunch, "Closed Notes with launchIfNotRunning must report .willLaunch")
        expect(mainItems.first { $0.appName == "Terminal" }?.status == .mainDisplayFallback, "Unplugged external monitor rule must report .mainDisplayFallback")

        // 4b. Preview visibility: a window fully covered by a front window is not visible
        let coverEntry = CGWindowLayerZeroEntry(
            windowNumber: 2,
            ownerPID: 11,
            boundsAX: mainDisp.frameAX,
            title: "Covering Window"
        )
        let safariEntry = CGWindowLayerZeroEntry(
            windowNumber: 1,
            ownerPID: 10,
            boundsAX: leftZone.frameInAX,
            title: "Docs"
        )
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let occludedWindows = ProfileEngine.nonOccludedWindows(
            visibleWins,
            displays: [mainDisp],
            layerZeroEntries: [coverEntry, safariEntry],
            ignoredOccluderPID: ownPID
        )
        expect(
            occludedWindows.isEmpty,
            "Preview visibility filter must drop windows fully covered by a front window"
        )
        let occludedDryRun = ProfileEngine.buildDryRunPreview(
            profile: profile,
            displays: [mainDisp],
            visibleWindows: occludedWindows,
            runningBundleIDs: ["com.apple.Safari"],
            config: wsCfg
        )
        expect(
            (occludedDryRun[mainDisp.displayID] ?? []).first { $0.appName == "Safari" }?.status == .ready,
            "Covered Safari window must report .ready instead of .alreadyPlaced"
        )
        let toolboxCoverEntry = CGWindowLayerZeroEntry(
            windowNumber: 3,
            ownerPID: ownPID,
            boundsAX: mainDisp.frameAX,
            title: "Toolbox"
        )
        let toolboxCoveredWindows = ProfileEngine.nonOccludedWindows(
            visibleWins,
            displays: [mainDisp],
            layerZeroEntries: [toolboxCoverEntry, safariEntry],
            ignoredOccluderPID: ownPID
        )
        expect(
            toolboxCoveredWindows.count == 1 && toolboxCoveredWindows.first?.windowNumber == 1,
            "Toolbox own window must not hide a target window in preview"
        )
        let toolboxCoveredDryRun = ProfileEngine.buildDryRunPreview(
            profile: profile,
            displays: [mainDisp],
            visibleWindows: toolboxCoveredWindows,
            runningBundleIDs: ["com.apple.Safari"],
            config: wsCfg
        )
        expect(
            (toolboxCoveredDryRun[mainDisp.displayID] ?? []).first { $0.appName == "Safari" }?.status == .alreadyPlaced,
            "Safari behind Toolbox own window must still report .alreadyPlaced"
        )
        let visibleWindowsOnly = ProfileEngine.nonOccludedWindows(
            visibleWins,
            displays: [mainDisp],
            layerZeroEntries: [safariEntry],
            ignoredOccluderPID: ownPID
        )
        let visibleDryRun = ProfileEngine.buildDryRunPreview(
            profile: profile,
            displays: [mainDisp],
            visibleWindows: visibleWindowsOnly,
            runningBundleIDs: ["com.apple.Safari"],
            config: wsCfg
        )
        expect(
            (visibleDryRun[mainDisp.displayID] ?? []).first { $0.appName == "Safari" }?.status == .alreadyPlaced,
            "Unoccluded Safari window inside target zone must still report .alreadyPlaced"
        )

        expect(
            ProfileEngine.isWindowFramePositionedCorrectly(
                actualFrameAX: leftZone.frameInAX,
                targetFrameAX: leftZone.frameInAX,
                usableAXRect: mainDisp.usableAX
            ),
            "isWindowFramePositionedCorrectly must return true when frame matches target zone"
        )
        expect(
            !ProfileEngine.isWindowFramePositionedCorrectly(
                actualFrameAX: CGRect(x: 100, y: 100, width: 400, height: 300),
                targetFrameAX: leftZone.frameInAX,
                usableAXRect: mainDisp.usableAX
            ),
            "isWindowFramePositionedCorrectly must return false when app window has not filled target zone"
        )
        let minSizeClampTarget = CGRect(x: 1000, y: 25, width: 440, height: 875)
        let minSizeClampedActual = CGRect(x: 840, y: 25, width: 600, height: 875)
        expect(
            ProfileEngine.isWindowFramePositionedCorrectly(
                actualFrameAX: minSizeClampedActual,
                targetFrameAX: minSizeClampTarget,
                minSize: CGSize(width: 600, height: 400),
                usableAXRect: mainDisp.usableAX
            ),
            "isWindowFramePositionedCorrectly must treat min-size clamped frame as positioned"
        )

        let testProfileEngine = ProfileEngine(axController: AXWindowController())
        var toggleTestCfg = WindowSnapperConfig()
        toggleTestCfg.activeProfileID = profile.id
        toggleTestCfg.restorePreviousWorkspaceOnShortcutToggle = true
        expect(
            !testProfileEngine.canRestorePreviousWorkspace(forProfileID: profile.id, config: toggleTestCfg),
            "canRestorePreviousWorkspace must be false when no restore snapshot is stored"
        )
        testProfileEngine.seedRestoreSnapshotForTesting(
            WorkspaceProfileRestoreSnapshot(
                profileID: profile.id,
                profileName: profile.name,
                previousActiveProfileID: nil,
                previousDisplayLayouts: [],
                preProfileWindows: [],
                preProfileElementsByUndoID: [:],
                unminimizedElements: [],
                unhiddenBundleIDs: [],
                newlyLaunchedBundleIDs: [],
                wasToolboxMainWindowVisible: false,
                previouslyFrontmostBundleID: nil
            )
        )
        expect(
            testProfileEngine.canRestorePreviousWorkspace(forProfileID: profile.id, config: toggleTestCfg),
            "canRestorePreviousWorkspace must be true when profile matches activeProfileID and toggle setting is enabled"
        )
        toggleTestCfg.restorePreviousWorkspaceOnShortcutToggle = false
        expect(
            !testProfileEngine.canRestorePreviousWorkspace(forProfileID: profile.id, config: toggleTestCfg)
                && testProfileEngine.hasRestoreSnapshot(forProfileID: profile.id, config: toggleTestCfg),
            "canRestorePreviousWorkspace must respect restorePreviousWorkspaceOnShortcutToggle while hasRestoreSnapshot stays true for explicit Restore button"
        )
        toggleTestCfg.restorePreviousWorkspaceOnShortcutToggle = true
        toggleTestCfg.activeProfileID = "different-profile-id"
        expect(
            !testProfileEngine.canRestorePreviousWorkspace(forProfileID: profile.id, config: toggleTestCfg),
            "canRestorePreviousWorkspace must be false for a different active profile"
        )
        testProfileEngine.seedRestoreSnapshotForTesting(nil)

        expect(
            ProfileEngine.resolvedPreviousActiveProfileID(currentActiveProfileID: "p1", applyingProfileID: "p1") == nil,
            "Re-applying already-active profile must not set previousActiveProfileID to itself"
        )
        expect(
            ProfileEngine.resolvedPreviousActiveProfileID(currentActiveProfileID: "p0", applyingProfileID: "p1") == "p0",
            "Applying a different profile must preserve previousActiveProfileID"
        )
        expect(
            ProfileEngine.resolvedPreviousActiveProfileID(currentActiveProfileID: nil, applyingProfileID: "p1") == nil,
            "Applying a profile with no prior active profile must keep previousActiveProfileID nil"
        )

        func makeUndoItem(id: String, bundleID: String) -> WindowSnapUndoItem {
            WindowSnapUndoItem(
                id: id,
                pid: 100,
                windowNumber: nil,
                bundleIdentifier: bundleID,
                appName: bundleID,
                windowTitle: id,
                initialFrameAX: CGRect(x: 0, y: 0, width: 800, height: 600),
                afterFrameAX: CGRect(x: 0, y: 0, width: 800, height: 600),
                displaySignature: nil,
                zoneName: "Pre-Profile"
            )
        }
        let zItems = [
            makeUndoItem(id: "u1-chrome", bundleID: "com.google.Chrome"),
            makeUndoItem(id: "u2-hidden", bundleID: "com.example.hidden"),
            makeUndoItem(id: "u3-slack", bundleID: "com.tinyspeck.slackmacgap"),
            makeUndoItem(id: "u4-placed", bundleID: "com.jetbrains.intellij"),
            makeUndoItem(id: "u5-below", bundleID: "com.apple.Terminal")
        ]
        let raiseOrder = ProfileEngine.windowUndoIDsToRaiseOnRestore(
            preVisibleUndoIDs: zItems.map(\.id),
            preProfileWindows: zItems,
            placedBundleIDs: ["com.jetbrains.intellij"],
            rehiddenBundleIDs: ["com.example.hidden"]
        )
        expect(
            raiseOrder == ["u3-slack", "u1-chrome"],
            "windowUndoIDsToRaiseOnRestore must return covering windows back-to-front excluding placed/rehidden/lower windows (got \(raiseOrder))"
        )
        let emptyRaise = ProfileEngine.windowUndoIDsToRaiseOnRestore(
            preVisibleUndoIDs: zItems.map(\.id),
            preProfileWindows: zItems,
            placedBundleIDs: ["com.not.visible.before"],
            rehiddenBundleIDs: []
        )
        expect(
            emptyRaise.isEmpty,
            "windowUndoIDsToRaiseOnRestore must return empty when placed app was not previously visible"
        )

        // Full z-order restore including interleaved placed windows
        let interleavedItems = [
            makeUndoItem(id: "z1-placed-top", bundleID: "com.google.Chrome"),
            makeUndoItem(id: "z2-hidden", bundleID: "com.example.hidden"),
            makeUndoItem(id: "z3-slack", bundleID: "com.tinyspeck.slackmacgap"),
            makeUndoItem(id: "z4-placed-low", bundleID: "com.jetbrains.intellij"),
            makeUndoItem(id: "z5-below", bundleID: "com.apple.Terminal")
        ]
        let fullRaiseOrder = ProfileEngine.fullWindowUndoIDsToRaiseOnRestore(
            preVisibleUndoIDs: interleavedItems.map(\.id),
            preProfileWindows: interleavedItems,
            placedBundleIDs: ["com.google.Chrome", "com.jetbrains.intellij"],
            rehiddenBundleIDs: ["com.example.hidden"]
        )
        expect(
            fullRaiseOrder == ["z4-placed-low", "z3-slack", "z1-placed-top"],
            "fullWindowUndoIDsToRaiseOnRestore must preserve interleaved covering + placed order back-to-front while skipping rehidden apps (got \(fullRaiseOrder))"
        )
        let frontmostOnlyRaise = ProfileEngine.fullWindowUndoIDsToRaiseOnRestore(
            preVisibleUndoIDs: interleavedItems.map(\.id),
            preProfileWindows: interleavedItems,
            placedBundleIDs: ["com.google.Chrome"],
            rehiddenBundleIDs: []
        )
        expect(
            frontmostOnlyRaise.isEmpty,
            "fullWindowUndoIDsToRaiseOnRestore must return empty when single placed window was already frontmost"
        )

        // Merged restore snapshot on re-apply
        let origChromeItem = WindowSnapUndoItem(
            id: "orig-chrome",
            pid: 201,
            windowNumber: 901,
            bundleIdentifier: "com.google.Chrome",
            appName: "Google Chrome",
            windowTitle: "Work",
            initialFrameAX: CGRect(x: 40, y: 40, width: 900, height: 700),
            afterFrameAX: CGRect(x: 0, y: 25, width: 720, height: 875),
            displaySignature: mainDisp.signature,
            zoneName: "Pre-Profile"
        )
        let newSlackItem = WindowSnapUndoItem(
            id: "new-slack",
            pid: 202,
            windowNumber: 902,
            bundleIdentifier: "com.tinyspeck.slackmacgap",
            appName: "Slack",
            windowTitle: "General",
            initialFrameAX: CGRect(x: 100, y: 100, width: 800, height: 600),
            afterFrameAX: CGRect(x: 100, y: 100, width: 800, height: 600),
            displaySignature: mainDisp.signature,
            zoneName: "Pre-Profile"
        )
        let duplicateChromeItem = WindowSnapUndoItem(
            id: "dup-chrome",
            pid: 201,
            windowNumber: 901,
            bundleIdentifier: "com.google.Chrome",
            appName: "Google Chrome",
            windowTitle: "Work",
            initialFrameAX: CGRect(x: 0, y: 25, width: 720, height: 875),
            afterFrameAX: CGRect(x: 0, y: 25, width: 720, height: 875),
            displaySignature: mainDisp.signature,
            zoneName: "Pre-Profile"
        )
        let existingSnap = WorkspaceProfileRestoreSnapshot(
            profileID: "p-same",
            profileName: "Same",
            previousActiveProfileID: "p-prev",
            previousDisplayLayouts: [],
            preProfileWindows: [origChromeItem],
            preProfileElementsByUndoID: [:],
            preVisibleWindowUndoIDs: ["orig-chrome"],
            placedBundleIDs: ["com.google.Chrome"],
            unminimizedElements: [],
            unhiddenBundleIDs: ["com.apple.Notes"],
            newlyLaunchedBundleIDs: [],
            wasToolboxMainWindowVisible: false,
            previouslyFrontmostBundleID: "com.apple.Finder"
        )
        let incomingSameSnap = WorkspaceProfileRestoreSnapshot(
            profileID: "p-same",
            profileName: "Same",
            previousActiveProfileID: nil,
            previousDisplayLayouts: [],
            preProfileWindows: [duplicateChromeItem, newSlackItem],
            preProfileElementsByUndoID: [:],
            preVisibleWindowUndoIDs: ["dup-chrome", "new-slack"],
            placedBundleIDs: [],
            unminimizedElements: [],
            unhiddenBundleIDs: ["com.tinyspeck.slackmacgap"],
            newlyLaunchedBundleIDs: [],
            wasToolboxMainWindowVisible: true,
            previouslyFrontmostBundleID: "com.google.Chrome"
        )
        let mergedSame = ProfileEngine.mergedRestoreSnapshot(existing: existingSnap, incoming: incomingSameSnap)
        expect(
            mergedSame.previousActiveProfileID == "p-prev"
                && mergedSame.previouslyFrontmostBundleID == "com.apple.Finder"
                && mergedSame.preProfileWindows.map(\.id) == ["orig-chrome", "new-slack"]
                && mergedSame.preProfileWindows[0].initialFrameAX == origChromeItem.initialFrameAX
                && mergedSame.unhiddenBundleIDs == ["com.apple.Notes", "com.tinyspeck.slackmacgap"],
            "mergedRestoreSnapshot must preserve original frames/metadata and append unseen windows when re-applying the same profile"
        )
        let incomingOtherSnap = WorkspaceProfileRestoreSnapshot(
            profileID: "p-other",
            profileName: "Other",
            previousActiveProfileID: "p-same",
            previousDisplayLayouts: [],
            preProfileWindows: [newSlackItem],
            preProfileElementsByUndoID: [:],
            preVisibleWindowUndoIDs: ["new-slack"],
            placedBundleIDs: [],
            unminimizedElements: [],
            unhiddenBundleIDs: [],
            newlyLaunchedBundleIDs: [],
            wasToolboxMainWindowVisible: false,
            previouslyFrontmostBundleID: "com.tinyspeck.slackmacgap"
        )
        let replacedOther = ProfileEngine.mergedRestoreSnapshot(existing: existingSnap, incoming: incomingOtherSnap)
        expect(
            replacedOther.profileID == "p-other" && replacedOther.preProfileWindows.map(\.id) == ["new-slack"],
            "mergedRestoreSnapshot must replace snapshot when switching to a different profile ID"
        )

        // Restore frame clamping for connected vs disconnected displays
        let connectedFrame = CGRect(x: 120, y: 60, width: 800, height: 600)
        let clampedOnConnected = AXWindowController.clampedRestoreFrame(
            initialFrameAX: connectedFrame,
            displays: [mainDisp]
        )
        expect(
            clampedOnConnected.frameAX == connectedFrame && clampedOnConnected.targetDisplay?.displayID == mainDisp.displayID,
            "clampedRestoreFrame must preserve frame when target display is still connected"
        )
        let offscreenDisconnectedFrame = CGRect(x: -2560, y: 120, width: 1800, height: 1100)
        let clampedFallback = AXWindowController.clampedRestoreFrame(
            initialFrameAX: offscreenDisconnectedFrame,
            displays: [mainDisp]
        )
        expect(
            clampedFallback.targetDisplay?.displayID == mainDisp.displayID
                && mainDisp.usableAX.contains(clampedFallback.frameAX),
            "clampedRestoreFrame must clamp off-screen frame from a disconnected display inside fallback usableAX (got \(clampedFallback.frameAX))"
        )

        let selfPID = ProcessInfo.processInfo.processIdentifier
        let selfBox = AXElementBox(AXUIElementCreateApplication(selfPID))
        let remoteBox = AXElementBox(AXUIElementCreateApplication(selfPID + 50000))
        let taggedSelfBox = AXElementBox(AXUIElementCreateApplication(selfPID + 50000), selfWindowNumber: 42)
        expect(selfBox.isSelfProcess, "AXElementBox targeting own PID must report isSelfProcess=true")
        expect(taggedSelfBox.isSelfProcess, "AXElementBox with selfWindowNumber must report isSelfProcess=true")
        expect(!remoteBox.isSelfProcess, "AXElementBox targeting foreign PID must report isSelfProcess=false")

        final class OffMainResultBox: @unchecked Sendable {
            var value: WindowSnapExecutionResult? = WindowSnapExecutionResult(
                appliedFrameAX: .zero,
                clampedForMinSize: false,
                minSizeReported: nil
            )
        }
        let offMainGuardGroup = DispatchGroup()
        let offMainBox = OffMainResultBox()
        offMainGuardGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            offMainBox.value = AXWindowController.applyFrameSequenceSync(
                to: selfBox.element,
                currentFrameAX: CGRect(x: 0, y: 0, width: 800, height: 600),
                targetFrameAX: mainDisp.usableAX,
                usableAXRect: mainDisp.usableAX
            )
            offMainGuardGroup.leave()
        }
        offMainGuardGroup.wait()
        expect(offMainBox.value == nil, "AXWindowController.applyFrameSequenceSync must refuse self-process AX calls off the main thread")

        // 5. Module lifecycle & clean hotkey cleanup on stop()
        let mod = ModuleRegistry.shared.windowSnapper
        expect(ModuleRegistry.shared.module(withID: "window_snapper") === mod, "ModuleRegistry must resolve window_snapper")
        expect(mod.category == .windowAndDock, "WindowSnapper category must be .windowAndDock")
        expect(mod.requiresAccessibility, "WindowSnapper must require Accessibility")

        var activeCfg = ToolboxConfig()
        activeCfg.windowSnapper.enabled = true
        activeCfg.windowSnapper.drag.enabled = false
        activeCfg.windowSnapper.hotKeys = .unbound
        activeCfg.windowSnapper.hotKeys.maximize = ShortcutSpec(key: "F18", modifiers: [.control, .option, .command])
        mod.reload(with: activeCfg)
        expect(mod.isRunning, "WindowSnapperModule must report isRunning=true when enabled")
        expect(hk.isRegistered(name: WindowSnapperHotKeyAction.maximize.registrationName), "WindowSnapper hotkey must register when active")

        mod.stop()
        expect(!mod.isRunning, "WindowSnapperModule.stop() must clear isRunning")
        expect(!hk.isRegistered(name: WindowSnapperHotKeyAction.maximize.registrationName), "WindowSnapperModule.stop() must unregister all window_snapper.* hotkeys")
        expect(!mod.dragMonitor.isTapInstalled, "WindowSnapperModule.stop() must uninstall drag event tap")

    }
    static func testWindowSnapperTopEdgePanel() {
        let mainSig = DisplaySignature(uuidString: "MAIN-1", localizedName: "Built-in", arrangementIndex: 0)
        let mainDisp = ConnectedDisplay(
            displayID: 1,
            signature: mainSig,
            frameAppKit: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrameAppKit: CGRect(x: 0, y: 0, width: 1440, height: 875),
            frameAX: CGRect(x: 0, y: 0, width: 1440, height: 900),
            usableAppKit: CGRect(x: 0, y: 0, width: 1440, height: 875),
            usableAX: CGRect(x: 0, y: 25, width: 1440, height: 875),
            safeAreaInsets: SafeAreaInsets(),
            isMain: true,
            primaryScreenHeight: 900
        )
        var wsCfg = WindowSnapperConfig()
        let selfPID = ProcessInfo.processInfo.processIdentifier

        // 7. Top Edge Panel slot config, legacy migration, picker hit-testing, app card sizing & glass pane state
        var panelCfg = TopEdgePanelConfig()
        expect(
            panelCfg.slots == [.halves, .asymmetric, .asymmetricRight, .leftMainRightStack, .leftStackRightMain, .quarters],
            "TopEdgePanelConfig defaultSlots must match Left [Side by Side, Focus Left, Focus Right] / Right [Left + 2 Right, 2 Left + Right, 4 Quarters]"
        )
        expect(
            TopEdgePanelConfig.normalizedSlots([.halves, .custom, .halves, .thirds]) == [.halves, nil, nil, .thirds, nil, nil],
            "normalizedSlots must reject .custom, deduplicate duplicates, and pad to 6 slots"
        )
        expect(
            !panelCfg.setSlot(.thirds, at: -1) && !panelCfg.setSlot(.custom, at: 0),
            "setSlot must reject out-of-bounds indices and .custom"
        )
        expect(!panelCfg.setSlot(.quarters, at: 0), "setSlot must prevent duplicate template across slots")
        expect(panelCfg.setSlot(.thirds, at: 0) && panelCfg.slots[0] == .thirds, "setSlot must accept non-duplicate template")
        expect(panelCfg.setSlot(nil, at: 4) && panelCfg.slots[4] == nil, "setSlot(nil) must clear a slot")

        var swapCfg = TopEdgePanelConfig()
        expect(!swapCfg.assignOrSwapSlot(.custom, at: 0) && !swapCfg.assignOrSwapSlot(.halves, at: 9), "assignOrSwapSlot must reject .custom and out-of-bounds index")
        expect(swapCfg.assignOrSwapSlot(.thirds, at: 0) && swapCfg.slots[0] == .thirds, "assignOrSwapSlot must assign unassigned template")
        expect(
            swapCfg.assignOrSwapSlot(.quarters, at: 0)
                && swapCfg.slots[0] == .quarters
                && swapCfg.slots[5] == .thirds,
            "assignOrSwapSlot must swap when selecting a template already assigned to another slot"
        )
        expect(
            swapCfg.swapSlots(0, 5)
                && swapCfg.slots[0] == .thirds
                && swapCfg.slots[5] == .quarters,
            "swapSlots must swap two valid slot indices"
        )
        expect(swapCfg.assignOrSwapSlot(nil, at: 4) && swapCfg.slots[4] == nil, "assignOrSwapSlot(nil) must hide slot")

        let legacyTopDropJSON = """
        {
          "schemaVersion": 11,
          "windowSnapper": {
            "enabled": true,
            "drag": {
              "showTopEdgeDropBar": false,
              "topDropBarTriggerDistancePoints": 44,
              "snapOnTopEdgeMaximize": false
            }
          }
        }
        """
        if let legacyData = legacyTopDropJSON.data(using: .utf8),
           let migratedPanelCfg = try? JSONDecoder().decode(ToolboxConfig.self, from: legacyData) {
            expect(!migratedPanelCfg.windowSnapper.topEdgePanel.enabled, "Legacy drag.showTopEdgeDropBar must migrate to topEdgePanel.enabled")
            expect(migratedPanelCfg.windowSnapper.topEdgePanel.triggerDistancePoints == 44, "Legacy drag.topDropBarTriggerDistancePoints must migrate to topEdgePanel.triggerDistancePoints")
            expect(migratedPanelCfg.windowSnapper.topEdgePanel.slots == TopEdgePanelConfig.defaultSlots, "Legacy config without slots must populate default TopEdgePanelConfig slots")
        } else {
            failures.append("Failed to decode legacy topEdgePanel migration JSON")
        }

        var customPanelRoundTrip = ToolboxConfig()
        customPanelRoundTrip.windowSnapper.topEdgePanel = TopEdgePanelConfig(
            enabled: true,
            triggerDistancePoints: 12,
            slots: [.halves, nil, .thirds, nil, nil, .quarters],
            showAppCards: false,
            showWindowThumbnails: false
        )
        if let encodedPanel = try? JSONEncoder().encode(customPanelRoundTrip),
           let decodedPanel = try? JSONDecoder().decode(ToolboxConfig.self, from: encodedPanel) {
            expect(decodedPanel.windowSnapper.topEdgePanel == customPanelRoundTrip.windowSnapper.topEdgePanel, "TopEdgePanelConfig Codable round-trip mismatch")
        } else {
            failures.append("TopEdgePanelConfig Codable round-trip failed")
        }

        let asymCfg = TopEdgePanelConfig(
            slots: [.halves, .asymmetric, .thirds, .quarters, nil, nil]
        )
        let asymVisible = TopEdgePanelGeometry.visibleSlots(for: asymCfg)
        expect(
            asymVisible.count == 5 && asymVisible[3].kind == .maximize,
            "visibleSlots must omit nil slots and place Maximize at index 3 (got \(asymVisible.count))"
        )
        let symLayout = TopEdgePanelGeometry.pickerLayout(
            for: mainDisp,
            slots: TopEdgePanelGeometry.visibleSlots(for: TopEdgePanelConfig())
        )
        let asymLayout = TopEdgePanelGeometry.pickerLayout(for: mainDisp, slots: asymVisible)
        let maxOnlyLayout = TopEdgePanelGeometry.pickerLayout(
            for: mainDisp,
            slots: TopEdgePanelGeometry.visibleSlots(for: TopEdgePanelConfig(slots: [nil, nil, nil, nil, nil, nil]))
        )
        expect(
            abs((symLayout.maximizeSlot?.frameAX.midX ?? 0) - mainDisp.usableAX.midX) <= 1.0
                && abs((asymLayout.maximizeSlot?.frameAX.midX ?? 0) - mainDisp.usableAX.midX) <= 1.0
                && abs((maxOnlyLayout.maximizeSlot?.frameAX.midX ?? 0) - mainDisp.usableAX.midX) <= 1.0,
            "Maximize slot must stay centered on screen across symmetric, asymmetric, and Maximize-only slot configurations"
        )
        expect(
            TopEdgePanelGeometry.isPointerInTriggerZone(
                pointerAX: CGPoint(x: mainDisp.usableAX.midX, y: 40),
                display: mainDisp,
                layout: symLayout,
                triggerDistancePoints: 24,
                cornerBandPoints: 48
            ) && !TopEdgePanelGeometry.isPointerInTriggerZone(
                pointerAX: CGPoint(x: mainDisp.usableAX.midX, y: 40),
                display: mainDisp,
                layout: symLayout,
                triggerDistancePoints: 12,
                cornerBandPoints: 48
            ) && TopEdgePanelGeometry.isPointerInTriggerZone(
                pointerAX: CGPoint(x: mainDisp.usableAX.midX, y: 26),
                display: mainDisp,
                layout: symLayout,
                triggerDistancePoints: 0,
                cornerBandPoints: 48
            ) && !TopEdgePanelGeometry.isPointerInTriggerZone(
                pointerAX: CGPoint(x: 10, y: 10),
                display: mainDisp,
                layout: symLayout,
                triggerDistancePoints: 24,
                cornerBandPoints: 48
            ),
            "TopEdgePanelGeometry trigger zone must respect triggerDistancePoints and exclude corners"
        )

        // Direct mini-cell hit-testing inside Top Edge Panel picker tiles
        guard let left2RightSlot = symLayout.slots.first(where: { $0.item.kind == .template(.leftMainRightStack) }),
              let quartersSlot = symLayout.slots.first(where: { $0.item.kind == .template(.quarters) }),
              let maximizeSlot = symLayout.maximizeSlot else {
            expect(false, "Default picker layout must contain leftMainRightStack, quarters, and maximize slots")
            return
        }
        expect(
            left2RightSlot.cells.count == 3 && quartersSlot.cells.count == 4 && maximizeSlot.cells.count == 1,
            "Picker slots must expose mini-cells matching each template cell count"
        )
        for cellIdx in 0..<3 {
            let cellRect = left2RightSlot.cells[cellIdx].frameAX
            let hit = TopEdgePanelGeometry.hitTestPickerCell(
                pointerAX: CGPoint(x: cellRect.midX, y: cellRect.midY),
                in: symLayout
            )
            expect(
                hit?.slotKind == .template(.leftMainRightStack) && hit?.cellIndex == cellIdx,
                "hitTestPickerCell must directly hit Left + 2 Right mini-cell \(cellIdx)"
            )
        }
        for cellIdx in 0..<4 {
            let cellRect = quartersSlot.cells[cellIdx].frameAX
            let hit = TopEdgePanelGeometry.hitTestPickerCell(
                pointerAX: CGPoint(x: cellRect.midX, y: cellRect.midY),
                in: symLayout
            )
            expect(
                hit?.slotKind == .template(.quarters) && hit?.cellIndex == cellIdx,
                "hitTestPickerCell must directly hit 4 Quarters mini-cell \(cellIdx)"
            )
        }
        // Gutter forgiveness between mini-cells inside the same template tile
        let gutterPoint = CGPoint(
            x: (quartersSlot.cells[0].frameAX.maxX + quartersSlot.cells[1].frameAX.minX) * 0.5,
            y: quartersSlot.cells[0].frameAX.midY
        )
        let gutterHit = TopEdgePanelGeometry.hitTestPickerCell(pointerAX: gutterPoint, in: symLayout)
        expect(
            gutterHit?.slotKind == .template(.quarters) && gutterHit?.cellIndex != nil,
            "hitTestPickerCell must snap gutter hover inside a template tile to the nearest mini-cell"
        )
        let maxHit = TopEdgePanelGeometry.hitTestPickerCell(
            pointerAX: CGPoint(x: maximizeSlot.frameAX.midX, y: maximizeSlot.frameAX.midY),
            in: symLayout
        )
        expect(
            maxHit?.slotKind == .maximize && maxHit?.cellIndex == 0,
            "hitTestPickerCell must hit Maximize slot center"
        )
        expect(
            TopEdgePanelGeometry.hitTestPickerCell(pointerAX: CGPoint(x: 20, y: 400), in: symLayout) == nil,
            "hitTestPickerCell must return nil outside the picker strip"
        )

        // Occupied split-cell filtering & z-order occlusion checks
        let halvesZones = SnapGeometry.resolveTemplateZones(
            preset: .halves,
            usableAXRect: mainDisp.usableAX,
            primaryScreenHeight: 900,
            gaps: GapConfig()
        )
        let quartersZones = SnapGeometry.resolveTemplateZones(
            preset: .quarters,
            usableAXRect: mainDisp.usableAX,
            primaryScreenHeight: 900,
            gaps: GapConfig(outerMarginPoints: 8, innerGapPoints: 8)
        )
        let leftHalfOccupiedOnly = TopEdgePanelGeometry.unoccupiedRemainingCells(
            allCells: halvesZones,
            snappedCellID: halvesZones[0].id,
            snappedWindowNumber: 300,
            visibleWindowsFrontToBack: [
                VisibleWindowFootprint(windowNumber: 301, ownerPID: 202, boundsAX: halvesZones[1].frameInAX)
            ]
        )
        expect(
            leftHalfOccupiedOnly.unoccupiedCells.isEmpty && leftHalfOccupiedOnly.occupiedWindowNumbers == [301],
            "Attaching right half when another window already occupies right/opposite cell must skip glass panes"
        )
        let backgroundMaxDoesNotSuppress = TopEdgePanelGeometry.unoccupiedRemainingCells(
            allCells: halvesZones,
            snappedCellID: halvesZones[0].id,
            snappedWindowNumber: 300,
            visibleWindowsFrontToBack: [
                VisibleWindowFootprint(windowNumber: 302, ownerPID: 203, boundsAX: mainDisp.usableAX)
            ]
        )
        expect(
            backgroundMaxDoesNotSuppress.unoccupiedCells.count == 1 && backgroundMaxDoesNotSuppress.occupiedWindowNumbers.isEmpty,
            "A maximized background window behind a split must not mark a split cell occupied"
        )
        let occludedBehindFrontMax = TopEdgePanelGeometry.unoccupiedRemainingCells(
            allCells: halvesZones,
            snappedCellID: halvesZones[0].id,
            snappedWindowNumber: 300,
            visibleWindowsFrontToBack: [
                VisibleWindowFootprint(windowNumber: 303, ownerPID: 204, boundsAX: mainDisp.usableAX),
                VisibleWindowFootprint(windowNumber: 304, ownerPID: 205, boundsAX: halvesZones[1].frameInAX)
            ]
        )
        expect(
            occludedBehindFrontMax.unoccupiedCells.count == 1 && occludedBehindFrontMax.occupiedWindowNumbers.isEmpty,
            "A front window covering most of the cell must stop the z-order scan so hidden split windows underneath do not count as occupying"
        )
        let quarterMixOccupancy = TopEdgePanelGeometry.unoccupiedRemainingCells(
            allCells: quartersZones,
            snappedCellID: quartersZones[0].id,
            snappedWindowNumber: 306,
            visibleWindowsFrontToBack: [
                VisibleWindowFootprint(windowNumber: 305, ownerPID: 206, boundsAX: quartersZones[2].frameInAX),
                VisibleWindowFootprint(windowNumber: 306, ownerPID: 201, boundsAX: quartersZones[0].frameInAX)
            ]
        )
        expect(
            quarterMixOccupancy.unoccupiedCells.map(\.id) == [quartersZones[1].id, quartersZones[3].id]
                && quarterMixOccupancy.occupiedWindowNumbers == [305],
            "4 Quarters with cell 0 snapped and cell 2 already occupied must open glass panes only for the 2 unoccupied cells"
        )

        // Multi-window same-app card retention, per-window filtering, footprint sizing & flow layout
        let rawCards: [AppCardCandidate] = [
            AppCardCandidate(pid: selfPID, bundleIdentifier: "app.toolbox.desktop", appName: "Toolbox", windowTitle: "Settings", windowNumber: 100, windowFrameAX: CGRect(x: 0, y: 25, width: 940, height: 660), isMinimized: false, zOrderRank: 0),
            AppCardCandidate(pid: 201, bundleIdentifier: "com.apple.Safari", appName: "Safari", windowTitle: "Snapped Tab", windowNumber: 101, windowFrameAX: CGRect(x: 0, y: 25, width: 720, height: 875), isMinimized: false, zOrderRank: 1),
            AppCardCandidate(pid: 201, bundleIdentifier: "com.apple.Safari", appName: "Safari", windowTitle: "Reference Docs", windowNumber: 102, windowFrameAX: CGRect(x: 100, y: 60, width: 1280, height: 800), isMinimized: false, zOrderRank: 2),
            AppCardCandidate(pid: 201, bundleIdentifier: "com.apple.Safari", appName: "Safari", windowTitle: "Reference Docs", windowNumber: 102, windowFrameAX: CGRect(x: 100, y: 60, width: 1280, height: 800), isMinimized: false, zOrderRank: 3),
            AppCardCandidate(pid: 204, bundleIdentifier: "com.apple.Notes", appName: "Notes", windowTitle: "Scratchpad", windowNumber: 104, windowFrameAX: CGRect(x: 200, y: 120, width: 820, height: 540), isMinimized: false, zOrderRank: 4),
            AppCardCandidate(pid: 205, bundleIdentifier: "com.apple.Calculator", appName: "Calculator", windowTitle: "Basic", windowNumber: 105, windowFrameAX: CGRect(x: 40, y: 200, width: 320, height: 240), isMinimized: false, zOrderRank: 5)
        ]
        let dedupedCards = AppCardLayoutEngine.dedupeAndFilterCandidates(
            rawCards,
            excludingPIDs: [selfPID],
            excludingWindowNumbers: [101]
        )
        expect(
            dedupedCards.map(\.windowNumber) == [102, 104, 105],
            "dedupeAndFilterCandidates must keep sibling Safari window 102 when window 101 is snapped, drop Toolbox & exact duplicate window 102, and sort descending by footprint"
        )
        let cardItems = AppCardLayoutEngine.cardSizes(for: dedupedCards, in: CGSize(width: 680, height: 420))
        expect(cardItems.count == 3, "cardSizes must emit one item per deduped window candidate")
        expect(
            cardItems[0].area > cardItems[1].area && cardItems[1].area > cardItems[2].area,
            "App card sizes must scale monotonically with window footprint (got \(cardItems.map { "\(Int($0.size.width))x\(Int($0.size.height))" }))"
        )
        let narrowRows = AppCardLayoutEngine.layoutRows(for: dedupedCards, in: CGSize(width: 280, height: 320), spacing: 12)
        expect(!narrowRows.isEmpty, "layoutRows must emit rows for narrow panes")
        for row in narrowRows {
            let rowW = row.items.reduce(CGFloat(0)) { $0 + $1.size.width } + CGFloat(max(0, row.items.count - 1)) * 12
            expect(rowW <= 280.1 && row.items.allSatisfy { $0.size.width >= 96 && $0.size.height >= 70 }, "Narrow pane card row must stay readable and within pane width")
        }

        // Glass pane state machine (per-window placement + sibling window retention)
        let maxGlass = GlassPaneSessionState.begin(
            remainingZones: [],
            snappedWindowNumber: 101,
            snappedCandidateID: rawCards[1].id,
            selfPID: selfPID,
            initialCandidates: rawCards
        )
        expect(!maxGlass.isActive, "Maximize snap with 0 remaining zones must not activate glass panes")

        let twoPaneGlass = GlassPaneSessionState.begin(
            remainingZones: [quartersZones[1]],
            snappedWindowNumber: 101,
            snappedCandidateID: rawCards[1].id,
            selfPID: selfPID,
            initialCandidates: rawCards
        )
        expect(
            twoPaneGlass.isActive
                && twoPaneGlass.activePaneID == quartersZones[1].id
                && twoPaneGlass.candidates.contains(where: { $0.windowNumber == 102 }),
            "Single remaining pane must activate automatically and still offer sibling windows of the snapped app"
        )

        var multiGlass = GlassPaneSessionState.begin(
            remainingZones: Array(quartersZones.dropFirst()),
            snappedWindowNumber: 101,
            snappedCandidateID: rawCards[1].id,
            occupiedWindowNumbers: [105],
            selfPID: selfPID,
            initialCandidates: rawCards
        )
        expect(
            multiGlass.panes.count == 3
                && multiGlass.activePaneID == nil
                && multiGlass.candidates.map(\.windowNumber) == [102, 104],
            "Multiple remaining panes must start with no active pane and exclude already-occupied window numbers"
        )
        let safariSecondCandidate = multiGlass.candidates[0]
        multiGlass.activatePane(id: quartersZones[2].id)
        expect(multiGlass.activePaneID == quartersZones[2].id, "activatePane must activate the clicked pane only")
        multiGlass.completePlacement(paneID: quartersZones[2].id, placedCandidate: safariSecondCandidate)
        expect(
            multiGlass.panes.count == 2
                && multiGlass.activePaneID == nil
                && !multiGlass.candidates.contains(where: { $0.windowNumber == 102 }),
            "Completing placement in a 3-pane session must leave 2 inactive panes and remove only the placed window"
        )
        let notesCandidate = multiGlass.candidates[0]
        multiGlass.activatePane(id: quartersZones[1].id)
        multiGlass.completePlacement(paneID: quartersZones[1].id, placedCandidate: notesCandidate)
        expect(
            multiGlass.panes.count == 1 && multiGlass.activePaneID == quartersZones[3].id,
            "When 1 pane remains after placement, that sole remaining pane should activate"
        )
        multiGlass.completePlacement(paneID: quartersZones[3].id, placedCandidate: notesCandidate)
        expect(!multiGlass.isActive, "Completing placement in the last pane must end the glass pane session")

        // Trigger-area flash geometry & overlay auto-hide verification
        let triggerRect24 = TopEdgePanelGeometry.triggerZoneRectAX(
            for: mainDisp,
            layout: symLayout,
            triggerDistancePoints: 24,
            cornerBandPoints: 48
        )
        let triggerRect0 = TopEdgePanelGeometry.triggerZoneRectAX(
            for: mainDisp,
            layout: symLayout,
            triggerDistancePoints: 0,
            cornerBandPoints: 48
        )
        expect(
            abs(triggerRect24.minY - mainDisp.usableAX.minY) <= 0.1
                && abs(triggerRect24.height - 24) <= 0.1
                && abs(triggerRect0.height - 4) <= 0.1
                && triggerRect24.width >= 96,
            "TopEdgePanelGeometry.triggerZoneRectAX must anchor directly below the menu bar and clamp 0 pt to a 4 pt hairline"
        )

        let edgeRects20 = SnapGeometry.edgePullFlashRectsAX(
            usableAX: mainDisp.usableAX,
            edgeProximityPoints: 20,
            cornerBandPoints: 48
        )
        let edgeRects0 = SnapGeometry.edgePullFlashRectsAX(
            usableAX: mainDisp.usableAX,
            edgeProximityPoints: 0,
            cornerBandPoints: 48
        )
        expect(
            edgeRects20.count == 3
                && abs(edgeRects20[0].width - 20) <= 0.1
                && abs(edgeRects20[1].maxX - mainDisp.usableAX.maxX) <= 0.1
                && abs(edgeRects20[2].height - 20) <= 0.1
                && abs(edgeRects0[0].width - 4) <= 0.1
                && !edgeRects20[0].intersects(edgeRects20[2])
                && !edgeRects20[1].intersects(edgeRects20[2])
                && !edgeRects20[0].intersects(edgeRects20[1]),
            "SnapGeometry.edgePullFlashRectsAX must emit non-overlapping Left, Right, and Top strips with hairline floor at 0 pt"
        )

        let cornerRects64 = SnapGeometry.cornerBandFlashRectsAX(usableAX: mainDisp.usableAX, cornerBandPoints: 64)
        expect(
            cornerRects64.count == 4
                && cornerRects64.allSatisfy { abs($0.width - 64) <= 0.1 && abs($0.height - 64) <= 0.1 }
                && abs(cornerRects64[0].minX - mainDisp.usableAX.minX) <= 0.1
                && abs(cornerRects64[3].maxX - mainDisp.usableAX.maxX) <= 0.1
                && abs(cornerRects64[3].maxY - mainDisp.usableAX.maxY) <= 0.1,
            "SnapGeometry.cornerBandFlashRectsAX must emit four 64x64 corner squares inside usableAX"
        )

        ZoneOverlayController.shared.hideAllPreviews()
        ZoneOverlayController.shared.flashTriggerZones(
            on: [mainDisp],
            regionsProvider: { _ in
                (
                    regions: [
                        TriggerFlashRegion(
                            id: "top-edge-test",
                            frameAX: triggerRect24,
                            isZeroHairline: false,
                            cornerRadius: 8
                        )
                    ],
                    bannerAnchorAX: CGPoint(x: triggerRect24.midX, y: triggerRect24.maxY + 20)
                )
            },
            bannerText: "Top-Edge Trigger · 24 pt",
            style: OverlayStyleConfig(),
            holdDuration: 0.02,
            fadeDuration: 0.04
        )
        expect(
            ZoneOverlayController.shared.anyPassivePanelIsVisibleForTesting(),
            "flashTriggerZones must show passive overlay panel immediately"
        )
        RunLoop.main.run(until: Date().addingTimeInterval(0.20))
        expect(
            !ZoneOverlayController.shared.anyPassivePanelIsVisibleForTesting(),
            "flashTriggerZones must auto-hide overlay panel after hold and fade expire"
        )
        ZoneOverlayController.shared.hideAllPreviews()

        let flushStyleZones = SnapGeometry.stylePreviewZonesAX(
            usableAXRect: mainDisp.usableAX,
            primaryScreenHeight: 900,
            gaps: GapConfig(outerMarginPoints: 0, innerGapPoints: 0)
        )
        let spaciousStyleZones = SnapGeometry.stylePreviewZonesAX(
            usableAXRect: mainDisp.usableAX,
            primaryScreenHeight: 900,
            gaps: GapConfig(outerMarginPoints: 16, innerGapPoints: 16)
        )
        expect(
            flushStyleZones.count == 2
                && abs(flushStyleZones[0].frameInAX.minX - mainDisp.usableAX.minX) <= 1.0
                && abs(flushStyleZones[0].frameInAX.minY - mainDisp.usableAX.minY) <= 1.0
                && abs(flushStyleZones[1].frameInAX.minX - flushStyleZones[0].frameInAX.maxX) <= 1.0
                && abs(flushStyleZones[1].frameInAX.maxX - mainDisp.usableAX.maxX) <= 1.0
                && abs(flushStyleZones[1].frameInAX.maxY - mainDisp.usableAX.maxY) <= 1.0,
            "SnapGeometry.stylePreviewZonesAX with 0 pt gaps must emit two flush zones touching all outer edges with 0 pt inner gap"
        )
        expect(
            spaciousStyleZones.count == 2
                && abs(spaciousStyleZones[0].frameInAX.minX - (mainDisp.usableAX.minX + 16)) <= 1.0
                && abs(spaciousStyleZones[0].frameInAX.minY - (mainDisp.usableAX.minY + 16)) <= 1.0
                && abs((spaciousStyleZones[1].frameInAX.minX - spaciousStyleZones[0].frameInAX.maxX) - 16) <= 1.0
                && abs(spaciousStyleZones[1].frameInAX.maxX - (mainDisp.usableAX.maxX - 16)) <= 1.0
                && abs(spaciousStyleZones[1].frameInAX.maxY - (mainDisp.usableAX.maxY - 16)) <= 1.0,
            "SnapGeometry.stylePreviewZonesAX with 16 pt gaps must inset all 4 outer edges by 16 pt and maintain an exact 16 pt inner gap"
        )

        ZoneOverlayController.shared.flashZoneStylePreview(
            on: [mainDisp],
            zonesProvider: { _ in spaciousStyleZones },
            bannerText: "Tile Spacing · Spacious (16 pt)",
            style: OverlayStyleConfig(borderWidthPoints: 4.0),
            showZoneLabels: true,
            holdDuration: 0.02,
            fadeDuration: 0.04
        )
        expect(
            ZoneOverlayController.shared.anyPassivePanelIsVisibleForTesting(),
            "flashZoneStylePreview with zone labels must show passive overlay panel immediately"
        )
        RunLoop.main.run(until: Date().addingTimeInterval(0.20))
        expect(
            !ZoneOverlayController.shared.anyPassivePanelIsVisibleForTesting(),
            "flashZoneStylePreview must auto-hide overlay panel after hold and fade expire"
        )
        ZoneOverlayController.shared.hideAllPreviews()

        expect(
            ZoneOnScreenEditorView.zoneMetricsLabel(
                normalizedRect: NormalizedRect(x: 0, y: 0, width: 1.0, height: 1.0),
                widthPoints: 1264,
                heightPoints: 720
            ) == "1264 × 720"
                && ZoneOnScreenEditorView.zoneMetricsLabel(
                    normalizedRect: NormalizedRect(x: 0, y: 0, width: 0.65, height: 1.0),
                    widthPoints: 816,
                    heightPoints: 720
                ) == "65% · 816 × 720"
                && ZoneOnScreenEditorView.zoneMetricsLabel(
                    normalizedRect: NormalizedRect(x: 0, y: 0, width: 1.0, height: 0.50),
                    widthPoints: 1264,
                    heightPoints: 356
                ) == "50% · 1264 × 356"
                && ZoneOnScreenEditorView.zoneMetricsLabel(
                    normalizedRect: NormalizedRect(x: 0, y: 0, width: 0.35, height: 0.40),
                    widthPoints: 440,
                    heightPoints: 285
                ) == "35% × 40% · 440 × 285",
            "ZoneOnScreenEditorView.zoneMetricsLabel must format full, column, row, and quadrant zone dimensions accurately"
        )

        let compactCenter = SnapGeometry.resolveUniversalOrBuiltInZone(
            id: "universal:center",
            usableAXRect: mainDisp.usableAX,
            primaryScreenHeight: 900,
            gaps: GapConfig(outerMarginPoints: 8, innerGapPoints: 8),
            layoutOverride: nil,
            centerWidthFraction: 0.60,
            centerHeightFraction: 0.72
        )
        let largeCenter = SnapGeometry.resolveUniversalOrBuiltInZone(
            id: "universal:center",
            usableAXRect: mainDisp.usableAX,
            primaryScreenHeight: 900,
            gaps: GapConfig(outerMarginPoints: 8, innerGapPoints: 8),
            layoutOverride: nil,
            centerWidthFraction: 0.82,
            centerHeightFraction: 0.88
        )
        expect(
            compactCenter != nil
                && largeCenter != nil
                && abs((compactCenter?.frameInAX.width ?? 0) - mainDisp.usableAX.width * 0.60) <= 2.0
                && abs((compactCenter?.frameInAX.height ?? 0) - mainDisp.usableAX.height * 0.72) <= 2.0
                && abs((compactCenter?.frameInAX.midX ?? 0) - mainDisp.usableAX.midX) <= 2.0
                && abs((compactCenter?.frameInAX.midY ?? 0) - mainDisp.usableAX.midY) <= 2.0
                && abs((largeCenter?.frameInAX.width ?? 0) - mainDisp.usableAX.width * 0.82) <= 2.0
                && abs((largeCenter?.frameInAX.height ?? 0) - mainDisp.usableAX.height * 0.88) <= 2.0
                && (largeCenter?.frameInAX.width ?? 0) > (compactCenter?.frameInAX.width ?? 0),
            "Universal center resolution must match Compact (60x72%) and Large (82x88%) centered fractions"
        )

        // TopEdgeTriggerWidth Codable + trigger rect width ordering + descriptive preset labels
        var widthRoundTrip = ToolboxConfig()
        widthRoundTrip.windowSnapper.topEdgePanel.triggerWidth = .wide
        if let encodedW = try? JSONEncoder().encode(widthRoundTrip),
           let decodedW = try? JSONDecoder().decode(ToolboxConfig.self, from: encodedW) {
            expect(
                decodedW.windowSnapper.topEdgePanel.triggerWidth == .wide,
                "TopEdgeTriggerWidth must round-trip through JSON Codable"
            )
        } else {
            failures.append("TopEdgeTriggerWidth Codable round-trip failed")
        }
        if let legacyNoWidthData = legacyTopDropJSON.data(using: .utf8),
           let decodedNoWidth = try? JSONDecoder().decode(ToolboxConfig.self, from: legacyNoWidthData) {
            expect(
                decodedNoWidth.windowSnapper.topEdgePanel.triggerWidth == .matchPanel,
                "Missing triggerWidth in JSON must default to .matchPanel"
            )
        }

        let compactRect = TopEdgePanelGeometry.triggerZoneRectAX(
            for: mainDisp,
            layout: symLayout,
            triggerDistancePoints: 24,
            cornerBandPoints: 48,
            triggerWidth: .compact
        )
        let matchRect = TopEdgePanelGeometry.triggerZoneRectAX(
            for: mainDisp,
            layout: symLayout,
            triggerDistancePoints: 24,
            cornerBandPoints: 48,
            triggerWidth: .matchPanel
        )
        let wideRect = TopEdgePanelGeometry.triggerZoneRectAX(
            for: mainDisp,
            layout: symLayout,
            triggerDistancePoints: 24,
            cornerBandPoints: 48,
            triggerWidth: .wide
        )
        expect(
            compactRect.width < matchRect.width
                && matchRect.width < wideRect.width
                && compactRect.minX >= mainDisp.usableAX.minX + 48 - 0.1
                && wideRect.maxX <= mainDisp.usableAX.maxX - 48 + 0.1,
            "TopEdgeTriggerWidth must order compact < matchPanel < wide while staying clear of corner bands"
        )

        expect(
            TopEdgePanelConfig.triggerDistanceLabel(for: 0) == "Edge Only"
                && TopEdgePanelConfig.triggerDistanceLabel(for: 12) == "Close"
                && TopEdgePanelConfig.triggerDistanceLabel(for: 24) == "Medium"
                && TopEdgePanelConfig.triggerDistanceLabel(for: 44) == "Generous"
                && DragSnapConfig.edgeProximityLabel(for: 0) == "Touch Edge"
                && DragSnapConfig.edgeProximityLabel(for: 8) == "Tight"
                && DragSnapConfig.edgeProximityLabel(for: 12) == "Medium"
                && DragSnapConfig.edgeProximityLabel(for: 20) == "Wide"
                && DragSnapConfig.cornerBandLabel(for: 32) == "Small"
                && DragSnapConfig.cornerBandLabel(for: 48) == "Medium"
                && DragSnapConfig.cornerBandLabel(for: 64) == "Large"
                && DragSnapConfig.cornerBandLabel(for: 80) == "Extra Large"
                && GapConfig.spacingPresetLabel(for: 0) == "Flush"
                && GapConfig.spacingPresetLabel(for: 4) == "Tight"
                && GapConfig.spacingPresetLabel(for: 8) == "Cozy"
                && GapConfig.spacingPresetLabel(for: 12) == "Relaxed"
                && GapConfig.spacingPresetLabel(for: 16) == "Spacious"
                && OverlayStyleConfig.borderThicknessLabel(for: 1.0) == "Thin"
                && OverlayStyleConfig.borderThicknessLabel(for: 2.0) == "Medium"
                && OverlayStyleConfig.borderThicknessLabel(for: 4.0) == "Thick"
                && OverlayStyleConfig.borderThicknessLabel(for: 7.0) == "Bold",
            "Descriptive spacing, border thickness, and trigger preset labels must map cleanly across all tiers"
        )

        wsCfg.enabled = false
        _ = wsCfg
    }
}
