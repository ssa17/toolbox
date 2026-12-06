import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testFinderEnhancerConfigAndMigration() {
        let defaults = ToolboxConfig()
        expect(defaults.schemaVersion == 22, "ToolboxConfig schemaVersion should be 22")
        expect(!defaults.finderEnhancer.enabled, "FinderEnhancer should default to disabled")
        expect(defaults.finderEnhancer.enableCutAndPaste, "enableCutAndPaste should default to true")
        expect(defaults.finderEnhancer.showCutToast, "showCutToast should default to true")
        expect(!defaults.finderEnhancer.enableReturnToOpen, "enableReturnToOpen should default to false")
        expect(!defaults.finderEnhancer.enableF2ToRename, "enableF2ToRename should default to false")
        expect(!defaults.finderEnhancer.enableMouseBackForward, "enableMouseBackForward should default to false")
        expect(defaults.finderEnhancer.mouseBackButtonNumber == 3, "mouseBackButtonNumber should default to 3")
        expect(defaults.finderEnhancer.mouseForwardButtonNumber == 4, "mouseForwardButtonNumber should default to 4")
        expect(!defaults.finderEnhancer.enableAutoQuitOnLastWindowClose, "enableAutoQuitOnLastWindowClose should default to false")
        expect(defaults.finderEnhancer.autoQuitMode == .allowlistOnly, "autoQuitMode should default to .allowlistOnly")
        expect(defaults.finderEnhancer.autoQuitDelayMs == 500, "autoQuitDelayMs should default to 500")
        expect(
            defaults.finderEnhancer.autoQuitAllowlistBundleIDs == FinderEnhancerConfig.defaultAllowlistBundleIDs,
            "Default allowlist should include Preview, TextEdit, QuickTime Player, System Settings, Calculator, Font Book"
        )
        expect(defaults.finderEnhancer.autoQuitExcludedBundleIDs.isEmpty, "Default exclusions should be empty")

        // Codable round-trip
        var custom = ToolboxConfig()
        custom.finderEnhancer.enabled = true
        custom.finderEnhancer.enableCutAndPaste = false
        custom.finderEnhancer.showCutToast = false
        custom.finderEnhancer.enableReturnToOpen = true
        custom.finderEnhancer.enableF2ToRename = true
        custom.finderEnhancer.enableMouseBackForward = true
        custom.finderEnhancer.mouseBackButtonNumber = 5
        custom.finderEnhancer.mouseForwardButtonNumber = 7
        custom.finderEnhancer.enableAutoQuitOnLastWindowClose = true
        custom.finderEnhancer.autoQuitMode = .allExceptExcluded
        custom.finderEnhancer.autoQuitDelayMs = 1250
        custom.finderEnhancer.autoQuitAllowlistBundleIDs = ["com.apple.Preview"]
        custom.finderEnhancer.autoQuitExcludedBundleIDs = ["com.google.Chrome", "com.apple.Safari"]

        if let data = try? JSONEncoder().encode(custom),
           let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(decoded.finderEnhancer == custom.finderEnhancer, "FinderEnhancerConfig Codable round-trip mismatch")
            expect(decoded.schemaVersion == 22, "Encoded FinderEnhancer config must preserve schemaVersion 22")
        } else {
            failures.append("FinderEnhancerConfig Codable encode/decode failed")
        }

        // Legacy v14 JSON without finderEnhancer key migrates cleanly
        let legacyV14 = "{\"schemaVersion\": 14, \"general\": {\"appEnabled\": true}}"
        if let data = legacyV14.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(migrated.schemaVersion == 22, "v14 config should upgrade to schemaVersion 22")
            expect(migrated.finderEnhancer == FinderEnhancerConfig(), "Migrated finderEnhancer should equal defaults")
        } else {
            failures.append("Failed to decode legacy v14 config")
        }

        // Partial JSON + delay clamping
        let partialJSON = """
        {"schemaVersion": 15, "finderEnhancer": {"enabled": true, "autoQuitDelayMs": 99999, "mouseBackButtonNumber": 0, "mouseForwardButtonNumber": 99}}
        """
        if let data = partialJSON.data(using: .utf8),
           let decodedPartial = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(decodedPartial.finderEnhancer.enabled, "Partial finderEnhancer.enabled should decode")
            expect(decodedPartial.finderEnhancer.enableCutAndPaste, "Partial finderEnhancer should fill enableCutAndPaste default")
            expect(
                decodedPartial.finderEnhancer.autoQuitDelayMs == FinderEnhancerConfig.maxAutoQuitDelayMs,
                "Out-of-range autoQuitDelayMs must clamp to \(FinderEnhancerConfig.maxAutoQuitDelayMs)"
            )
            expect(!decodedPartial.finderEnhancer.enableMouseBackForward, "Partial finderEnhancer should fill enableMouseBackForward default")
            expect(decodedPartial.finderEnhancer.mouseBackButtonNumber == 2, "Out-of-range mouseBackButtonNumber must clamp to minimum 2")
            expect(decodedPartial.finderEnhancer.mouseForwardButtonNumber == 16, "Out-of-range mouseForwardButtonNumber must clamp to maximum 16")
        } else {
            failures.append("Failed to decode partial FinderEnhancer JSON")
        }
    }
    static func testFinderCutStateMachineAndKeyInterceptor() {
        var cfg = FinderEnhancerConfig()
        cfg.enabled = true
        cfg.enableCutAndPaste = true
        cfg.enableReturnToOpen = true
        cfg.enableF2ToRename = true

        var cutState = FinderCutStateMachine()
        let finder = FinderKeyInterceptor.finderBundleID
        let browserFocus = FinderFocusContext.browserItemFocused

        // 1. ⌘X in Finder browser arms cut; after pasteboard advances, ⌘V emits move & disarms; second ⌘V passes through.
        let cutDecision = FinderKeyInterceptor.decideKeyEvent(
            keyCode: UInt16(kVK_ANSI_X),
            flags: .maskCommand,
            isAutoRepeat: false,
            userData: 0,
            frontmostBundleID: finder,
            config: cfg,
            focusContext: browserFocus,
            cutState: &cutState,
            currentChangeCount: 100,
            pasteboardHasFileURLs: false
        )
        expect(cutDecision == .cutToCopy, "⌘X in Finder browser should produce .cutToCopy")

        cutState.arm(changeCount: 101, itemCount: 2)
        expect(cutState.isArmed && cutState.armedItemCount == 2, "Cut state should arm for 2 items")

        let pasteMove = FinderKeyInterceptor.decideKeyEvent(
            keyCode: UInt16(kVK_ANSI_V),
            flags: .maskCommand,
            isAutoRepeat: false,
            userData: 0,
            frontmostBundleID: finder,
            config: cfg,
            focusContext: browserFocus,
            cutState: &cutState,
            currentChangeCount: 101,
            pasteboardHasFileURLs: true
        )
        expect(pasteMove == .pasteAsMove, "Armed ⌘V with matching changeCount + file URLs must emit .pasteAsMove")
        expect(!cutState.isArmed, "Cut state must disarm immediately after move")

        let secondPaste = FinderKeyInterceptor.decideKeyEvent(
            keyCode: UInt16(kVK_ANSI_V),
            flags: .maskCommand,
            isAutoRepeat: false,
            userData: 0,
            frontmostBundleID: finder,
            config: cfg,
            focusContext: browserFocus,
            cutState: &cutState,
            currentChangeCount: 101,
            pasteboardHasFileURLs: true
        )
        expect(secondPaste == .passThrough, "Second ⌘V after move must passThrough normally")

        // 2. Cross-app copy invalidation (changeCount bumped or file URLs absent) disarms & passes through.
        cutState.arm(changeCount: 200, itemCount: 1)
        let stalePaste = FinderKeyInterceptor.decideKeyEvent(
            keyCode: UInt16(kVK_ANSI_V),
            flags: .maskCommand,
            isAutoRepeat: false,
            userData: 0,
            frontmostBundleID: finder,
            config: cfg,
            focusContext: browserFocus,
            cutState: &cutState,
            currentChangeCount: 201,
            pasteboardHasFileURLs: false
        )
        expect(stalePaste == .disarmAndPassThrough && !cutState.isArmed, "Stale pasteboard changeCount must disarm and passThrough")

        // 3. Esc and ⌘C disarm armed cut state and pass through.
        cutState.arm(changeCount: 202, itemCount: 1)
        let escDecision = FinderKeyInterceptor.decideKeyEvent(
            keyCode: UInt16(kVK_Escape),
            flags: [],
            isAutoRepeat: false,
            userData: 0,
            frontmostBundleID: finder,
            config: cfg,
            focusContext: browserFocus,
            cutState: &cutState,
            currentChangeCount: 202,
            pasteboardHasFileURLs: true
        )
        expect(escDecision == .disarmAndPassThrough && !cutState.isArmed, "Esc must disarm cut state and passThrough")

        cutState.arm(changeCount: 203, itemCount: 1)
        let copyDecision = FinderKeyInterceptor.decideKeyEvent(
            keyCode: UInt16(kVK_ANSI_C),
            flags: .maskCommand,
            isAutoRepeat: false,
            userData: 0,
            frontmostBundleID: finder,
            config: cfg,
            focusContext: browserFocus,
            cutState: &cutState,
            currentChangeCount: 203,
            pasteboardHasFileURLs: true
        )
        expect(copyDecision == .disarmAndPassThrough && !cutState.isArmed, "⌘C must disarm cut state and passThrough")

        // 4. Text-input & modal safety gates block ⌘X, Return, and F2.
        let textFieldFocus = FinderFocusContext(
            focusedRole: "AXTextField",
            focusedSubrole: nil,
            windowRole: "AXWindow",
            windowSubrole: "AXStandardWindow",
            isWindowModal: false,
            hasAttachedSheet: false,
            isInSheetHierarchy: false,
            axLookupFailed: false
        )
        let dialogButtonFocus = FinderFocusContext(
            focusedRole: "AXButton",
            focusedSubrole: nil,
            windowRole: "AXWindow",
            windowSubrole: "AXDialog",
            isWindowModal: true,
            hasAttachedSheet: false,
            isInSheetHierarchy: false,
            axLookupFailed: false
        )
        let sheetFocus = FinderFocusContext(
            focusedRole: "AXOutline",
            focusedSubrole: nil,
            windowRole: "AXWindow",
            windowSubrole: "AXStandardWindow",
            isWindowModal: false,
            hasAttachedSheet: true,
            isInSheetHierarchy: true,
            axLookupFailed: false
        )

        expect(
            FinderKeyInterceptor.decideKeyEvent(
                keyCode: UInt16(kVK_ANSI_X),
                flags: .maskCommand,
                isAutoRepeat: false,
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: textFieldFocus,
                cutState: &cutState,
                currentChangeCount: 203,
                pasteboardHasFileURLs: false
            ) == .passThrough,
            "⌘X inside AXTextField (inline rename / search / Go to Folder) must passThrough"
        )
        expect(
            FinderKeyInterceptor.decideKeyEvent(
                keyCode: UInt16(kVK_Return),
                flags: [],
                isAutoRepeat: false,
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: textFieldFocus,
                cutState: &cutState,
                currentChangeCount: 203,
                pasteboardHasFileURLs: false
            ) == .passThrough,
            "Return inside AXTextField must passThrough to commit rename/search"
        )
        expect(
            FinderKeyInterceptor.decideKeyEvent(
                keyCode: UInt16(kVK_Return),
                flags: [],
                isAutoRepeat: false,
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: dialogButtonFocus,
                cutState: &cutState,
                currentChangeCount: 203,
                pasteboardHasFileURLs: false
            ) == .passThrough,
            "Return inside modal dialog must passThrough"
        )
        expect(
            FinderKeyInterceptor.decideKeyEvent(
                keyCode: UInt16(kVK_F2),
                flags: .maskSecondaryFn,
                isAutoRepeat: false,
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: sheetFocus,
                cutState: &cutState,
                currentChangeCount: 203,
                pasteboardHasFileURLs: false
            ) == .passThrough,
            "F2 inside attached sheet must passThrough"
        )

        // 5. Return -> .openSelected, F2 (with .maskSecondaryFn) -> .renameSelected, synthetic tag & non-Finder passThrough.
        expect(
            FinderKeyInterceptor.decideKeyEvent(
                keyCode: UInt16(kVK_Return),
                flags: .maskAlphaShift,
                isAutoRepeat: false,
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: browserFocus,
                cutState: &cutState,
                currentChangeCount: 203,
                pasteboardHasFileURLs: false
            ) == .openSelected,
            "Return in Finder file browser must emit .openSelected"
        )
        expect(
            FinderKeyInterceptor.decideKeyEvent(
                keyCode: UInt16(kVK_F2),
                flags: .maskSecondaryFn,
                isAutoRepeat: false,
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: browserFocus,
                cutState: &cutState,
                currentChangeCount: 203,
                pasteboardHasFileURLs: false
            ) == .renameSelected,
            "F2 (even with secondaryFn flag) in Finder file browser must emit .renameSelected"
        )
        expect(
            FinderKeyInterceptor.decideKeyEvent(
                keyCode: UInt16(kVK_ANSI_X),
                flags: .maskCommand,
                isAutoRepeat: false,
                userData: FinderKeyInterceptor.syntheticEventTag,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: browserFocus,
                cutState: &cutState,
                currentChangeCount: 203,
                pasteboardHasFileURLs: false
            ) == .passThrough,
            "Synthetic 0x544C4258-tagged events must always passThrough"
        )
        expect(
            FinderKeyInterceptor.decideKeyEvent(
                keyCode: UInt16(kVK_Return),
                flags: [],
                isAutoRepeat: false,
                userData: 0,
                frontmostBundleID: "com.apple.TextEdit",
                config: cfg,
                focusContext: browserFocus,
                cutState: &cutState,
                currentChangeCount: 203,
                pasteboardHasFileURLs: false
            ) == .passThrough,
            "Non-Finder frontmost app must always passThrough"
        )
        expect(
            FinderKeyInterceptor.decideKeyEvent(
                keyCode: UInt16(kVK_Return),
                flags: [],
                isAutoRepeat: true,
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: browserFocus,
                cutState: &cutState,
                currentChangeCount: 203,
                pasteboardHasFileURLs: false
            ) == .swallowOnly,
            "Key-repeat on intercepted Return must swallowOnly instead of spamming ⌘O"
        )
    }
    static func testFinderMouseNavigationDecision() {
        var cfg = FinderEnhancerConfig()
        cfg.enabled = true
        cfg.enableMouseBackForward = true
        cfg.mouseBackButtonNumber = 3
        cfg.mouseForwardButtonNumber = 4

        let finder = FinderKeyInterceptor.finderBundleID
        let browserFocus = FinderFocusContext.browserItemFocused

        // 1. Bare back/forward button presses in Finder translate to "back"/"forward".
        expect(
            FinderKeyInterceptor.mouseNavigationDirection(
                buttonNumber: 3,
                flags: [],
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: browserFocus
            ) == .back,
            "Back button press in Finder must translate to back navigation"
        )
        expect(
            FinderKeyInterceptor.mouseNavigationDirection(
                buttonNumber: 4,
                flags: [],
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: browserFocus
            ) == .forward,
            "Forward button press in Finder must translate to forward navigation"
        )

        // 2. Direction maps to the correct synthetic key.
        expect(
            FinderKeyInterceptor.syntheticNavigationKey(for: .back).keyCode == CGKeyCode(kVK_ANSI_LeftBracket),
            "Back direction must post ⌘["
        )
        expect(
            FinderKeyInterceptor.syntheticNavigationKey(for: .forward).keyCode == CGKeyCode(kVK_ANSI_RightBracket),
            "Forward direction must post ⌘]"
        )
        expect(
            FinderKeyInterceptor.syntheticNavigationKey(for: .back).flags == .maskCommand,
            "Back direction must post with command modifier"
        )

        // 3. Unrelated buttons, modifiers, synthetic events, and non-Finder apps pass through.
        expect(
            FinderKeyInterceptor.mouseNavigationDirection(
                buttonNumber: 5,
                flags: [],
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: browserFocus
            ) == nil,
            "Unmapped button must pass through"
        )
        expect(
            FinderKeyInterceptor.mouseNavigationDirection(
                buttonNumber: 3,
                flags: .maskCommand,
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: browserFocus
            ) == nil,
            "Modified back press must pass through"
        )
        expect(
            FinderKeyInterceptor.mouseNavigationDirection(
                buttonNumber: 3,
                flags: [],
                userData: FinderKeyInterceptor.syntheticEventTag,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: browserFocus
            ) == nil,
            "Synthetic events must always pass through"
        )
        expect(
            FinderKeyInterceptor.mouseNavigationDirection(
                buttonNumber: 3,
                flags: [],
                userData: 0,
                frontmostBundleID: "com.apple.TextEdit",
                config: cfg,
                focusContext: browserFocus
            ) == nil,
            "Non-Finder frontmost app must pass through"
        )

        // 4. Disabled feature and ambiguous (identical) buttons pass through.
        var disabledCfg = cfg
        disabledCfg.enableMouseBackForward = false
        expect(
            FinderKeyInterceptor.mouseNavigationDirection(
                buttonNumber: 3,
                flags: [],
                userData: 0,
                frontmostBundleID: finder,
                config: disabledCfg,
                focusContext: browserFocus
            ) == nil,
            "Disabled mouse navigation must pass through"
        )

        var ambiguousCfg = cfg
        ambiguousCfg.mouseForwardButtonNumber = ambiguousCfg.mouseBackButtonNumber
        expect(
            FinderKeyInterceptor.mouseNavigationDirection(
                buttonNumber: ambiguousCfg.mouseBackButtonNumber,
                flags: [],
                userData: 0,
                frontmostBundleID: finder,
                config: ambiguousCfg,
                focusContext: browserFocus
            ) == nil,
            "Identical back/forward button numbers must pass through (ambiguous)"
        )

        // 5. Text-input focus blocks navigation (typing in search/rename).
        let textFieldFocus = FinderFocusContext(
            focusedRole: "AXTextField",
            focusedSubrole: nil,
            windowRole: "AXWindow",
            windowSubrole: "AXStandardWindow",
            isWindowModal: false,
            hasAttachedSheet: false,
            isInSheetHierarchy: false,
            axLookupFailed: false
        )
        expect(
            FinderKeyInterceptor.mouseNavigationDirection(
                buttonNumber: 3,
                flags: [],
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: textFieldFocus
            ) == nil,
            "Text-input focus must block mouse navigation"
        )

        // 6. Clamped button numbers are respected (out-of-range input clamps).
        expect(FinderEnhancerConfig.clampedMouseButtonNumber(0) == 2, "Back button number clamps to minimum 2")
        expect(FinderEnhancerConfig.clampedMouseButtonNumber(99) == 16, "Back button number clamps to maximum 16")

        // 7. needsKeyTap / hasAnyFeatureEnabled are true when only mouse back/forward is enabled.
        var mouseOnlyCfg = FinderEnhancerConfig()
        mouseOnlyCfg.enableMouseBackForward = true
        expect(mouseOnlyCfg.needsKeyTap, "needsKeyTap must be true when only mouse back/forward is enabled")
        expect(mouseOnlyCfg.hasAnyFeatureEnabled, "hasAnyFeatureEnabled must be true when only mouse back/forward is enabled")

        // 8. Benign modifiers (e.g. maskAlphaShift) still trigger navigation;
        //    real modifier classes (shift/alternate/control) block it.
        expect(
            FinderKeyInterceptor.mouseNavigationDirection(
                buttonNumber: 3,
                flags: .maskAlphaShift,
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: browserFocus
            ) == .back,
            "Benign maskAlphaShift must still trigger navigation"
        )
        for benignBlocked in [CGEventFlags.maskShift, .maskAlternate, .maskControl] {
            expect(
                FinderKeyInterceptor.mouseNavigationDirection(
                    buttonNumber: 3,
                    flags: benignBlocked,
                    userData: 0,
                    frontmostBundleID: finder,
                    config: cfg,
                    focusContext: browserFocus
                ) == nil,
                "Modifier \(benignBlocked.rawValue) must block mouse navigation"
            )
        }

        // 9. Focused interactive control (toolbar button, tab bar) does NOT block mouse navigation.
        let toolbarFocus = FinderFocusContext(
            focusedRole: "AXButton",
            focusedSubrole: nil,
            windowRole: "AXWindow",
            windowSubrole: "AXStandardWindow",
            isWindowModal: false,
            hasAttachedSheet: false,
            isInSheetHierarchy: false,
            axLookupFailed: false
        )
        expect(
            FinderKeyInterceptor.mouseNavigationDirection(
                buttonNumber: 3,
                flags: [],
                userData: 0,
                frontmostBundleID: finder,
                config: cfg,
                focusContext: toolbarFocus
            ) == .back,
            "Focused interactive control (toolbar button) must NOT block mouse navigation"
        )

        // 10. Window-under-cursor check ignores non-layer-0 and invisible windows, respects front-to-back order.
        let cursorPoint = CGPoint(x: 300, y: 300)
        let finderPID: pid_t = 100
        let browserPID: pid_t = 200
        let overlayPID: pid_t = 300
        let windowFrame = CGRect(x: 100, y: 100, width: 600, height: 600)

        let overlaysOverFinder: [FinderKeyInterceptor.WindowHitCandidate] = [
            .init(ownerPID: overlayPID, layer: 25, alpha: 1.0, bounds: windowFrame),
            .init(ownerPID: browserPID, layer: 0, alpha: 0.0, bounds: windowFrame),
            .init(ownerPID: finderPID, layer: 0, alpha: 1.0, bounds: windowFrame)
        ]
        expect(
            FinderKeyInterceptor.topmostVisibleLayerZeroWindowOwner(at: cursorPoint, in: overlaysOverFinder) == finderPID,
            "Higher-layer overlays and zero-alpha windows must be skipped when resolving window under cursor"
        )

        let browserInFrontOfFinder: [FinderKeyInterceptor.WindowHitCandidate] = [
            .init(ownerPID: browserPID, layer: 0, alpha: 1.0, bounds: windowFrame),
            .init(ownerPID: finderPID, layer: 0, alpha: 1.0, bounds: windowFrame)
        ]
        expect(
            FinderKeyInterceptor.topmostVisibleLayerZeroWindowOwner(at: cursorPoint, in: browserInFrontOfFinder) == browserPID,
            "Visible layer-0 non-Finder window in front at cursor must return non-Finder PID"
        )

        expect(
            FinderKeyInterceptor.topmostVisibleLayerZeroWindowOwner(at: CGPoint(x: 20, y: 20), in: browserInFrontOfFinder) == nil,
            "Cursor outside all window bounds must return nil"
        )
    }
    static func testLastWindowQuitEligibilityAndWindowCounting() {
        let allowlist = FinderEnhancerConfig.defaultAllowlistBundleIDs

        // 1. Protected system apps & Toolbox itself are never eligible even in allExceptExcluded mode.
        let protectedCases = [
            "com.apple.finder",
            "com.apple.Finder",
            "com.apple.dock",
            "com.apple.SystemUIServer",
            "com.toolbox.app"
        ]
        for bundleID in protectedCases {
            expect(
                !LastWindowQuitPolicy.isEligible(
                    bundleID: bundleID,
                    activationPolicy: .regular,
                    isSelfProcess: false,
                    selfBundleID: "com.toolbox.app",
                    mode: .allExceptExcluded,
                    allowlistBundleIDs: allowlist,
                    excludedBundleIDs: []
                ),
                "Protected bundle ID \(bundleID) must never be eligible for auto-quit"
            )
        }

        // 2. Accessory / prohibited background apps and self process are never eligible.
        expect(
            !LastWindowQuitPolicy.isEligible(
                bundleID: "com.example.Agent",
                activationPolicy: .accessory,
                isSelfProcess: false,
                selfBundleID: "com.toolbox.app",
                mode: .allExceptExcluded,
                allowlistBundleIDs: ["com.example.Agent"],
                excludedBundleIDs: []
            ),
            "Accessory activationPolicy apps must never be eligible"
        )
        expect(
            !LastWindowQuitPolicy.isEligible(
                bundleID: "com.example.Self",
                activationPolicy: .regular,
                isSelfProcess: true,
                selfBundleID: "com.example.Self",
                mode: .allExceptExcluded,
                allowlistBundleIDs: ["com.example.Self"],
                excludedBundleIDs: []
            ),
            "Self process must never be eligible"
        )

        // 3. Allowlist vs AllExceptExcluded filtering (case-insensitive).
        expect(
            LastWindowQuitPolicy.isEligible(
                bundleID: "com.apple.preview",
                activationPolicy: .regular,
                isSelfProcess: false,
                selfBundleID: "com.toolbox.app",
                mode: .allowlistOnly,
                allowlistBundleIDs: allowlist,
                excludedBundleIDs: []
            ),
            "Allowlist match should be case-insensitive for com.apple.preview"
        )
        expect(
            !LastWindowQuitPolicy.isEligible(
                bundleID: "com.google.Chrome",
                activationPolicy: .regular,
                isSelfProcess: false,
                selfBundleID: "com.toolbox.app",
                mode: .allowlistOnly,
                allowlistBundleIDs: allowlist,
                excludedBundleIDs: []
            ),
            "Non-allowlisted app must not be eligible in allowlistOnly mode"
        )
        expect(
            !LastWindowQuitPolicy.isEligible(
                bundleID: "com.google.Chrome",
                activationPolicy: .regular,
                isSelfProcess: false,
                selfBundleID: "com.toolbox.app",
                mode: .allExceptExcluded,
                allowlistBundleIDs: allowlist,
                excludedBundleIDs: ["com.google.chrome"]
            ),
            "Excluded app must not be eligible in allExceptExcluded mode"
        )
        expect(
            LastWindowQuitPolicy.isEligible(
                bundleID: "com.apple.Notes",
                activationPolicy: .regular,
                isSelfProcess: false,
                selfBundleID: "com.toolbox.app",
                mode: .allExceptExcluded,
                allowlistBundleIDs: allowlist,
                excludedBundleIDs: ["com.google.Chrome"]
            ),
            "Non-excluded regular app should be eligible in allExceptExcluded mode"
        )

        // 4. Relevant window counting: minimized & fullscreen count as open; zero only when none remain.
        let minimizedWindow = AXWindowSnapshot(role: "AXWindow", subrole: "AXStandardWindow", isMinimized: true, isFullScreen: false)
        let fullscreenWindow = AXWindowSnapshot(role: "AXWindow", subrole: "AXUnknown", isMinimized: false, isFullScreen: true)
        let popoverWindow = AXWindowSnapshot(role: "AXWindow", subrole: "AXSystemFloatingWindow", isMinimized: false, isFullScreen: false)
        let dialogWindow = AXWindowSnapshot(role: "AXWindow", subrole: "AXDialog", isMinimized: false, isFullScreen: false)

        expect(
            LastWindowQuitPolicy.countRelevantOpenWindows([minimizedWindow]) == 1,
            "Minimized window must count as open and block auto-quit"
        )
        expect(
            LastWindowQuitPolicy.countRelevantOpenWindows([fullscreenWindow]) == 1,
            "Fullscreen window must count as open and block auto-quit"
        )
        expect(
            LastWindowQuitPolicy.countRelevantOpenWindows([popoverWindow]) == 0,
            "Floating utility/popover subrole without standard/dialog/minimized must count as 0"
        )
        expect(
            LastWindowQuitPolicy.countRelevantOpenWindows([dialogWindow]) == 1,
            "Open dialog/sheet window must count as open"
        )

        // 5. Final grace-delay safety gate
        expect(
            !LastWindowQuitPolicy.shouldTerminateAfterGraceDelay(
                isRunning: true,
                isTerminated: false,
                isHidden: true,
                isEligible: true,
                relevantWindowCount: 0
            ),
            "Hidden app must never be auto-quit"
        )
        expect(
            !LastWindowQuitPolicy.shouldTerminateAfterGraceDelay(
                isRunning: true,
                isTerminated: false,
                isHidden: false,
                isEligible: true,
                relevantWindowCount: nil
            ),
            "Unknown AX window count (nil) must fail safe and block auto-quit"
        )
        expect(
            LastWindowQuitPolicy.shouldTerminateAfterGraceDelay(
                isRunning: true,
                isTerminated: false,
                isHidden: false,
                isEligible: true,
                relevantWindowCount: 0
            ),
            "Visible eligible running app with 0 remaining windows should pass termination gate"
        )
    }
    static func testFinderEnhancerModuleLifecycleAndRegistry() {
        let registry = ModuleRegistry.shared
        guard let registered = registry.module(withID: "finder_enhancer") as? FinderEnhancerModule else {
            failures.append("ModuleRegistry must expose FinderEnhancerModule under id 'finder_enhancer'")
            return
        }
        expect(registered.category == .system, "FinderEnhancer category must be .system")
        expect(registered.requiresAccessibility, "FinderEnhancer must require Accessibility")
        expect(registered.supportsMenuBar && registered.supportsEnableToggle, "FinderEnhancer must support menu bar and toggle")

        var cfg = ToolboxConfig()
        expect(!registered.isEnabled(in: cfg), "FinderEnhancer must start disabled in default config")
        expect(registered.statusText(in: cfg, accessibilityGranted: true) == "Disabled", "Disabled status text mismatch")

        registered.setEnabled(true, in: &cfg)
        expect(cfg.finderEnhancer.enabled, "setEnabled(true) must mutate config.finderEnhancer.enabled")
        expect(registered.statusText(in: cfg, accessibilityGranted: false) == "Needs Accessibility", "Missing AX status text mismatch")

        cfg.general.appEnabled = false
        expect(registered.statusText(in: cfg, accessibilityGranted: true) == "Paused", "Master pause status text mismatch")

        // Lifecycle start/reload/stop cleanly tears down background tap and watchers
        let testModule = FinderEnhancerModule()
        var activeCfg = ToolboxConfig()
        activeCfg.general.appEnabled = true
        activeCfg.finderEnhancer.enabled = true
        testModule.reload(with: activeCfg)
        expect(testModule.isRunning, "FinderEnhancerModule must report isRunning = true when enabled")
        if PermissionsManager.isProcessTrusted() {
            expect(testModule.isKeyTapInstalled, "Key tap must install when Accessibility is granted")
            expect(testModule.runsKeyTapOnBackgroundThreadForTesting, "FinderKeyInterceptor must run on a dedicated background thread & CFRunLoop")
        }

        // Master pause stops cleanly
        activeCfg.general.appEnabled = false
        testModule.reload(with: activeCfg)
        expect(!testModule.isRunning && !testModule.isKeyTapInstalled, "Master pause must stop FinderEnhancerModule and uninstall key tap")

        // Re-enable then disable cleanly
        activeCfg.general.appEnabled = true
        testModule.reload(with: activeCfg)
        expect(testModule.isRunning, "Master resume must restart enabled FinderEnhancerModule")
        testModule.stop()
        expect(!testModule.isRunning && !testModule.isKeyTapInstalled, "stop() must tear down FinderEnhancerModule cleanly")

        // DeveloperHealthChecks integration
        expect(
            ToolboxConfigSection.allCases.contains(.finderEnhancer),
            "ToolboxConfigSection must include .finderEnhancer"
        )
        expect(
            DeveloperEventCategory.allCases.contains(.finderEnhancer),
            "DeveloperEventCategory must include .finderEnhancer"
        )
    }

    // MARK: - Window Switcher Tests
}
