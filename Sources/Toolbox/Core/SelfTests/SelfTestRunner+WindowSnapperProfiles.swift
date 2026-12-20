import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testWindowSnapperConfigAndProfiles() {
        // 1. Config defaults, migration from schema 10 -> 11, and lenient partial decode
        let defaultCfg = ToolboxConfig()
        expect(defaultCfg.schemaVersion == 22, "ToolboxConfig schemaVersion must be 22")
        expect(!defaultCfg.windowSnapper.enabled, "WindowSnapper should default to disabled")
        expect(
            defaultCfg.windowSnapper.gaps.outerMarginPoints == 0 && defaultCfg.windowSnapper.gaps.innerGapPoints == 0,
            "Default WindowSnapper Tile Spacing must be 0 pt flush"
        )
        expect(defaultCfg.windowSnapper.hotKeys == .toolboxSafe, "Default WindowSnapper hotkeys must use conflict-free Toolbox Safe (Ctrl+Opt+Cmd)")

        let legacyV10 = "{\"schemaVersion\": 10, \"general\": {\"appEnabled\": true}}"
        if let data = legacyV10.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(migrated.schemaVersion == 22, "v10 config must upgrade to schemaVersion 22")
            expect(!migrated.windowSnapper.enabled, "Migrated windowSnapper.enabled must default to false")
            expect(
                migrated.windowSnapper.gaps.outerMarginPoints == 0 && migrated.windowSnapper.gaps.innerGapPoints == 0,
                "Migrated outerMarginPoints and innerGapPoints must default to 0"
            )
        } else {
            failures.append("Failed to decode legacy v10 config")
        }

        if let neutralData = "{\"useAccentTint\": false}".data(using: .utf8),
           let neutralStyle = try? JSONDecoder().decode(OverlayStyleConfig.self, from: neutralData),
           let indigoData = "{\"useAccentTint\": true}".data(using: .utf8),
           let indigoStyle = try? JSONDecoder().decode(OverlayStyleConfig.self, from: indigoData),
           let tealData = "{\"tintColor\": \"teal\", \"useAccentTint\": true}".data(using: .utf8),
           let tealStyle = try? JSONDecoder().decode(OverlayStyleConfig.self, from: tealData) {
            expect(neutralStyle.tintColor == .neutral, "Legacy useAccentTint=false must decode to .neutral")
            expect(indigoStyle.tintColor == .indigo, "Legacy useAccentTint=true must decode to .indigo")
            expect(tealStyle.tintColor == .teal, "Explicit tintColor=teal must decode to .teal")
        } else {
            failures.append("Failed to decode OverlayStyleConfig legacy/tintColor variants")
        }
        expect(
            OverlayStyleConfig(fillOpacity: 0.0).fillOpacity == 0.0,
            "OverlayStyleConfig must preserve 0% outline-only fill opacity"
        )
        expect(
            OverlayStyleConfig(borderWidthPoints: 1.0).borderWidthPoints == 1.0
                && OverlayStyleConfig(borderWidthPoints: 7.0).borderWidthPoints == 7.0
                && OverlayStyleConfig(borderWidthPoints: 12.0).borderWidthPoints == 8.0,
            "OverlayStyleConfig must preserve Thin (1 pt) through Bold (7 pt) border widths and clamp at 8 pt"
        )
        expect(
            WindowAnimationSpeed.off.snapDuration == 0
                && WindowAnimationSpeed.snappy.snapDuration <= 0.12
                && WindowAnimationSpeed.smooth.snapDuration >= 0.20
                && WindowAnimationSpeed.gentle.snapDuration >= 0.40
                && WindowAnimationSpeed.snappy.snapDuration < WindowAnimationSpeed.smooth.snapDuration
                && WindowAnimationSpeed.smooth.snapDuration < WindowAnimationSpeed.gentle.snapDuration,
            "WindowAnimationSpeed durations must have a clear spread from off to gentle"
        )
        expect(
            defaultCfg.windowSnapper.animateWindowTransitions && defaultCfg.windowSnapper.windowAnimationSpeed == .smooth,
            "WindowSnapperConfig must default windowAnimationSpeed to .smooth"
        )
        if let offData = "{\"animateWindowTransitions\": false}".data(using: .utf8),
           let offCfg = try? JSONDecoder().decode(WindowSnapperConfig.self, from: offData),
           let snappyData = "{\"windowAnimationSpeed\": \"snappy\"}".data(using: .utf8),
           let snappyCfg = try? JSONDecoder().decode(WindowSnapperConfig.self, from: snappyData) {
            expect(offCfg.windowAnimationSpeed == .off && !offCfg.animateWindowTransitions, "Legacy animateWindowTransitions=false must decode to .off")
            expect(snappyCfg.windowAnimationSpeed == .snappy && snappyCfg.animateWindowTransitions, "Explicit windowAnimationSpeed=snappy must decode cleanly")
        } else {
            failures.append("Failed to decode WindowAnimationSpeed legacy/explicit variants")
        }

        let legacyKeyJSON = """
        {
          "schemaVersion": 11,
          "general": {
            "menuBarModuleOrder": ["window_snapping", "clipboard"],
            "menuBarHiddenModules": ["window_snapping"]
          },
          "windowSnapping": {
            "enabled": true,
            "gaps": { "outerMarginPoints": 14 }
          }
        }
        """
        if let data = legacyKeyJSON.data(using: .utf8),
           let decodedLegacy = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(decodedLegacy.windowSnapper.enabled, "Legacy windowSnapping key must migrate to windowSnapper.enabled")
            expect(decodedLegacy.windowSnapper.gaps.outerMarginPoints == 14, "Legacy windowSnapping.gaps must migrate to windowSnapper.gaps")
            expect(decodedLegacy.general.menuBarModuleOrder.first == "window_snapper", "Legacy menuBarModuleOrder must migrate window_snapping -> window_snapper")
            expect(decodedLegacy.general.menuBarHiddenModules == ["window_snapper"], "Legacy menuBarHiddenModules must migrate window_snapping -> window_snapper")
        } else {
            failures.append("Failed to decode legacy windowSnapping JSON config")
        }

        var roundTripCfg = ToolboxConfig()
        roundTripCfg.windowSnapper.enabled = true
        roundTripCfg.windowSnapper.windowAnimationSpeed = .gentle
        roundTripCfg.windowSnapper.gaps.outerMarginPoints = 12
        roundTripCfg.windowSnapper.overlayStyle.fillOpacity = 0.0
        roundTripCfg.windowSnapper.overlayStyle.borderWidthPoints = 3.0
        roundTripCfg.windowSnapper.hotKeys = .rectangleStyle
        roundTripCfg.windowSnapper.profiles = WorkspaceProfile.defaultTemplates
        roundTripCfg.windowSnapper.restorePreviousWorkspaceOnShortcutToggle = false
        roundTripCfg.windowSnapper.displayConnectMode = .alwaysExtend
        roundTripCfg.windowSnapper.autoApplyProfileID = "template-coding-split"
        roundTripCfg.windowSnapper.swapExternalDisplays = true
        var multiVariantProfile = WorkspaceProfile(
            id: "multi-var-prof",
            name: "Multi-Screen Profile",
            maxDisplayCount: 3,
            displayVariants: [
                ProfileDisplayVariant(
                    displayCount: 1,
                    slotLayouts: [ProfileDisplaySlotLayout(role: .main, presetID: DisplayPresetKind.halves.rawValue)],
                    appRules: [ProfileAppRule(bundleIdentifier: "com.apple.Terminal", appName: "Terminal", targetDisplay: .main, targetZoneID: "cell:0:0")]
                ),
                ProfileDisplayVariant(
                    displayCount: 2,
                    slotLayouts: [
                        ProfileDisplaySlotLayout(role: .main, presetID: DisplayPresetKind.maximized.rawValue),
                        ProfileDisplaySlotLayout(role: .external1, presetID: DisplayPresetKind.halves.rawValue)
                    ],
                    appRules: [
                        ProfileAppRule(bundleIdentifier: "com.apple.Terminal", appName: "Terminal", targetDisplay: .main, targetZoneID: "cell:0:0"),
                        ProfileAppRule(bundleIdentifier: "com.apple.Safari", appName: "Safari", targetDisplay: .externalSlot(0), targetZoneID: "cell:1:0")
                    ]
                ),
                ProfileDisplayVariant(
                    displayCount: 3,
                    slotLayouts: [
                        ProfileDisplaySlotLayout(role: .main, presetID: DisplayPresetKind.maximized.rawValue),
                        ProfileDisplaySlotLayout(role: .external1, presetID: DisplayPresetKind.halves.rawValue),
                        ProfileDisplaySlotLayout(role: .external2, presetID: DisplayPresetKind.thirds.rawValue)
                    ],
                    appRules: [
                        ProfileAppRule(bundleIdentifier: "com.apple.Terminal", appName: "Terminal", targetDisplay: .main, targetZoneID: "cell:0:0"),
                        ProfileAppRule(bundleIdentifier: "com.apple.Safari", appName: "Safari", targetDisplay: .externalSlot(0), targetZoneID: "cell:0:0"),
                        ProfileAppRule(bundleIdentifier: "com.apple.Notes", appName: "Notes", targetDisplay: .externalSlot(1), targetZoneID: "cell:2:0")
                    ]
                )
            ]
        )
        multiVariantProfile.ensureVariantsUpToMaxDisplayCount()
        roundTripCfg.windowSnapper.profiles.append(multiVariantProfile)

        expect(
            ToolboxConfig().windowSnapper.restorePreviousWorkspaceOnShortcutToggle,
            "WindowSnapperConfig.restorePreviousWorkspaceOnShortcutToggle must default to true"
        )
        expect(
            ToolboxConfig().windowSnapper.displayConnectMode == .systemDefault
                && ToolboxConfig().windowSnapper.autoApplyProfileID == nil
                && !ToolboxConfig().windowSnapper.swapExternalDisplays,
            "WindowSnapperConfig display connect defaults must be systemDefault, nil autoApplyProfileID, and swapExternalDisplays=false"
        )
        if let encoded = try? JSONEncoder().encode(roundTripCfg),
           let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: encoded) {
            expect(decoded.windowSnapper == roundTripCfg.windowSnapper, "WindowSnapperConfig Codable round-trip mismatch")
            expect(
                !decoded.windowSnapper.restorePreviousWorkspaceOnShortcutToggle,
                "restorePreviousWorkspaceOnShortcutToggle=false must round-trip cleanly"
            )
            expect(
                decoded.windowSnapper.displayConnectMode == .alwaysExtend
                    && decoded.windowSnapper.autoApplyProfileID == "template-coding-split"
                    && decoded.windowSnapper.swapExternalDisplays,
                "DisplayConnectMode, autoApplyProfileID, and swapExternalDisplays must round-trip cleanly"
            )
        } else {
            failures.append("WindowSnapperConfig Codable round-trip failed")
        }

        // Multi-display variant resolution & logical display role mapping tests
        expect(
            multiVariantProfile.resolvedVariant(forDisplayCount: 1)?.displayCount == 1
                && multiVariantProfile.resolvedVariant(forDisplayCount: 2)?.displayCount == 2
                && multiVariantProfile.resolvedVariant(forDisplayCount: 3)?.displayCount == 3
                && multiVariantProfile.resolvedVariant(forDisplayCount: 4)?.displayCount == 3,
            "resolvedVariant(forDisplayCount:) must resolve 1, 2, 3 and clamp 4->3"
        )
        let legacyProfile = WorkspaceProfile.defaultTemplates[0]
        expect(
            legacyProfile.resolvedVariant(forDisplayCount: 2) == nil
                && legacyProfile.effectiveAppRules(forDisplayCount: 2) == legacyProfile.appRules,
            "Legacy profile without displayVariants must fall back to appRules"
        )

        let makeFakeDisplay: (CGDirectDisplayID, String, Bool, CGFloat) -> ConnectedDisplay = { id, name, isMain, xOrigin in
            ConnectedDisplay(
                displayID: id,
                signature: DisplaySignature(localizedName: name, arrangementIndex: Int(id)),
                frameAppKit: CGRect(x: xOrigin, y: 0, width: 1920, height: 1080),
                visibleFrameAppKit: CGRect(x: xOrigin, y: 0, width: 1920, height: 1055),
                frameAX: CGRect(x: xOrigin, y: 0, width: 1920, height: 1080),
                usableAppKit: CGRect(x: xOrigin, y: 0, width: 1920, height: 1055),
                usableAX: CGRect(x: xOrigin, y: 25, width: 1920, height: 1055),
                safeAreaInsets: SafeAreaInsets(),
                isMain: isMain,
                primaryScreenHeight: 1080
            )
        }
        let dMain = makeFakeDisplay(1, "Built-in", true, 0)
        let dExtA = makeFakeDisplay(2, "Ext A", false, 1920)
        let dExtB = makeFakeDisplay(3, "Ext B", false, 3840)

        let rolesDefault = DisplayRegistry.assignLogicalRoles(for: [dMain, dExtA, dExtB], swapExternalDisplays: false)
        expect(
            rolesDefault[.main]?.displayID == 1
                && rolesDefault[.external1]?.displayID == 2
                && rolesDefault[.external2]?.displayID == 3,
            "assignLogicalRoles(swap: false) must map Main=1, Ext1=2, Ext2=3"
        )
        let rolesSwapped = DisplayRegistry.assignLogicalRoles(for: [dMain, dExtA, dExtB], swapExternalDisplays: true)
        expect(
            rolesSwapped[.main]?.displayID == 1
                && rolesSwapped[.external1]?.displayID == 3
                && rolesSwapped[.external2]?.displayID == 2,
            "assignLogicalRoles(swap: true) must swap External 1 and External 2"
        )

        let resolvedExt1Default = ProfileEngine.resolveTargetDisplay(
            for: .externalSlot(0),
            fallback: .moveToMainDisplay,
            displays: [dMain, dExtA, dExtB],
            swapExternalDisplays: false
        )
        let resolvedExt1Swapped = ProfileEngine.resolveTargetDisplay(
            for: .externalSlot(0),
            fallback: .moveToMainDisplay,
            displays: [dMain, dExtA, dExtB],
            swapExternalDisplays: true
        )
        let resolvedExtFallback = ProfileEngine.resolveTargetDisplay(
            for: .externalSlot(0),
            fallback: .moveToMainDisplay,
            displays: [dMain],
            swapExternalDisplays: false
        )
        expect(
            resolvedExt1Default?.display.displayID == 2
                && resolvedExt1Default?.usedFallback == false
                && resolvedExt1Swapped?.display.displayID == 3
                && resolvedExtFallback?.display.displayID == 1
                && resolvedExtFallback?.usedFallback == true,
            "resolveTargetDisplay must route .externalSlot(0) with swap and fallback to main when disconnected"
        )

        var previewCfg = WindowSnapperConfig()
        let preview1 = ProfileEngine.buildDryRunPreview(
            profile: multiVariantProfile,
            displays: [dMain],
            visibleWindows: [],
            runningBundleIDs: [],
            config: previewCfg
        )
        let preview3 = ProfileEngine.buildDryRunPreview(
            profile: multiVariantProfile,
            displays: [dMain, dExtA, dExtB],
            visibleWindows: [],
            runningBundleIDs: [],
            config: previewCfg
        )
        previewCfg.swapExternalDisplays = true
        let preview3Swapped = ProfileEngine.buildDryRunPreview(
            profile: multiVariantProfile,
            displays: [dMain, dExtA, dExtB],
            visibleWindows: [],
            runningBundleIDs: [],
            config: previewCfg
        )
        expect(
            preview1[1]?.count == 1
                && preview3[1]?.first?.bundleIdentifier == "com.apple.Terminal"
                && preview3[2]?.first?.bundleIdentifier == "com.apple.Safari"
                && preview3[3]?.first?.bundleIdentifier == "com.apple.Notes"
                && preview3Swapped[3]?.first?.bundleIdentifier == "com.apple.Safari"
                && preview3Swapped[2]?.first?.bundleIdentifier == "com.apple.Notes",
            "buildDryRunPreview must select 1- vs 3-display variant and respect swapExternalDisplays"
        )

        let dupRules = [
            ProfileAppRule(bundleIdentifier: "com.google.antigravity", appName: "Antigravity", targetDisplay: .main, targetZoneID: "cell:0:0"),
            ProfileAppRule(bundleIdentifier: "com.microsoft.VSCode", appName: "Code", targetDisplay: .main, targetZoneID: "cell:0:0"),
            ProfileAppRule(bundleIdentifier: "com.apple.Safari", appName: "Safari", targetDisplay: .externalSlot(0), targetZoneID: "cell:0:0")
        ]
        let deduped = ProfileDisplayVariant.deduplicatedRules(dupRules)
        expect(
            deduped.count == 2
                && deduped[0].bundleIdentifier == "com.google.antigravity"
                && deduped[1].bundleIdentifier == "com.apple.Safari",
            "deduplicatedRules must keep first rule per (role, zoneID) and preserve distinct roles"
        )

        var legacyTwoDisplayProfile = WorkspaceProfile(
            name: "Legacy 2-Display",
            appRules: [
                ProfileAppRule(bundleIdentifier: "com.google.antigravity", appName: "Antigravity", targetDisplay: .main, targetZoneID: "cell:0:0"),
                ProfileAppRule(bundleIdentifier: "com.apple.Safari", appName: "Safari", targetDisplay: .anyExternal, targetZoneID: "cell:0:0")
            ]
        )
        legacyTwoDisplayProfile.ensureVariantsUpToMaxDisplayCount()
        expect(
            legacyTwoDisplayProfile.maxDisplayCount == 2
                && legacyTwoDisplayProfile.effectiveAppRules(forDisplayCount: 1).count == 1
                && legacyTwoDisplayProfile.effectiveAppRules(forDisplayCount: 1).first?.bundleIdentifier == "com.google.antigravity"
                && legacyTwoDisplayProfile.effectiveAppRules(forDisplayCount: 2).count == 2,
            "ensureVariantsUpToMaxDisplayCount must keep .main rules in Variant 1 and move external rules to Variant 2"
        )

        let usable = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let leftHalf = CGRect(x: 0, y: 25, width: 720, height: 875)
        let rightHalf = CGRect(x: 720, y: 25, width: 720, height: 875)
        let slideInLeft = SnapGeometry.slideInStartFrame(for: leftHalf, inside: usable)
        let slideInRight = SnapGeometry.slideInStartFrame(for: rightHalf, inside: usable)
        let slideInMax = SnapGeometry.slideInStartFrame(for: usable, inside: usable)
        let slideOutLeft = SnapGeometry.slideOutTargetFrame(for: leftHalf, inside: usable)
        let slideOutRight = SnapGeometry.slideOutTargetFrame(for: rightHalf, inside: usable)
        expect(
            slideInLeft.minX < leftHalf.minX
                && slideInRight.minX > rightHalf.minX
                && slideInMax.minY > usable.minY
                && slideOutLeft.minX < leftHalf.minX
                && slideOutRight.minX > rightHalf.minX,
            "slideInStartFrame and slideOutTargetFrame must offset left/right/maximized frames in expected directions"
        )

        HUDToast.shared.showLoading(
            title: "Display Detected",
            subtitle: "Loading Work…",
            tone: .accent(.indigo)
        )
        expect(
            HUDToast.shared.panelForTesting?.isVisible == true,
            "HUDToast.showLoading must present the floating HUD panel"
        )
        let twoLineSize = HUDToast.measuredSize(
            title: "Work",
            subtitle: "2 Displays · 3 windows placed",
            symbol: "checkmark.circle.fill",
            style: .glass
        )
        expect(
            twoLineSize.height >= 50,
            "HUDToast with subtitle must size taller than single-line pill"
        )
        HUDToast.shared.dismiss()
        expect(
            HUDToast.shared.panelForTesting?.isVisible != true,
            "HUDToast.dismiss must hide the loading HUD panel"
        )

        expect(
            !DisplayRegistry.shouldAnnounceReconfigurationBegan(
                flags: .beginConfigurationFlag,
                isScreenLocked: false,
                isDisplayAsleep: false,
                inUnlockSettleWindow: false
            ).announce
                && !DisplayRegistry.shouldAnnounceReconfigurationBegan(
                    flags: .setModeFlag,
                    isScreenLocked: false,
                    isDisplayAsleep: false,
                    inUnlockSettleWindow: false
                ).announce
                && !DisplayRegistry.shouldAnnounceReconfigurationBegan(
                    flags: .desktopShapeChangedFlag,
                    isScreenLocked: false,
                    isDisplayAsleep: false,
                    inUnlockSettleWindow: false
                ).announce
                && !DisplayRegistry.shouldAnnounceReconfigurationBegan(
                    flags: .addFlag,
                    isScreenLocked: true,
                    isDisplayAsleep: false,
                    inUnlockSettleWindow: false
                ).announce
                && !DisplayRegistry.shouldAnnounceReconfigurationBegan(
                    flags: .removeFlag,
                    isScreenLocked: false,
                    isDisplayAsleep: true,
                    inUnlockSettleWindow: false
                ).announce
                && !DisplayRegistry.shouldAnnounceReconfigurationBegan(
                    flags: .addFlag,
                    isScreenLocked: false,
                    isDisplayAsleep: false,
                    inUnlockSettleWindow: true
                ).announce,
            "DisplayRegistry must not announce display reconfiguration during beginConfiguration, non-topology changes, lock, sleep, or unlock settle window"
        )

        let addDecision = DisplayRegistry.shouldAnnounceReconfigurationBegan(
            flags: .addFlag,
            isScreenLocked: false,
            isDisplayAsleep: false,
            inUnlockSettleWindow: false
        )
        let removeDecision = DisplayRegistry.shouldAnnounceReconfigurationBegan(
            flags: .removeFlag,
            isScreenLocked: false,
            isDisplayAsleep: false,
            inUnlockSettleWindow: false
        )
        expect(
            addDecision.announce && !addDecision.isRemoved
                && removeDecision.announce && removeDecision.isRemoved,
            "DisplayRegistry must announce add/remove reconfiguration when unlocked, awake, and settled"
        )

        let clamshellUnlock = DisplayRegistry.nextLockSleepStateOnActiveOrWake(
            isScreenLocked: true,
            isDisplayAsleep: true,
            isLockEvent: true
        )
        let wakeWhileLocked = DisplayRegistry.nextLockSleepStateOnActiveOrWake(
            isScreenLocked: true,
            isDisplayAsleep: true,
            isLockEvent: false
        )
        let wakeWhileUnlocked = DisplayRegistry.nextLockSleepStateOnActiveOrWake(
            isScreenLocked: false,
            isDisplayAsleep: true,
            isLockEvent: false
        )
        expect(
            !clamshellUnlock.isScreenLocked && !clamshellUnlock.isDisplayAsleep && clamshellUnlock.shouldScheduleReconcile
                && wakeWhileLocked.isScreenLocked && !wakeWhileLocked.isDisplayAsleep && !wakeWhileLocked.shouldScheduleReconcile
                && !wakeWhileUnlocked.isScreenLocked && !wakeWhileUnlocked.isDisplayAsleep && wakeWhileUnlocked.shouldScheduleReconcile,
            "DisplayRegistry must clear sleep state on unlock for clamshell wake and defer reconcile until unlocked"
        )

        let clearedLock = DisplayRegistry.reconciledLockSleepState(
            isScreenLocked: true,
            isDisplayAsleep: false,
            liveSessionLocked: false,
            liveMainDisplayAsleep: false
        )
        let clearedSleep = DisplayRegistry.reconciledLockSleepState(
            isScreenLocked: false,
            isDisplayAsleep: true,
            liveSessionLocked: false,
            liveMainDisplayAsleep: false
        )
        let preservedWhenLockedOrNil = DisplayRegistry.reconciledLockSleepState(
            isScreenLocked: true,
            isDisplayAsleep: true,
            liveSessionLocked: true,
            liveMainDisplayAsleep: nil
        )
        let neverFlipsFalseToTrue = DisplayRegistry.reconciledLockSleepState(
            isScreenLocked: false,
            isDisplayAsleep: false,
            liveSessionLocked: true,
            liveMainDisplayAsleep: true
        )
        expect(
            !clearedLock.isScreenLocked && !clearedLock.isDisplayAsleep
                && !clearedSleep.isScreenLocked && !clearedSleep.isDisplayAsleep
                && preservedWhenLockedOrNil.isScreenLocked && preservedWhenLockedOrNil.isDisplayAsleep
                && !neverFlipsFalseToTrue.isScreenLocked && !neverFlipsFalseToTrue.isDisplayAsleep,
            "DisplayRegistry.reconciledLockSleepState must clear stale lock/sleep flags when live session is unlocked/awake without overriding active suppression"
        )

        let seededEngine = ProfileEngine(axController: AXWindowController())
        let seededDisplay = ConnectedDisplay(
            displayID: 42,
            signature: DisplaySignature(
                uuidString: "SEED-TEST-UUID",
                vendorNumber: 1,
                modelNumber: 2,
                serialNumber: 3,
                localizedName: "Test Display",
                arrangementIndex: 0
            ),
            frameAppKit: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrameAppKit: CGRect(x: 0, y: 0, width: 1440, height: 875),
            frameAX: CGRect(x: 0, y: 0, width: 1440, height: 900),
            usableAppKit: CGRect(x: 0, y: 0, width: 1440, height: 875),
            usableAX: CGRect(x: 0, y: 25, width: 1440, height: 875),
            safeAreaInsets: SafeAreaInsets(),
            isMain: true,
            primaryScreenHeight: 900
        )
        seededEngine.seedCurrentTopology(connectedDisplays: [seededDisplay], swapExternalDisplays: false)
        var seededCfg = WindowSnapperConfig()
        let testProfile = WorkspaceProfile(id: "test-auto-profile", name: "Test Profile")
        seededCfg.profiles = [testProfile]
        seededCfg.autoApplyProfileID = testProfile.id
        seededEngine.handleDisplaysReconfigured(
            connectedDisplays: [seededDisplay],
            config: seededCfg
        ) { _ in }
        expect(
            seededEngine.lastAutoTriggeredTopologyKey != nil && !seededEngine.isApplyingProfile,
            "ProfileEngine.seedCurrentTopology must prevent handleDisplaysReconfigured from auto-applying when topology is unchanged"
        )

        expect(
            DisplayRegistry.debounceDelay(inUnlockSettleWindow: true) == 1.5
                && DisplayRegistry.debounceDelay(inUnlockSettleWindow: false) == 1.0,
            "DisplayRegistry.debounceDelay must preserve 1.5s settle delay during unlock/wake window"
        )

        let keyBeforeEmpty = seededEngine.lastAutoTriggeredTopologyKey
        seededEngine.handleDisplaysReconfigured(
            connectedDisplays: [],
            config: seededCfg
        ) { _ in }
        expect(
            seededEngine.lastAutoTriggeredTopologyKey == keyBeforeEmpty,
            "ProfileEngine.handleDisplaysReconfigured must ignore transient empty display lists"
        )

        let extDisplay = ConnectedDisplay(
            displayID: 43,
            signature: DisplaySignature(
                uuidString: "SEED-EXT-UUID",
                vendorNumber: 1,
                modelNumber: 3,
                serialNumber: 4,
                localizedName: "External Display",
                arrangementIndex: 1
            ),
            frameAppKit: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
            visibleFrameAppKit: CGRect(x: 1440, y: 0, width: 1920, height: 1055),
            frameAX: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
            usableAppKit: CGRect(x: 1440, y: 0, width: 1920, height: 1055),
            usableAX: CGRect(x: 1440, y: 25, width: 1920, height: 1055),
            safeAreaInsets: SafeAreaInsets(),
            isMain: false,
            primaryScreenHeight: 900
        )
        let boundEngine = ProfileEngine(axController: AXWindowController())
        boundEngine.seedCurrentTopology(connectedDisplays: [seededDisplay, extDisplay], swapExternalDisplays: false)
        var boundCfg = WindowSnapperConfig()
        var boundProfile = WorkspaceProfile(id: "bound-two-display", name: "Dual Desk")
        boundProfile.boundDisplaySignatures = [seededDisplay.signature, extDisplay.signature]
        boundProfile.topologyTriggerMode = .askViaHUD
        boundCfg.profiles = [boundProfile]

        boundEngine.handleDisplaysReconfigured(
            connectedDisplays: [seededDisplay],
            config: boundCfg
        ) { _ in }
        let unmatchedOneDisplayKey = ProfileEngine.topologyKey(for: [seededDisplay], swapExternalDisplays: false)
        let disconnectedUpdatedKey = boundEngine.lastAutoTriggeredTopologyKey == unmatchedOneDisplayKey
            && boundEngine.suggestedTopologyProfileID == nil

        boundEngine.handleDisplaysReconfigured(
            connectedDisplays: [seededDisplay, extDisplay],
            config: boundCfg
        ) { _ in }
        expect(
            disconnectedUpdatedKey && boundEngine.suggestedTopologyProfileID == boundProfile.id,
            "ProfileEngine must update lastAutoTriggeredTopologyKey on unmatched disconnect so reconnecting re-triggers bound profiles"
        )

        // Reduced display count must not auto-apply the auto-apply profile:
        // the 1-display variant is often an unedited skeleton, so applying it
        // on disconnect would hide the app the user is on and rearrange the
        // remaining display. The topology key must still be recorded.
        expect(
            ProfileEngine.autoApplyProfileShouldSkipForReducedDisplayCount(
                newTopologyKey: ProfileEngine.topologyKey(for: [seededDisplay], swapExternalDisplays: false),
                previousTopologyKey: ProfileEngine.topologyKey(for: [seededDisplay, extDisplay], swapExternalDisplays: false)
            ),
            "autoApplyProfileShouldSkipForReducedDisplayCount must return true when the connected display count drops"
        )
        expect(
            !ProfileEngine.autoApplyProfileShouldSkipForReducedDisplayCount(
                newTopologyKey: ProfileEngine.topologyKey(for: [seededDisplay, extDisplay], swapExternalDisplays: false),
                previousTopologyKey: ProfileEngine.topologyKey(for: [seededDisplay], swapExternalDisplays: false)
            ),
            "autoApplyProfileShouldSkipForReducedDisplayCount must return false when a display is added"
        )
        expect(
            !ProfileEngine.autoApplyProfileShouldSkipForReducedDisplayCount(
                newTopologyKey: ProfileEngine.topologyKey(for: [seededDisplay, extDisplay], swapExternalDisplays: true),
                previousTopologyKey: ProfileEngine.topologyKey(for: [seededDisplay, extDisplay], swapExternalDisplays: false)
            ),
            "autoApplyProfileShouldSkipForReducedDisplayCount must not skip external slot swaps at equal display count"
        )
        expect(
            !ProfileEngine.autoApplyProfileShouldSkipForReducedDisplayCount(
                newTopologyKey: ProfileEngine.topologyKey(for: [seededDisplay], swapExternalDisplays: false),
                previousTopologyKey: nil
            ),
            "autoApplyProfileShouldSkipForReducedDisplayCount must return false with no previous topology"
        )

        let autoApplyEngine = ProfileEngine(axController: AXWindowController())
        autoApplyEngine.seedCurrentTopology(connectedDisplays: [seededDisplay, extDisplay], swapExternalDisplays: false)
        var autoApplyCfg = WindowSnapperConfig()
        let autoApplyProfile = WorkspaceProfile(id: "auto-apply-reduced", name: "Auto Apply Profile")
        autoApplyCfg.profiles = [autoApplyProfile]
        autoApplyCfg.autoApplyProfileID = autoApplyProfile.id
        autoApplyEngine.handleDisplaysReconfigured(
            connectedDisplays: [seededDisplay],
            config: autoApplyCfg
        ) { _ in }
        expect(
            !autoApplyEngine.isApplyingProfile
                && autoApplyEngine.lastAutoTriggeredTopologyKey == ProfileEngine.topologyKey(for: [seededDisplay], swapExternalDisplays: false)
                && autoApplyEngine.lastObservedConnectedDisplays == [seededDisplay],
            "handleDisplaysReconfigured must skip auto-apply on display-count reduction while still recording the new topology and displays"
        )

        let retryEngine = ProfileEngine(axController: AXWindowController())
        let oneDisplayKey = ProfileEngine.topologyKey(for: [seededDisplay], swapExternalDisplays: false)
        let twoDisplayKey = ProfileEngine.topologyKey(for: [seededDisplay, extDisplay], swapExternalDisplays: false)
        retryEngine.seedCurrentTopology(connectedDisplays: [seededDisplay], swapExternalDisplays: false)
        retryEngine.handleDisplaysReconfigured(
            connectedDisplays: [seededDisplay, extDisplay],
            config: autoApplyCfg
        ) { _ in }
        expect(
            retryEngine.isApplyingProfile && retryEngine.lastAutoTriggeredTopologyKey == twoDisplayKey,
            "handleDisplaysReconfigured must start auto-apply when an external display is connected"
        )
        retryEngine.cancelInFlightApply(revertPendingAutoTopology: true)
        expect(
            !retryEngine.isApplyingProfile && retryEngine.lastAutoTriggeredTopologyKey == oneDisplayKey,
            "cancelInFlightApply(revertPendingAutoTopology: true) must roll back lastAutoTriggeredTopologyKey so the follow-up display event retries"
        )
        retryEngine.handleDisplaysReconfigured(
            connectedDisplays: [seededDisplay, extDisplay],
            config: autoApplyCfg
        ) { _ in }
        expect(
            retryEngine.isApplyingProfile && retryEngine.lastAutoTriggeredTopologyKey == twoDisplayKey,
            "handleDisplaysReconfigured must retry auto-apply after an interrupted reconfiguration settles"
        )
        retryEngine.cancelInFlightApply(revertPendingAutoTopology: false)
        expect(
            !retryEngine.isApplyingProfile && retryEngine.lastAutoTriggeredTopologyKey == twoDisplayKey,
            "cancelInFlightApply(revertPendingAutoTopology: false) must preserve lastAutoTriggeredTopologyKey on manual cancellation"
        )

        // Unset surviving displays & display window snapshot tests:
        let chromeRule = ProfileAppRule(
            bundleIdentifier: "com.google.Chrome",
            appName: "Chrome",
            targetDisplay: .externalSlot(0),
            targetZoneID: "cell:0:0",
            launchIfNotRunning: true
        )
        let ghosttyRule = ProfileAppRule(
            bundleIdentifier: "com.mitchellh.ghostty",
            appName: "Ghostty",
            targetDisplay: .main,
            targetZoneID: "cell:0:0",
            launchIfNotRunning: true
        )
        var unsetMainProfile = WorkspaceProfile(id: "unset-main", name: "Unset Main", maxDisplayCount: 2)
        unsetMainProfile.displayVariants = [
            ProfileDisplayVariant(displayCount: 1, slotLayouts: [], appRules: []),
            ProfileDisplayVariant(
                displayCount: 2,
                slotLayouts: [ProfileDisplaySlotLayout(role: .external1)],
                appRules: [chromeRule]
            )
        ]
        let unsetOn2To1 = ProfileEngine.unsetSurvivingDisplays(
            profile: unsetMainProfile,
            previousConnected: [seededDisplay, extDisplay],
            newConnected: [seededDisplay],
            config: autoApplyCfg
        )
        expect(
            unsetOn2To1.map(\.displayID) == [seededDisplay.displayID],
            "unsetSurvivingDisplays must return main when Variant 1 has no assigned rules"
        )

        var explicitMainProfile = unsetMainProfile
        explicitMainProfile.displayVariants[0].appRules = [ghosttyRule]
        let unsetWhenAssigned = ProfileEngine.unsetSurvivingDisplays(
            profile: explicitMainProfile,
            previousConnected: [seededDisplay, extDisplay],
            newConnected: [seededDisplay],
            config: autoApplyCfg
        )
        expect(
            unsetWhenAssigned.isEmpty,
            "unsetSurvivingDisplays must return empty when Variant 1 explicitly assigns the surviving display"
        )

        let extDisplay2 = ConnectedDisplay(
            displayID: 44,
            signature: DisplaySignature(
                uuidString: "SEED-EXT2-UUID",
                vendorNumber: 1,
                modelNumber: 4,
                serialNumber: 5,
                localizedName: "External Display 2",
                arrangementIndex: 2
            ),
            frameAppKit: CGRect(x: 3360, y: 0, width: 1920, height: 1080),
            visibleFrameAppKit: CGRect(x: 3360, y: 0, width: 1920, height: 1055),
            frameAX: CGRect(x: 3360, y: 0, width: 1920, height: 1080),
            usableAppKit: CGRect(x: 3360, y: 0, width: 1920, height: 1055),
            usableAX: CGRect(x: 3360, y: 25, width: 1920, height: 1055),
            safeAreaInsets: SafeAreaInsets(),
            isMain: false,
            primaryScreenHeight: 900
        )
        var threeToTwoProfile = WorkspaceProfile(id: "three-to-two", name: "Three to Two", maxDisplayCount: 3)
        threeToTwoProfile.displayVariants = [
            ProfileDisplayVariant(displayCount: 1, slotLayouts: [], appRules: []),
            ProfileDisplayVariant(displayCount: 2, slotLayouts: [], appRules: [chromeRule]),
            ProfileDisplayVariant(displayCount: 3, slotLayouts: [], appRules: [chromeRule])
        ]
        let unsetOn3To2 = ProfileEngine.unsetSurvivingDisplays(
            profile: threeToTwoProfile,
            previousConnected: [seededDisplay, extDisplay, extDisplay2],
            newConnected: [seededDisplay, extDisplay],
            config: autoApplyCfg
        )
        expect(
            unsetOn3To2.map(\.displayID) == [seededDisplay.displayID],
            "unsetSurvivingDisplays on 3->2 must exclude external1 when Variant 2 assigns it and return only unset main"
        )

        // Snapshot occlusion: maximized Ghostty covering Safari on main, Chrome on external.
        let snapshot1 = ProfileEngine.buildDisplayWindowSnapshot(
            displays: [seededDisplay, extDisplay],
            layerZeroEntries: [
                CGWindowLayerZeroEntry(windowNumber: 101, ownerPID: 1001, boundsAX: seededDisplay.frameAX, title: "Ghostty"),
                CGWindowLayerZeroEntry(windowNumber: 102, ownerPID: 1002, boundsAX: seededDisplay.frameAX, title: "Safari"),
                CGWindowLayerZeroEntry(windowNumber: 201, ownerPID: 2001, boundsAX: extDisplay.frameAX, title: "Chrome")
            ],
            bundleIDByPID: [
                1001: "com.mitchellh.ghostty",
                1002: "com.apple.Safari",
                2001: "com.google.Chrome"
            ]
        )
        expect(
            snapshot1.windows(for: seededDisplay.signature).map(\.windowNumber) == [101]
                && snapshot1.windows(for: extDisplay.signature).map(\.windowNumber) == [201],
            "buildDisplayWindowSnapshot must keep only visible non-occluded windows per display"
        )

        // Snapshot occlusion: split-screen Ghostty (left half) + Antigravity (right half)
        // covering maximized Safari behind them.
        let mainLeftHalf = CGRect(x: 0, y: 0, width: 720, height: 900)
        let mainRightHalf = CGRect(x: 720, y: 0, width: 720, height: 900)
        let snapshot2 = ProfileEngine.buildDisplayWindowSnapshot(
            displays: [seededDisplay, extDisplay],
            layerZeroEntries: [
                CGWindowLayerZeroEntry(windowNumber: 101, ownerPID: 1001, boundsAX: mainLeftHalf, title: "Ghostty"),
                CGWindowLayerZeroEntry(windowNumber: 103, ownerPID: 1003, boundsAX: mainRightHalf, title: "Antigravity"),
                CGWindowLayerZeroEntry(windowNumber: 102, ownerPID: 1002, boundsAX: seededDisplay.frameAX, title: "Safari")
            ],
            bundleIDByPID: [
                1001: "com.mitchellh.ghostty",
                1003: "com.google.antigravity",
                1002: "com.apple.Safari"
            ]
        )
        expect(
            snapshot2.windows(for: seededDisplay.signature).map(\.windowNumber) == [101, 103],
            "buildDisplayWindowSnapshot must keep both split-screen windows front-to-back and drop occluded background window"
        )

        let reindexedMainSig = DisplaySignature(
            uuidString: seededDisplay.signature.uuidString,
            vendorNumber: seededDisplay.signature.vendorNumber,
            modelNumber: seededDisplay.signature.modelNumber,
            serialNumber: seededDisplay.signature.serialNumber,
            localizedName: seededDisplay.signature.localizedName,
            arrangementIndex: 2
        )
        expect(
            snapshot2.windows(for: reindexedMainSig).map(\.windowNumber) == [101, 103],
            "DisplayWindowSnapshot.windows(for:) must match surviving display by UUID even if arrangementIndex changed"
        )

        // Legacy config compatibility: JSON containing removed hideUnlistedApps key must decode cleanly.
        let legacyProfileJSON = """
        {"id":"legacy-hide","name":"Legacy Hide","hideUnlistedApps":true,"maxDisplayCount":2}
        """.data(using: .utf8)!
        let decodedLegacyProfile = try? JSONDecoder().decode(WorkspaceProfile.self, from: legacyProfileJSON)
        expect(
            decodedLegacyProfile?.id == "legacy-hide" && decodedLegacyProfile?.maxDisplayCount == 2,
            "WorkspaceProfile must decode legacy JSON containing removed hideUnlistedApps key"
        )

        expect(
            DisplayPresetKind.builtInTemplates.contains(.maximized)
                && !DisplayPresetKind.topEdgeSlotTemplates.contains(.maximized),
            "DisplayPresetKind.maximized must appear in builtInTemplates and be excluded from topEdgeSlotTemplates"
        )
        let maximizedTemplateZones = SnapGeometry.resolveTemplateZones(
            preset: .maximized,
            usableAXRect: CGRect(x: 0, y: 25, width: 1440, height: 875),
            primaryScreenHeight: 900,
            gaps: GapConfig()
        )
        expect(
            maximizedTemplateZones.count == 1
                && maximizedTemplateZones[0].id == "cell:0:0"
                && maximizedTemplateZones[0].name == "Maximized"
                && maximizedTemplateZones[0].frameInAX == CGRect(x: 0, y: 25, width: 1440, height: 875),
            "DisplayPresetKind.maximized must resolve to a single full usable-rect zone named Maximized"
        )

        let legacySpanDragJSON = "{\"enabled\": true, \"gridModifier\": \"option\", \"spanModifier\": \"control_option\", \"edgeProximityPoints\": 12}"
        if let legacySpanData = legacySpanDragJSON.data(using: .utf8),
           let decodedLegacyDrag = try? JSONDecoder().decode(DragSnapConfig.self, from: legacySpanData) {
            expect(
                decodedLegacyDrag.enabled && decodedLegacyDrag.gridModifier == .option && decodedLegacyDrag.edgeProximityPoints == 12,
                "Legacy DragSnapConfig JSON with spanModifier must decode cleanly"
            )
        } else {
            failures.append("Failed to decode legacy DragSnapConfig JSON containing spanModifier")
        }

        let defaultHalvesLayout = DisplayLayoutConfig(
            display: DisplaySignature(),
            presetID: DisplayPresetKind.halves.rawValue,
            division: DisplayPresetKind.halves.defaultDivision
        )
        var adjustedStackLayout = DisplayLayoutConfig(
            display: DisplaySignature(),
            presetID: DisplayPresetKind.leftMainRightStack.rawValue,
            division: DisplayPresetKind.leftMainRightStack.defaultDivision
        )
        expect(
            !defaultHalvesLayout.hasCustomDividerProportions && !adjustedStackLayout.hasCustomDividerProportions,
            "Default template divisions must report hasCustomDividerProportions == false"
        )
        adjustedStackLayout.division = DisplayDivision(columnWeights: [1.5, 0.5], rowWeights: [0.6, 1.4])
        expect(
            adjustedStackLayout.hasCustomDividerProportions && adjustedStackLayout.presetKind == .leftMainRightStack,
            "Adjusted divider weights must report hasCustomDividerProportions == true while preserving presetKind"
        )
        let stackUsableAX = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let customStackZones = SnapGeometry.resolveZones(
            layout: adjustedStackLayout,
            usableAXRect: stackUsableAX,
            primaryScreenHeight: 900,
            gaps: GapConfig()
        )
        expect(
            customStackZones.count == 3
                && abs(customStackZones[0].frameInAX.width - (1440 * 0.75)) <= 2.0
                && abs(customStackZones[0].frameInAX.height - 875) <= 2.0
                && abs(customStackZones[1].frameInAX.height - (875 * 0.30)) <= 2.0
                && abs(customStackZones[2].frameInAX.height - (875 * 0.70)) <= 2.0,
            "Adjusted Left + 2 Right layout must stay 3 zones with proportional column/row sizing"
        )

    }
}
