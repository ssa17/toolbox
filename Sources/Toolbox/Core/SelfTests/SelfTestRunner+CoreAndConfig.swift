import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testShortcutSpecTokensAndDisplaySpacing() {
        let shortcut = ShortcutSpec(key: "d", modifiers: [.command, .option, .shift])
        expect(shortcut.tokens == ["⌥", "⇧", "⌘", "D"], "ShortcutSpec.tokens order/content mismatch: \(shortcut.tokens)")
        expect(shortcut.displayString == "⌥ ⇧ ⌘ D", "ShortcutSpec.displayString spacing mismatch: \(shortcut.displayString)")
        expect(shortcut.carbonKeyCode != nil, "ShortcutSpec.carbonKeyCode should resolve 'd'")

        if let data = try? JSONEncoder().encode(shortcut),
           let decoded = try? JSONDecoder().decode(ShortcutSpec.self, from: data) {
            expect(decoded == shortcut, "ShortcutSpec Codable round-trip mismatch")
        } else {
            failures.append("ShortcutSpec Codable encode/decode failed")
        }

        // Unbound / empty spec
        expect(ShortcutSpec.none.isEmpty, "ShortcutSpec.none should be empty")
        expect(ShortcutSpec.none.tokens.isEmpty, "ShortcutSpec.none.tokens should be empty")
        expect(ShortcutSpec.none.displayString.isEmpty, "ShortcutSpec.none.displayString should be empty")
        expect(ShortcutSpec.none.carbonKeyCode == nil, "ShortcutSpec.none.carbonKeyCode should be nil")

        // Function key, arrow key, special glyph, and modifier normalization
        let fnKey = ShortcutSpec(key: "f5", modifiers: [])
        expect(fnKey.isFunctionKey, "f5 should be recognized as a function key")
        expect(fnKey.tokens == ["F5"], "Function key tokens mismatch: \(fnKey.tokens)")
        expect(fnKey.carbonKeyCode != nil, "ShortcutSpec.carbonKeyCode should resolve 'f5'")

        let arrowKey = ShortcutSpec(key: "up", modifiers: [.option, .control])
        expect(arrowKey.tokens == ["⌃", "⌥", "↑"], "Arrow key tokens mismatch: \(arrowKey.tokens)")
        expect(arrowKey.displayString == "⌃ ⌥ ↑", "Arrow key displayString mismatch: \(arrowKey.displayString)")
        expect(arrowKey.carbonKeyCode != nil, "ShortcutSpec.carbonKeyCode should resolve 'up'")

        let returnKey = ShortcutSpec(key: "return", modifiers: [.command])
        expect(returnKey.tokens == ["⌘", "↩"], "Return key tokens mismatch: \(returnKey.tokens)")

        let unnormalized = ShortcutSpec(key: "D", modifiers: [.command, .shift, .option, .command])
        expect(unnormalized == shortcut, "ShortcutSpec should normalize key case, modifier order, and duplicates")
    }
    static func testLegacyV1ConfigMigrationAndExtensions() {
        let legacyV1JSON = """
        {
          "version": 1,
          "dockMinimize": {
            "enabled": true,
            "hideInsteadOfMinimize": true,
            "excludedBundleIDs": ["com.apple.finder", "com.apple.Terminal"]
          },
          "clipboard": {
            "enabled": true,
            "maxItems": 42,
            "pasteAutomatically": false,
            "pollIntervalMs": 350
          },
          "extensions": {
            "my_plugin": { "threshold": 3.5, "active": true }
          }
        }
        """
        guard let data = legacyV1JSON.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: data) else {
            failures.append("Failed to decode legacy v1 JSON config")
            return
        }

        expect(decoded.dockMinimize.actionMode == .hideApp, "Legacy hideInsteadOfMinimize should migrate to .hideApp")
        expect(decoded.dockMinimize.excludedBundleIDs == ["com.apple.finder", "com.apple.Terminal"], "Excluded bundle IDs mismatch")
        expect(decoded.clipboard.maxItems == 42, "Clipboard maxItems mismatch")
        expect(!decoded.clipboard.pasteAutomatically, "Clipboard pasteAutomatically mismatch")
        expect(decoded.clipboard.shortcut == ShortcutSpec(key: "v", modifiers: [.control, .option, .command]), "Clipboard default shortcut mismatch")
        expect(decoded.clipboard.captureImages && decoded.clipboard.maxImageItems == 15 && decoded.clipboard.maxImageSizeMB == 20, "Legacy ClipboardConfig should receive image-history defaults")
        expect(decoded.extensions["my_plugin"] == .object(["threshold": .number(3.5), "active": .bool(true)]), "Extensions JSONValue mismatch")
    }
    static func testGeneralConfigDefaults() {
        let cfg = ToolboxConfig()
        expect(cfg.general.showInDock, "Toolbox should show in Dock by default")
        expect(cfg.general.showInMenuBar, "Toolbox should show in Menu Bar by default")
        expect(cfg.general.openDashboardOnDockClick, "Toolbox should reopen Dashboard on Dock click by default")
        expect(cfg.general.dockQuitBehavior == .closeWindow, "Dock Quit behavior should default to closeWindow")
        expect(cfg.keepAwake.shortcut == ShortcutSpec(key: "k", modifiers: [.control, .option, .command]), "KeepAwake default shortcut should be ⌃ ⌥ ⌘ K")
        expect(!cfg.screenOCR.enabled, "ScreenOCR should default to disabled (off by default)")
        expect(cfg.screenOCR.shortcut == ShortcutSpec(key: "0", modifiers: [.control, .option, .command]), "ScreenOCR default shortcut should be ⌃ ⌥ ⌘ 0")
        expect(!cfg.customCommands.enabled, "CustomCommands should default to disabled (off by default)")
        expect(!cfg.scrollDirection.enabled, "ScrollDirection should default to disabled (off by default)")
        expect(cfg.dockMinimize.excludedBundleIDs.isEmpty, "No apps should be excluded by default")
        expect(DockActionMode.allCases.contains(.sendToBack), "DockActionMode should include sendToBack")
        expect(cfg.clipboard.maxItems == 25, "Clipboard default maxItems should be 25")
        expect(cfg.clipboard.persistHistory, "Clipboard default persistHistory should be true")
        expect(cfg.clipboard.captureImages, "Clipboard image capture should default to true")
        expect(cfg.clipboard.maxImageItems == 15, "Clipboard default maxImageItems should be 15")
        expect(cfg.clipboard.maxImageSizeMB == 20, "Clipboard default maxImageSizeMB should be 20")
        expect(cfg.general.showModuleCardDetails, "Dashboard showModuleCardDetails should default to true")
        expect(cfg.general.textSize == .standard, "General textSize should default to .standard")

        expect(
            AppDelegate.shouldShowDashboardOnLaunch(
                openDashboardOnLaunch: true,
                didReopenAfterScreenGrant: false,
                screenGrantFromDashboard: false,
                didReopenAfterInputGrant: false,
                arguments: ["Toolbox"]
            ),
            "openDashboardOnLaunch=true should show Dashboard on normal launch"
        )
        expect(
            !AppDelegate.shouldShowDashboardOnLaunch(
                openDashboardOnLaunch: false,
                didReopenAfterScreenGrant: false,
                screenGrantFromDashboard: false,
                didReopenAfterInputGrant: false,
                arguments: ["Toolbox"]
            ),
            "openDashboardOnLaunch=false should suppress Dashboard on normal launch"
        )
#if DEBUG
        expect(
            !AppDelegate.shouldShowDashboardOnLaunch(
                openDashboardOnLaunch: true,
                didReopenAfterScreenGrant: false,
                screenGrantFromDashboard: false,
                didReopenAfterInputGrant: false,
                arguments: ["Toolbox", "--no-dashboard"]
            ),
            "--no-dashboard should override openDashboardOnLaunch in debug builds"
        )
        expect(
            !AppDelegate.shouldShowDashboardOnLaunch(
                openDashboardOnLaunch: false,
                didReopenAfterScreenGrant: true,
                screenGrantFromDashboard: true,
                didReopenAfterInputGrant: false,
                arguments: ["Toolbox", "--no-dashboard"]
            ),
            "--no-dashboard should override permission-reopen Dashboard focus in debug builds"
        )
#else
        expect(
            AppDelegate.shouldShowDashboardOnLaunch(
                openDashboardOnLaunch: true,
                didReopenAfterScreenGrant: false,
                screenGrantFromDashboard: false,
                didReopenAfterInputGrant: false,
                arguments: ["Toolbox", "--no-dashboard"]
            ),
            "Release builds should ignore --no-dashboard"
        )
#endif

        if let legacyGeneral = try? JSONDecoder().decode(GeneralConfig.self, from: Data("{}".utf8)) {
            expect(legacyGeneral.showModuleCardDetails, "Decoding legacy GeneralConfig without showModuleCardDetails should default to true")
            expect(legacyGeneral.textSize == .standard, "Decoding legacy GeneralConfig without textSize should default to .standard")
        } else {
            failures.append("Failed to decode legacy GeneralConfig")
        }

        var compactCfg = ToolboxConfig()
        compactCfg.general.showModuleCardDetails = false
        if let encoded = try? JSONEncoder().encode(compactCfg),
           let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: encoded) {
            expect(!decoded.general.showModuleCardDetails, "showModuleCardDetails=false should round-trip through Codable")
        } else {
            failures.append("ToolboxConfig Codable round-trip for showModuleCardDetails=false failed")
        }

        for size in AppTextSize.allCases {
            var sizeCfg = ToolboxConfig()
            sizeCfg.general.textSize = size
            if let encoded = try? JSONEncoder().encode(sizeCfg),
               let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: encoded) {
                expect(decoded.general.textSize == size, "textSize=\(size.rawValue) should round-trip through Codable")
            } else {
                failures.append("ToolboxConfig Codable round-trip for textSize=\(size.rawValue) failed")
            }
            expect(cfg.runtimeBehaviorEquals(sizeCfg), "runtimeBehaviorEquals should ignore general.textSize=\(size.rawValue)")
        }

        for preset in AppIconPreset.allCases {
            var iconCfg = ToolboxConfig()
            iconCfg.general.appIconPreset = preset
            iconCfg.general.appIconInlayStyle = .muted
            if let encoded = try? JSONEncoder().encode(iconCfg),
               let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: encoded) {
                expect(decoded.general.appIconPreset == preset, "appIconPreset=\(preset.rawValue) should round-trip through Codable")
                expect(decoded.general.appIconInlayStyle == .muted, "appIconInlayStyle should round-trip through Codable")
            } else {
                failures.append("ToolboxConfig Codable round-trip for appIconPreset=\(preset.rawValue) failed")
            }
            expect(cfg.runtimeBehaviorEquals(iconCfg), "runtimeBehaviorEquals should ignore general.appIconPreset=\(preset.rawValue) and appIconInlayStyle")
        }
        if let unknownData = "{\"general\":{\"appIconPreset\":\"unknown_future_preset\"}}".data(using: .utf8),
           let decodedUnknown = try? JSONDecoder().decode(ToolboxConfig.self, from: unknownData) {
            expect(decodedUnknown.general.appIconPreset == .toyoRed, "Unknown appIconPreset raw value should fall back to .toyoRed")
        } else {
            failures.append("ToolboxConfig decoding should gracefully handle unknown appIconPreset values")
        }

        for menuIconStyle in MenuBarIconStyle.allCases {
            var appearanceCfg = ToolboxConfig()
            appearanceCfg.general.appIconFollowsAppearance = true
            appearanceCfg.general.menuBarIconStyle = menuIconStyle
            if let encoded = try? JSONEncoder().encode(appearanceCfg),
               let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: encoded) {
                expect(decoded.general.appIconFollowsAppearance, "appIconFollowsAppearance=true should round-trip through Codable")
                expect(decoded.general.menuBarIconStyle == menuIconStyle, "menuBarIconStyle=\(menuIconStyle.rawValue) should round-trip through Codable")
            } else {
                failures.append("ToolboxConfig Codable round-trip for menuBarIconStyle=\(menuIconStyle.rawValue) failed")
            }
            expect(cfg.runtimeBehaviorEquals(appearanceCfg), "runtimeBehaviorEquals should ignore appIconFollowsAppearance and menuBarIconStyle")
        }

        for base in [CGFloat(10), CGFloat(12), CGFloat(13), CGFloat(15)] {
            let small = AppTextSize.small.scaledPointSize(base)
            let standard = AppTextSize.standard.scaledPointSize(base)
            let large = AppTextSize.large.scaledPointSize(base)
            let extraLarge = AppTextSize.extraLarge.scaledPointSize(base)
            expect(standard == base, "AppTextSize.standard.scaledPointSize(\(base)) must equal \(base), got \(standard)")
            expect(
                small < standard && standard < large && large < extraLarge,
                "AppTextSize.scaledPointSize(\(base)) must be strictly monotonic: \(small) < \(standard) < \(large) < \(extraLarge)"
            )
        }

        let previousTextSize = ConfigManager.shared.config.general.textSize
        defer { ConfigManager.shared.config.general.textSize = previousTextSize }

        func measureSampleTextSize(for textSize: AppTextSize) -> CGSize {
            ConfigManager.shared.config.general.textSize = textSize
            let hosting = NSHostingView(
                rootView: Text("Toolbox Readability Sample")
                    .toolboxFont(.body)
                    .toolboxDarkAppearance()
            )
            hosting.sizingOptions = [.intrinsicContentSize]
            hosting.layoutSubtreeIfNeeded()
            return hosting.fittingSize
        }

        let smallSample = measureSampleTextSize(for: .small)
        let standardSample = measureSampleTextSize(for: .standard)
        let largeSample = measureSampleTextSize(for: .large)
        let extraLargeSample = measureSampleTextSize(for: .extraLarge)
        expect(
            smallSample.width < standardSample.width
                && standardSample.width < largeSample.width
                && largeSample.width < extraLargeSample.width,
            "Live SwiftUI text width must scale across text sizes: \(smallSample.width) < \(standardSample.width) < \(largeSample.width) < \(extraLargeSample.width)"
        )
        expect(
            largeSample.height > standardSample.height,
            "Live SwiftUI text height must grow at .large: \(largeSample.height) > \(standardSample.height)"
        )

        ConfigManager.shared.config.general.textSize = .standard
        let standardToast = HUDToast.measuredSize(title: "Toolbox Readability Scaling Toast", symbol: "checkmark.circle.fill", tone: .success, style: .glass)
        ConfigManager.shared.config.general.textSize = .large
        let largeToast = HUDToast.measuredSize(title: "Toolbox Readability Scaling Toast", symbol: "checkmark.circle.fill", tone: .success, style: .glass)
        expect(
            largeToast.width > standardToast.width && largeToast.height > standardToast.height,
            "HUDToast size must scale at .large: standard=\(standardToast), large=\(largeToast)"
        )
        ConfigManager.shared.config.general.textSize = previousTextSize

        expect(cfg.runtimeBehaviorEquals(compactCfg), "runtimeBehaviorEquals should ignore showModuleCardDetails differences")
        var pausedCfg = cfg
        pausedCfg.general.appEnabled = false
        expect(!cfg.runtimeBehaviorEquals(pausedCfg), "runtimeBehaviorEquals should return false when general.appEnabled differs")
        var toggledModuleCfg = cfg
        toggledModuleCfg.dockMinimize.enabled.toggle()
        expect(!cfg.runtimeBehaviorEquals(toggledModuleCfg), "runtimeBehaviorEquals should return false when dockMinimize.enabled differs")

        expect(DashboardLayoutMetrics.columnCount(forAvailableWidth: 400) == 1, "400pt available width should use 1 column")
        expect(DashboardLayoutMetrics.columnCount(forAvailableWidth: 547) == 2, "547pt available width should use 2 columns")
        expect(DashboardLayoutMetrics.columnCount(forAvailableWidth: 667) == 2, "667pt available width should use 2 columns")
        expect(DashboardLayoutMetrics.columnCount(forAvailableWidth: 809) == 2, "809pt available width should use 2 columns")
        expect(DashboardLayoutMetrics.columnCount(forAvailableWidth: 810) == 3, "810pt available width should use 3 columns")
        expect(DashboardLayoutMetrics.columnCount(forAvailableWidth: 867) == 3, "867pt available width should use 3 columns")
        expect(DashboardLayoutMetrics.gridSpacing(showDetails: true) == 14, "Detailed grid spacing should be 14pt")
        expect(DashboardLayoutMetrics.gridSpacing(showDetails: false) == 18, "Compact grid spacing should be 18pt")
    }
    static func testNavigationHistoryAndPreservation() {
        let nav = NavigationState()
        expect(nav.selection == .dashboard, "Initial selection should be dashboard")
        expect(nav.isSidebarVisible, "Sidebar should start visible by default")
        nav.toggleSidebar()
        expect(!nav.isSidebarVisible, "Sidebar should collapse when toggled")
        nav.toggleSidebar()
        expect(nav.isSidebarVisible, "Sidebar should reopen when toggled again")
        expect(!nav.canGoBack, "Initial back history should be empty")
        expect(!nav.canGoForward, "Initial forward history should be empty")
        expect(nav.previousDestination == nil, "Initial previousDestination should be nil")
        expect(nav.nextDestination == nil, "Initial nextDestination should be nil")
        expect(nav.backHelpText == "Back (⌘[)", "Initial backHelpText mismatch: \(nav.backHelpText)")
        expect(nav.forwardHelpText == "Forward (⌘])", "Initial forwardHelpText mismatch: \(nav.forwardHelpText)")
        expect(!nav.goBack(), "goBack() at root with empty history should return false")
        expect(!nav.goForward(), "goForward() with empty forwardHistory should return false")

        nav.navigate(to: .module("clipboard"))
        expect(nav.previousDestination == .dashboard, "previousDestination after navigating from dashboard should be dashboard")
        expect(nav.backHelpText == "Back to Dashboard (⌘[)", "backHelpText mismatch: \(nav.backHelpText)")

        nav.navigate(to: .jsonConfig)
        expect(nav.canGoBack, "Should be able to go back after navigation")
        expect(!nav.canGoForward, "Forward history should be empty before going back")
        expect(nav.selection == .jsonConfig, "Current selection should be jsonConfig")
        expect(nav.previousDestination == .module("clipboard"), "previousDestination should be clipboard module")

        // Going back populates forwardHistory; a no-op navigate(to: current) must preserve it.
        expect(nav.goBack(), "goBack() from jsonConfig should return true")
        expect(nav.selection == .module("clipboard"), "Back should return to clipboard module")
        expect(nav.canGoForward, "Should be able to go forward after going back")
        expect(nav.nextDestination == .jsonConfig, "nextDestination should be jsonConfig")
        expect(nav.forwardHelpText == "Forward to JSON Config (⌘])", "forwardHelpText mismatch: \(nav.forwardHelpText)")

        nav.navigate(to: .module("clipboard"))
        expect(nav.canGoForward, "No-op navigate(to: current) must preserve forwardHistory")

        expect(nav.goForward(), "goForward() should return true when forwardHistory is non-empty")
        expect(nav.selection == .jsonConfig, "Forward should restore jsonConfig")
        expect(!nav.canGoForward, "Forward history should be empty after advancing to the end")

        expect(nav.goBack(), "goBack() should return true")
        expect(nav.goBack(), "Second goBack() should return true")
        expect(nav.selection == .dashboard, "Back should return to dashboard")
        expect(nav.canGoForward, "Forward history should have two entries after going back twice")
        expect(!nav.goBack(), "goBack() at dashboard with empty history should return false")

        // Branching navigation clears forwardHistory.
        nav.navigate(to: .settings)
        expect(!nav.canGoForward, "Navigating to a new branch must clear forwardHistory")

        // Clicking "< Back to Dashboard" appends to history so mouse Back can undo it.
        nav.navigate(to: .dashboard)
        expect(nav.selection == .dashboard, "Navigating to dashboard should set selection to dashboard")
        expect(nav.goBack(), "Back after returning to dashboard should undo back to settings")
        expect(nav.selection == .settings, "Back after returning to dashboard should restore settings")
        expect(nav.goForward(), "Forward should return to dashboard")
        expect(nav.selection == .dashboard, "Forward should restore dashboard")

        // History stack capping at 50 entries.
        nav.resetHistoryForTesting(selection: .dashboard)
        let capCycle: [SidebarDestination] = [.module("clipboard"), .settings, .jsonConfig, .support]
        for i in 0..<60 {
            nav.navigate(to: capCycle[i % capCycle.count])
        }
        expect(nav.history.count == 50, "History should be capped at 50 entries (got \(nav.history.count))")
        var backSteps = 0
        while nav.goBack() {
            backSteps += 1
            if backSteps > 60 { break }
        }
        // 50 steps pop the capped history stack, plus 1 implicit fallback step to .dashboard when the oldest retained entry is not .dashboard.
        expect(backSteps == 51, "Expected 51 back steps (50 history entries + implicit dashboard fallback, got \(backSteps))")
        expect(nav.selection == .dashboard, "Exhausting goBack() must end at dashboard")
        expect(nav.forwardHistory.count == 50, "Forward history should also cap at 50 entries (got \(nav.forwardHistory.count))")

        // Prune developer destinations across both stacks and deduplicate consecutive / top-matching entries.
        nav.resetHistoryForTesting(selection: .dashboard)
        nav.navigate(to: .settings)
        nav.navigate(to: .developer(.eventLog))
        nav.navigate(to: .settings)
        nav.navigate(to: .developer(.updateState))
        nav.navigate(to: .support)
        expect(nav.goBack(), "goBack() to developer(.updates) should succeed")
        expect(nav.selection == .developer(.updateState), "Expected selection to be developer(.updates)")
        nav.pruneDeveloperDestinations(fallback: .settings)
        expect(nav.selection == .settings, "pruneDeveloperDestinations should fall back to settings")
        expect(nav.history == [.dashboard], "Pruning should remove developer items and collapse duplicate settings entries (got \(nav.history))")
        expect(nav.forwardHistory == [.support], "Pruning should preserve valid forwardHistory (got \(nav.forwardHistory))")

        // Also check top-matching forwardHistory deduplication when fallback matches forward item.
        nav.resetHistoryForTesting(selection: .dashboard)
        nav.navigate(to: .developer(.updateState))
        nav.navigate(to: .settings)
        _ = nav.goBack()
        nav.pruneDeveloperDestinations(fallback: .settings)
        expect(nav.selection == .settings, "Selection should fall back to settings")
        expect(nav.forwardHistory.isEmpty, "Pruning should strip trailing forwardHistory matching fallback destination")

        // Static button & swipe direction mapping checks.
        expect(ToolboxWindow.navigationDirection(forOtherMouseButton: 2) == nil, "Middle mouse button (2) must not trigger navigation")
        expect(ToolboxWindow.navigationDirection(forOtherMouseButton: 3) == .back, "Mouse button 3 must map to back")
        expect(ToolboxWindow.navigationDirection(forOtherMouseButton: 4) == .forward, "Mouse button 4 must map to forward")
        expect(ToolboxWindow.navigationDirection(forOtherMouseButton: 5) == nil, "Mouse button 5 must not trigger navigation")
        expect(ToolboxWindow.navigationDirection(forSwipeDeltaX: 1.0) == .back, "Swipe deltaX > 0 must map to back")
        expect(ToolboxWindow.navigationDirection(forSwipeDeltaX: -1.0) == .forward, "Swipe deltaX < 0 must map to forward")
        expect(ToolboxWindow.navigationDirection(forSwipeDeltaX: 0.0) == nil, "Swipe deltaX == 0 must not trigger navigation")

        // End-to-end ToolboxWindow mouse side-button and keyboard equivalent dispatch.
        guard let win = MainWindowController.shared.ensureWindow() as? ToolboxWindow else {
            failures.append("MainWindowController.ensureWindow() must return a ToolboxWindow")
            return
        }
        let mainNav = MainWindowController.shared.navState
        let prevOnboarding = PermissionsManager.shared.isPresentingOnboardingModal
        defer {
            PermissionsManager.shared.isPresentingOnboardingModal = prevOnboarding
            win.makeFirstResponder(nil)
            mainNav.resetHistoryForTesting(selection: .dashboard)
        }

        mainNav.resetHistoryForTesting(selection: .dashboard)
        mainNav.navigate(to: .module("clipboard"))
        mainNav.navigate(to: .settings)

        func makeOtherMouseEvent(type: CGEventType, buttonNumber: Int64) -> NSEvent? {
            guard let cg = CGEvent(
                mouseEventSource: nil,
                mouseType: type,
                mouseCursorPosition: .zero,
                mouseButton: .center
            ) else { return nil }
            cg.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
            return NSEvent(cgEvent: cg)
        }

        if let backDown = makeOtherMouseEvent(type: .otherMouseDown, buttonNumber: 3),
           let backUp = makeOtherMouseEvent(type: .otherMouseUp, buttonNumber: 3) {
            expect(backDown.buttonNumber == 3, "Synthetic CGEvent otherMouseDown should preserve buttonNumber 3")
            win.sendEvent(backDown)
            win.sendEvent(backUp)
            expect(mainNav.selection == .module("clipboard"), "Mouse button 3 down+up must go back once to clipboard module")
        } else {
            failures.append("Failed to create synthetic mouse button 3 event")
        }

        if let middleDown = makeOtherMouseEvent(type: .otherMouseDown, buttonNumber: 2) {
            win.sendEvent(middleDown)
            expect(mainNav.selection == .module("clipboard"), "Middle mouse button (2) must not navigate")
        }

        if let forwardDown = makeOtherMouseEvent(type: .otherMouseDown, buttonNumber: 4),
           let forwardUp = makeOtherMouseEvent(type: .otherMouseUp, buttonNumber: 4) {
            expect(forwardDown.buttonNumber == 4, "Synthetic CGEvent otherMouseDown should preserve buttonNumber 4")
            win.sendEvent(forwardDown)
            win.sendEvent(forwardUp)
            expect(mainNav.selection == .settings, "Mouse button 4 down+up must go forward once to settings")
        } else {
            failures.append("Failed to create synthetic mouse button 4 event")
        }

        // Keyboard equivalents: ⌘ [, ⌘ ], ⌘ ←, ⌘ →
        if let cmdBack = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: win.windowNumber,
            context: nil,
            characters: "[",
            charactersIgnoringModifiers: "[",
            isARepeat: false,
            keyCode: 33
        ) {
            expect(win.performKeyEquivalent(with: cmdBack), "⌘ [ must be handled by ToolboxWindow")
            expect(mainNav.selection == .module("clipboard"), "⌘ [ must navigate back to clipboard")
        }
        if let cmdForward = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: win.windowNumber,
            context: nil,
            characters: "]",
            charactersIgnoringModifiers: "]",
            isARepeat: false,
            keyCode: 30
        ) {
            expect(win.performKeyEquivalent(with: cmdForward), "⌘ ] must be handled by ToolboxWindow")
            expect(mainNav.selection == .settings, "⌘ ] must navigate forward to settings")
        }

        let leftArrowStr = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        let rightArrowStr = String(UnicodeScalar(NSRightArrowFunctionKey)!)
        if let cmdLeft = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: win.windowNumber,
            context: nil,
            characters: leftArrowStr,
            charactersIgnoringModifiers: leftArrowStr,
            isARepeat: false,
            keyCode: 123
        ), let cmdRight = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: win.windowNumber,
            context: nil,
            characters: rightArrowStr,
            charactersIgnoringModifiers: rightArrowStr,
            isARepeat: false,
            keyCode: 124
        ) {
            expect(win.performKeyEquivalent(with: cmdLeft), "⌘ ← must be handled when no text editor is focused")
            expect(mainNav.selection == .module("clipboard"), "⌘ ← must navigate back")
            expect(win.performKeyEquivalent(with: cmdRight), "⌘ → must be handled when no text editor is focused")
            expect(mainNav.selection == .settings, "⌘ → must navigate forward")

            // While an NSTextView is firstResponder, ⌘ ← / ⌘ → must NOT navigate (preserve cursor jump to line start/end).
            let tempTextView = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 40))
            win.contentView?.addSubview(tempTextView)
            win.makeFirstResponder(tempTextView)
            expect(win.firstResponder === tempTextView, "Temporary NSTextView should become firstResponder")
            _ = win.performKeyEquivalent(with: cmdLeft)
            expect(mainNav.selection == .settings, "⌘ ← must NOT hijack line-start cursor movement inside NSTextView")
            _ = win.performKeyEquivalent(with: cmdRight)
            expect(mainNav.selection == .settings, "⌘ → must NOT hijack line-end cursor movement inside NSTextView")

            // ⌘ [ must still navigate back even while NSTextView is focused, committing responder cleanly.
            if let cmdBackInText = NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: .command,
                timestamp: 0,
                windowNumber: win.windowNumber,
                context: nil,
                characters: "[",
                charactersIgnoringModifiers: "[",
                isARepeat: false,
                keyCode: 33
            ) {
                expect(win.performKeyEquivalent(with: cmdBackInText), "⌘ [ should still navigate when NSTextView is focused")
                expect(mainNav.selection == .module("clipboard"), "⌘ [ should navigate back from NSTextView")
                expect(!(win.firstResponder is NSText), "Navigation should clear active text responder")
            }
            tempTextView.removeFromSuperview()
        }

        // Onboarding modal guard: mouse side buttons and keyboard shortcuts must not navigate while onboarding modal is shown.
        PermissionsManager.shared.isPresentingOnboardingModal = true
        let selectionBeforeModal = mainNav.selection
        let historyBeforeModal = mainNav.history
        let forwardBeforeModal = mainNav.forwardHistory
        if let backDown = makeOtherMouseEvent(type: .otherMouseDown, buttonNumber: 3),
           let forwardDown = makeOtherMouseEvent(type: .otherMouseDown, buttonNumber: 4) {
            win.sendEvent(backDown)
            win.sendEvent(forwardDown)
            expect(mainNav.selection == selectionBeforeModal, "Mouse Back/Forward must not navigate while onboarding modal is presented")
            expect(mainNav.history == historyBeforeModal && mainNav.forwardHistory == forwardBeforeModal,
                   "Mouse Back/Forward must not mutate navigation stacks while onboarding modal is presented")
        }
        if let cmdBack = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: win.windowNumber,
            context: nil,
            characters: "[",
            charactersIgnoringModifiers: "[",
            isARepeat: false,
            keyCode: 33
        ), let cmdForward = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: win.windowNumber,
            context: nil,
            characters: "]",
            charactersIgnoringModifiers: "]",
            isARepeat: false,
            keyCode: 30
        ) {
            _ = win.performKeyEquivalent(with: cmdBack)
            expect(mainNav.selection == selectionBeforeModal, "⌘ [ must not navigate while onboarding modal is presented")
            _ = win.performKeyEquivalent(with: cmdForward)
            expect(mainNav.selection == selectionBeforeModal, "⌘ ] must not navigate while onboarding modal is presented")
            expect(mainNav.history == historyBeforeModal && mainNav.forwardHistory == forwardBeforeModal,
                   "Keyboard shortcuts must not mutate navigation stacks while onboarding modal is presented")
        }
        if let cmdLeft = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: win.windowNumber,
            context: nil,
            characters: leftArrowStr,
            charactersIgnoringModifiers: leftArrowStr,
            isARepeat: false,
            keyCode: 123
        ), let cmdRight = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: win.windowNumber,
            context: nil,
            characters: rightArrowStr,
            charactersIgnoringModifiers: rightArrowStr,
            isARepeat: false,
            keyCode: 124
        ) {
            expect(!win.performKeyEquivalent(with: cmdLeft), "⌘ ← must not navigate while onboarding modal is presented")
            expect(!win.performKeyEquivalent(with: cmdRight), "⌘ → must not navigate while onboarding modal is presented")
            expect(mainNav.selection == selectionBeforeModal, "⌘ ← / ⌘ → must leave selection unchanged during onboarding modal")
        }
    }
    static func testHotKeyManagerRegistrationAndUnregistration() {
        let manager = HotKeyManager.shared
        let shortcut = ShortcutSpec(key: "j", modifiers: [.command, .option, .shift])
        let registered = manager.register(name: "selftest.hotkey", shortcut: shortcut) {}
        expect(registered, "HotKeyManager failed to register test shortcut")
        expect(manager.isRegistered(name: "selftest.hotkey"), "HotKeyManager should report registered")
        expect(manager.registrationErrors["selftest.hotkey"] == nil, "Unexpected registration error")

        manager.unregister(name: "selftest.hotkey")
        expect(!manager.isRegistered(name: "selftest.hotkey"), "HotKeyManager should unregister cleanly")

        let emptyRegistered = manager.register(name: "selftest.empty", shortcut: .none) {}
        expect(emptyRegistered && !manager.isRegistered(name: "selftest.empty"), "Registering .none should cleanly leave hotkey unregistered")
        expect(manager.registrationErrors["selftest.empty"] == nil, "Registering .none should not produce an error")

        let suspendOk = manager.register(name: "selftest.suspend", shortcut: shortcut) {}
        expect(suspendOk, "HotKeyManager failed to register suspend test shortcut")
        expect(manager.registeredShortcut(forName: "selftest.suspend") == shortcut, "registeredShortcut(forName:) must return registered shortcut")
        manager.setSuspendedForRecording(true)
        expect(manager.isSuspendedForRecording, "HotKeyManager should report suspended for recording")
        expect(HotKeyManager.isSuspendedForRecordingSnapshot(), "isSuspendedForRecordingSnapshot must reflect active recording suspension")
        expect(manager.isRegistered(name: "selftest.suspend"), "Suspended registration should remain tracked by name")
        manager.setSuspendedForRecording(false)
        expect(!manager.isSuspendedForRecording, "HotKeyManager should resume after recording")
        expect(!HotKeyManager.isSuspendedForRecordingSnapshot(), "isSuspendedForRecordingSnapshot must clear after recording")
        expect(manager.isRegistered(name: "selftest.suspend"), "Resumed registration should remain active")
        manager.unregister(name: "selftest.suspend")
        expect(manager.registeredShortcut(forName: "selftest.suspend") == nil, "registeredShortcut(forName:) must be nil after unregister")

        // ShortcutRecorderCoordinator Hyper Key modifier merging & live feedback
        let mergedOnlyHyper = ShortcutRecorderCoordinator.mergedModifiers(
            eventFlags: [],
            hyperKeyFlags: [.maskControl, .maskAlternate, .maskCommand]
        )
        expect(
            mergedOnlyHyper == [.control, .option, .command],
            "mergedModifiers must reflect held Hyper Key modifiers (got \(mergedOnlyHyper))"
        )
        let mergedPhysicalAndHyper = ShortcutRecorderCoordinator.mergedModifiers(
            eventFlags: [.shift],
            hyperKeyFlags: [.maskControl, .maskAlternate, .maskCommand]
        )
        expect(
            mergedPhysicalAndHyper == [.control, .option, .shift, .command],
            "mergedModifiers must canonically merge physical Shift with Hyper Key flags (got \(mergedPhysicalAndHyper))"
        )
        let recorderCoord = ShortcutRecorderCoordinator.shared
        recorderCoord.stopRecording()
        recorderCoord.handleHyperKeyModifiersChanged([.maskControl, .maskAlternate, .maskCommand])
        expect(
            recorderCoord.heldModifiers.isEmpty,
            "handleHyperKeyModifiersChanged must be a no-op when no recorder is active"
        )
        recorderCoord.beginRecording(
            id: "selftest.recorder",
            anchorButtonFrameInWindow: { nil },
            onCapture: { _ in }
        )
        let expectedHeldWithHyper = ShortcutRecorderCoordinator.mergedModifiers(
            eventFlags: NSEvent.modifierFlags,
            hyperKeyFlags: [.maskControl, .maskAlternate, .maskCommand]
        )
        recorderCoord.handleHyperKeyModifiersChanged([.maskControl, .maskAlternate, .maskCommand])
        expect(
            recorderCoord.heldModifiers == expectedHeldWithHyper
                && recorderCoord.heldModifiers.contains(.control)
                && recorderCoord.heldModifiers.contains(.option)
                && recorderCoord.heldModifiers.contains(.command),
            "handleHyperKeyModifiersChanged must update heldModifiers live while recording (got \(recorderCoord.heldModifiers))"
        )
        recorderCoord.handleHyperKeyModifiersChanged([])
        expect(
            recorderCoord.heldModifiers == KeyModifier.from(eventFlags: NSEvent.modifierFlags),
            "handleHyperKeyModifiersChanged must clear Hyper Key modifiers on release"
        )
        recorderCoord.stopRecording(ifID: "selftest.recorder")

        var cfg = ToolboxConfig()
        cfg.clipboard.enabled = true
        cfg.keepAwake.shortcut = cfg.clipboard.shortcut
        let conflict = manager.inAppConflictDescription(
            for: cfg.keepAwake.shortcut,
            excludingSourceID: "keep_awake",
            in: cfg
        )
        expect(conflict != nil, "inAppConflictDescription should detect KeepAwake vs Clipboard collision")

        manager.clearConflictingShortcuts(
            matching: cfg.keepAwake.shortcut,
            excludingSourceID: "keep_awake",
            in: &cfg
        )
        expect(cfg.clipboard.shortcut.isEmpty, "clearConflictingShortcuts should unbind colliding Clipboard shortcut")
        expect(!cfg.keepAwake.shortcut.isEmpty, "clearConflictingShortcuts must preserve excluded KeepAwake shortcut")
        expect(
            manager.inAppConflictDescription(for: cfg.keepAwake.shortcut, excludingSourceID: "keep_awake", in: cfg) == nil,
            "Conflict should be cleared after clearConflictingShortcuts"
        )

        let scrollShortcut = ShortcutSpec(key: "s", modifiers: [.command, .option])
        cfg.scrollDirection.shortcut = scrollShortcut
        cfg.dockMinimize.shortcut = scrollShortcut
        expect(
            manager.inAppConflictDescription(for: scrollShortcut, excludingSourceID: "scroll_direction", in: cfg) != nil,
            "inAppConflictDescription should detect ScrollDirection vs DockMinimize collision"
        )
        manager.clearConflictingShortcuts(matching: scrollShortcut, excludingSourceID: "scroll_direction", in: &cfg)
        expect(cfg.dockMinimize.shortcut.isEmpty, "clearConflictingShortcuts should clear colliding DockMinimize shortcut")
    }
    static func testCustomCommandsShellExecution() {
        let res = CustomCommandsModule.executeShellSync("echo toolbox_ok")
        expect(res.exitCode == 0, "Shell command exitCode should be 0")
        expect(res.output == "toolbox_ok", "Shell command output mismatch: \(res.output)")
    }
    static func testModuleRegistryAndSettingsViews() {
        let registry = ModuleRegistry.shared
        let ids = registry.modules.map(\.id)
        expect(Set(ids).count == ids.count, "ModuleRegistry IDs must be unique")
        expect(ids.count >= 4, "Expected at least 4 built-in modules")
        for module in registry.modules {
            expect(!module.name.isEmpty, "Module \(module.id) name must not be empty")
            expect(NSImage(systemSymbolName: module.symbolName, accessibilityDescription: nil) != nil,
                   "Module \(module.id) symbol \(module.symbolName) must exist on macOS")
            _ = module.makeSettingsView()
        }
        let uiSymbols = [
            "eye.slash.fill", "square.2.layers.3d.bottom.filled", "rectangle.compress.vertical",
            "rectangle.stack.badge.minus", "rectangle.badge.minus", "cursorarrow.click", "cursorarrow.click.2",
            "arrow.up.right.square", "bolt.fill", "gauge.medium", "leaf.fill",
            "slider.horizontal.3", "rectangle", "rectangle.expand.vertical", "aspectratio",
            "hand.raised.circle.fill", "bolt.slash.circle.fill", "bolt.shield.fill",
            "cursorarrow.motionlines", "battery.100.bolt", "timer", "timer.circle.fill", "timer.circle", "key.fill", "checkmark.shield.fill",
            "escape", "power", "hand.draw", "mic.fill", "chevron.down", "chevron.up",
            "doc.on.doc", "arrow.uturn.backward", "arrow.clockwise", "text.alignleft",
            "text.viewfinder", "qrcode", "hands.clap.fill", "sparkles",
            "terminal", "app.badge", "globe", "doc.on.clipboard", "computermouse",
            "rectangle.and.hand.point.up.left", "macwindow.on.rectangle", "macwindow",
            "list.bullet.indent", "curlybraces", "gearshape.fill",
            "folder.badge.gearshape", "scissors", "lock.shield", "waveform.path.ecg",
            "checkmark.shield", "nosign", "rectangle.stack", "list.bullet",
            "square.grid.2x2", "magnifyingglass", "minus.circle", "eye.slash",
            "xmark.circle", "app.dashed", "rectangle.split.3x1",
            "capslock.fill", "chevron.down", "record.circle"
        ]
        for sym in uiSymbols {
            expect(NSImage(systemSymbolName: sym, accessibilityDescription: nil) != nil,
                   "UI symbol \(sym) must exist on macOS")
        }
    }
    static func testShortcutModifierLevelMapping() {
        // Basic = the Toolbox chord (⌃⌥⌘); Advanced = Hyper + Shift (⇧⌃⌥⌘).
        expect(ShortcutModifierLevel.level(for: [.control, .option, .command]) == .basic,
               "⌃⌥⌘ should map to Basic")
        expect(ShortcutModifierLevel.level(for: [.control, .option, .shift, .command]) == .advanced,
               "⇧⌃⌥⌘ should map to Advanced")
        // Order of the modifier array must not matter.
        expect(ShortcutModifierLevel.level(for: [.command, .control, .option]) == .basic,
               "Modifier array order should not affect Basic detection")
        expect(ShortcutModifierLevel.level(for: [.shift, .command, .control, .option]) == .advanced,
               "Modifier array order should not affect Advanced detection")
        // Anything else is Custom and must never be rewritten silently.
        expect(ShortcutModifierLevel.level(for: [.shift, .command]) == .custom,
               "⇧⌘ should map to Custom")
        expect(ShortcutModifierLevel.level(for: [.command]) == .custom,
               "⌘ alone should map to Custom")
        expect(ShortcutModifierLevel.level(for: []) == .custom,
               "No modifiers should map to Custom")
        expect(ShortcutModifierLevel.level(for: [.option, .command]) == .custom,
               "⌥⌘ should map to Custom")
        // Level chords are stable.
        expect(ShortcutModifierLevel.basic.modifiers == [.control, .option, .command],
               "Basic chord mismatch: \(ShortcutModifierLevel.basic.modifiers)")
        expect(ShortcutModifierLevel.advanced.modifiers == [.control, .option, .shift, .command],
               "Advanced chord mismatch: \(ShortcutModifierLevel.advanced.modifiers)")
        expect(ShortcutModifierLevel.custom.modifiers.isEmpty,
               "Custom level should carry no preset modifiers")
        // Applying a level keeps the recorded key.
        let spec = ShortcutSpec(key: "v", modifiers: [.shift, .command])
        let asBasic = ShortcutSpec(key: spec.key, modifiers: ShortcutModifierLevel.basic.modifiers)
        expect(asBasic.key == "v", "Level switch should preserve the key")
        expect(ShortcutModifierLevel.level(for: asBasic.modifiers) == .basic,
               "Rewritten spec should re-derive as Basic")
    }

    static func testShortcutCatalogZeroDefaultCollisionsAndConflicts() {
        let defaults = ToolboxConfig()
        let descriptors = ShortcutCatalog.descriptors(in: defaults)
        expect(!descriptors.isEmpty, "ShortcutCatalog must expose descriptors")

        var seenBySpec: [ShortcutSpec: [String]] = [:]
        for descriptor in descriptors {
            let spec = descriptor.read(defaults)
            guard !spec.isEmpty else { continue }
            seenBySpec[spec, default: []].append(descriptor.id)
        }
        let collisions = seenBySpec.filter { $0.value.count > 1 }
        expect(
            collisions.isEmpty,
            "Default Toolbox shortcuts must have zero collisions (found: \(collisions))"
        )

        var cfg = ToolboxConfig()
        cfg.portKiller.enabled = true
        cfg.clipboard.enabled = true
        cfg.clipboard.shortcut = cfg.portKiller.shortcut
        let conflictIDs = ShortcutCatalog.activeConflictDescriptorIDs(in: cfg, hotKeyManager: HotKeyManager.shared)
        expect(
            conflictIDs.contains("clipboard") && conflictIDs.contains("port_killer"),
            "activeConflictDescriptorIDs must flag both colliding active modules (got: \(conflictIDs))"
        )

        ShortcutCatalog.clearConflictingShortcuts(
            matching: cfg.portKiller.shortcut,
            excludingSourceID: "port_killer",
            in: &cfg
        )
        expect(cfg.clipboard.shortcut.isEmpty, "ShortcutCatalog.clearConflictingShortcuts must unbind colliding Clipboard shortcut")
        expect(!cfg.portKiller.shortcut.isEmpty, "ShortcutCatalog.clearConflictingShortcuts must preserve excluded Port Killer shortcut")

        cfg.portKiller.shortcut = ShortcutSpec(key: "j", modifiers: [.control, .option, .command])
        cfg.windowSnapper.hotKeys.leftHalf = ShortcutSpec(key: "h", modifiers: [.control, .option, .command])
        ShortcutCatalog.resetShortcutsToDefaults(in: &cfg)
        expect(cfg.portKiller.shortcut == PortKillerConfig().shortcut, "resetShortcutsToDefaults must restore Port Killer shortcut")
        expect(cfg.windowSnapper.hotKeys.leftHalf == WindowSnapperHotKeys.toolboxSafe.leftHalf, "resetShortcutsToDefaults must restore Window Snapper leftHalf")
        expect(cfg.portKiller.enabled && cfg.clipboard.enabled, "resetShortcutsToDefaults must preserve non-shortcut flags")
    }

    static func testShortcutPickerCatalogAndConflicts() {
        expect(
            ShortcutPickerCatalog.preferredInitialChord(for: .none) == .basic,
            "Unassigned shortcut should default picker chord to Basic"
        )
        expect(
            ShortcutPickerCatalog.preferredInitialChord(for: ShortcutSpec(key: "v", modifiers: [.control, .option, .command])) == .basic,
            "⌃⌥⌘ shortcut should default picker chord to Basic"
        )
        expect(
            ShortcutPickerCatalog.preferredInitialChord(for: ShortcutSpec(key: "v", modifiers: [.control, .option, .shift, .command])) == .advanced,
            "⇧⌃⌥⌘ shortcut should default picker chord to Advanced"
        )
        expect(
            ShortcutPickerCatalog.preferredInitialChord(for: ShortcutSpec(key: "v", modifiers: [.command, .shift])) == .basic,
            "Custom chord shortcut should fall back to Basic in picker"
        )

        var cfg = ToolboxConfig()
        cfg.clipboard.enabled = true
        cfg.clipboard.shortcut = ShortcutSpec(key: "v", modifiers: [.control, .option, .command])
        cfg.portKiller.enabled = true
        cfg.portKiller.shortcut = ShortcutSpec(key: "p", modifiers: [.control, .option, .command])

        let usageExcludingPortKiller = ShortcutPickerCatalog.keyUsageMap(
            for: .basic,
            excludingSourceID: "port_killer",
            in: cfg,
        )
        expect(
            usageExcludingPortKiller["v"] == .inApp("Clipboard History"),
            "keyUsageMap must flag Clipboard History on 'v' when inspecting from Port Killer (got: \(String(describing: usageExcludingPortKiller["v"])))"
        )
        expect(
            usageExcludingPortKiller["p"] == nil,
            "keyUsageMap must exclude the caller's own sourceID ('port_killer') from 'p' (got: \(String(describing: usageExcludingPortKiller["p"])))"
        )

        let usageExcludingNothing = ShortcutPickerCatalog.keyUsageMap(
            for: .basic,
            excludingSourceID: nil,
            in: cfg,
        )
        expect(
            usageExcludingNothing["p"] == .inApp("Port Killer"),
            "keyUsageMap without exclusion must flag Port Killer on 'p'"
        )

        if let (spec, desc) = HotKeyManager.wellKnownSystemShortcuts.first(where: {
            ShortcutModifierLevel.level(for: $0.key.modifiers) == .basic
                && ShortcutPickerCatalog.allGridKeys.contains($0.key.key)
        }) {
            let cleanCfg = ToolboxConfig()
            let sysUsage = ShortcutPickerCatalog.keyUsageMap(
                for: .basic,
                excludingSourceID: nil,
                in: cleanCfg,
            )
            if case .system(let actualDesc) = sysUsage[spec.key] {
                expect(actualDesc == desc, "System shortcut description mismatch on '\(spec.key)'")
            } else {
                // Only fail if no active Toolbox module already occupies that key
                let occupiedByApp = ShortcutCatalog.descriptors(in: cleanCfg).contains {
                    $0.participatesInConflicts(cleanCfg, nil) && $0.read(cleanCfg) == spec
                }
                expect(occupiedByApp, "Expected system shortcut '\(spec.key)' to be flagged in keyUsageMap")
            }
        }
    }
}
