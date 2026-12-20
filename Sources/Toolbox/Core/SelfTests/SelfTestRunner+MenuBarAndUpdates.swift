import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testMasterTogglePauseResumeAndInstantPopover() {
        var cfg = ToolboxConfig()
        expect(cfg.general.appEnabled, "GeneralConfig.appEnabled should default to true")

        let registry = ModuleRegistry.shared
        cfg.general.appEnabled = true
        registry.reloadAll(with: cfg)
        expect(registry.clipboard.isRunning == cfg.clipboard.enabled, "Registry reloadAll active state mismatch")

        cfg.general.appEnabled = false
        registry.reloadAll(with: cfg)
        for module in registry.modules {
            expect(!module.isRunning, "Module \(module.id) must stop when general.appEnabled is false")
            if module.isEnabled(in: cfg) {
                expect(module.statusText(in: cfg, accessibilityGranted: true) == "Paused", "Enabled module \(module.id) statusText should be Paused when appEnabled is false")
            }
        }
        expect(!cfg.keepAwake.shortcut.isEmpty, "KeepAwake shortcut must stay preserved while paused")

        let menuBar = MenuBarController()
        menuBar.setVisible(true, isActive: true)
        expect(menuBar.attachedMenuForTesting == nil, "NSStatusItem must not attach NSMenu so macOS 26 does not auto-cancel tracking while inactive")
        expect(menuBar.statusButtonForTesting?.action != nil, "NSStatusItem button must handle clicks to toggle popover")
        expect(menuBar.pointerCursorViewCountForTesting >= 10, "Menu bar interactive controls must attach PointerCursorNSView overlays (found \(menuBar.pointerCursorViewCountForTesting))")
        menuBar.showPopoverForTesting()
        expect(menuBar.isPopoverVisibleForTesting, "showPopoverForTesting must display the status bar popover")
        expect(menuBar.popoverPanelForTesting?.styleMask.contains(.nonactivatingPanel) == true, "Status bar popover panel must use .nonactivatingPanel")
        expect(menuBar.visualEffectMaterialForTesting == .windowBackground, "Status bar popover must use high-legibility .windowBackground material instead of thin .popover glass")
        expect(menuBar.popoverPanelForTesting?.hidesOnDeactivate == false, "Status bar popover panel must stay open when Toolbox is inactive")
        expect(menuBar.popoverPanelForTesting?.canBecomeKey == false, "Status bar popover panel must refuse key status so it never activates Toolbox or raises a background Dashboard")
        expect(menuBar.popoverPanelForTesting?.canBecomeMain == false, "Status bar popover panel must never become main window")
        expect(menuBar.popoverPanelForTesting?.becomesKeyOnlyIfNeeded == true, "Status bar popover panel must set becomesKeyOnlyIfNeeded = true")
        expect(menuBar.popoverPanelForTesting?.isKeyWindow == false, "Showing the status bar popover must not make it key window")
        expect(!NSApp.isActive, "Showing the status bar popover must not activate Toolbox")
        expect(menuBar.popoverPanelForTesting?.contentView?.acceptsFirstMouse(for: nil) == true, "Status bar popover chrome view must accept first mouse while non-key")
        expect(
            menuBar.popoverPanelForTesting?.contentView?.subviews.first?.acceptsFirstMouse(for: nil) == true,
            "Status bar popover PointerCursorHostingView must accept first mouse so buttons work on first click while non-key"
        )

        let savedMenuBarConfig = ConfigManager.shared.config
        ConfigManager.shared.config.callControls.enabled = true
        ConfigManager.shared.config.general.showQuickActionsInMenuBar = true
        ConfigManager.shared.config.general.appEnabled = true
        registry.reloadAll(with: ConfigManager.shared.config)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        menuBar.refreshHostedViewSizeForTesting()
        let activeHeight = menuBar.popoverPanelForTesting?.frame.height ?? 0
        let activePointerCount = menuBar.pointerCursorViewCountForTesting

        ConfigManager.shared.config.general.appEnabled = false
        registry.reloadAll(with: ConfigManager.shared.config)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        menuBar.refreshHostedViewSizeForTesting()
        let pausedHeight = menuBar.popoverPanelForTesting?.frame.height ?? 0
        let pausedPointerCount = menuBar.pointerCursorViewCountForTesting

        expect(
            abs(activeHeight - pausedHeight) <= 1,
            "Status bar popover height must not jump when toggling Toolbox on/off (active=\(activeHeight), paused=\(pausedHeight))"
        )
        expect(
            pausedPointerCount < activePointerCount,
            "Paused module rows and quick actions must drop PointerCursorNSView overlays (active=\(activePointerCount), paused=\(pausedPointerCount))"
        )
        expect(
            pausedPointerCount >= 4,
            "Header, master toggle, and footer controls must retain pointer cursor overlays while paused (found \(pausedPointerCount))"
        )

        ConfigManager.shared.config = savedMenuBarConfig
        registry.reloadAll(with: savedMenuBarConfig)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        menuBar.refreshHostedViewSizeForTesting()

        // Section visibility predicate matrix tests
        var visConfig = ToolboxConfig()
        // The matrix exercises the Call Controls quick actions, so keep the row visible.
        visConfig.general.setModuleVisibleInMenuBar("call_controls", visible: true)
        visConfig.general.showQuickActionsInMenuBar = false
        visConfig.general.showQuickCommandsInMenuBar = true
        visConfig.callControls.enabled = false
        visConfig.customCommands.enabled = false
        visConfig.customCommands.commands = [
            CustomCommand(
                id: "cmd-test",
                name: "Test Command",
                enabled: true,
                shortcut: .none,
                kind: .shell,
                payload: "echo hi"
            )
        ]
        visConfig.windowSnapper.enabled = false
        visConfig.windowSnapper.profiles = [
            WorkspaceProfile(id: "prof-test", name: "Ultra Wide Coding & Documentation Workspace")
        ]
        let visAllOff = MenuBarPopoverSectionVisibility.evaluate(for: visConfig)
        expect(!visAllOff.hasAnyActions && !visAllOff.showGapAfterQuickActions && !visAllOff.showGapAfterQuickCommands, "All sections disabled must report no visible actions or gaps")

        visConfig.general.showQuickActionsInMenuBar = true
        visConfig.callControls.enabled = true
        let visQuickAndCall = MenuBarPopoverSectionVisibility.evaluate(for: visConfig)
        expect(visQuickAndCall.showQuickActions && visQuickAndCall.showCallControlsActions && visQuickAndCall.showCallControlsPill, "Enabled Quick Actions + Call Controls must expose row and pill")
        expect(visQuickAndCall.hasAnyActions && !visQuickAndCall.showGapAfterQuickActions && !visQuickAndCall.showGapAfterQuickCommands, "Quick Actions alone must not insert trailing section gaps")

        visConfig.general.showQuickActionsInMenuBar = false
        let visQuickHiddenWithCallOn = MenuBarPopoverSectionVisibility.evaluate(for: visConfig)
        expect(!visQuickHiddenWithCallOn.showQuickActions && !visQuickHiddenWithCallOn.showCallControlsActions && visQuickHiddenWithCallOn.showCallControlsPill, "Call Controls quick actions must stay hidden when Quick Actions bar is off while keeping row pill")

        visConfig.general.showQuickActionsInMenuBar = true
        visConfig.customCommands.enabled = true
        visConfig.windowSnapper.enabled = true
        let visAllOn = MenuBarPopoverSectionVisibility.evaluate(for: visConfig)
        expect(visAllOn.showQuickCommands && visAllOn.showWindowProfiles && visAllOn.showGapAfterQuickActions && visAllOn.showGapAfterQuickCommands, "Quick Actions + Quick Commands + Window Profiles must enable both inter-section gaps")

        visConfig.customCommands.commands[0].enabled = false
        let visInactiveCmd = MenuBarPopoverSectionVisibility.evaluate(for: visConfig)
        expect(!visInactiveCmd.showQuickCommands && visInactiveCmd.showGapAfterQuickActions && !visInactiveCmd.showGapAfterQuickCommands, "Disabled/empty custom commands must hide Quick Commands and keep Quick Actions -> Profiles gap")

        visConfig.customCommands.commands[0].enabled = true
        visConfig.general.showQuickActionsInMenuBar = false
        let visCmdAndProfiles = MenuBarPopoverSectionVisibility.evaluate(for: visConfig)
        expect(!visCmdAndProfiles.showGapAfterQuickActions && visCmdAndProfiles.showGapAfterQuickCommands, "Quick Commands + Window Profiles without Quick Actions must only enable second gap")

        // EaseInOut curve boundaries & monotonicity
        expect(abs(MenuBarPopoverLayoutAnimator.easeInOut(0) - 0) < 0.0001, "easeInOut(0) must be 0")
        expect(abs(MenuBarPopoverLayoutAnimator.easeInOut(0.5) - 0.5) < 0.0001, "easeInOut(0.5) must be 0.5")
        expect(abs(MenuBarPopoverLayoutAnimator.easeInOut(1) - 1) < 0.0001, "easeInOut(1) must be 1")
        let e25 = MenuBarPopoverLayoutAnimator.easeInOut(0.25)
        let e75 = MenuBarPopoverLayoutAnimator.easeInOut(0.75)
        expect(e25 > 0 && e25 < 0.5 && 0.5 < e75 && e75 < 1.0, "easeInOut must be strictly monotonic on [0, 1]")

        // Live MenuBarController synchronized collapse/expand & top-edge anchoring tests
        menuBar.hidePopoverForTesting()
        var animTestConfig = savedMenuBarConfig
        animTestConfig.general.appEnabled = true
        animTestConfig.general.showQuickActionsInMenuBar = true
        animTestConfig.general.showQuickCommandsInMenuBar = true
        animTestConfig.general.menuBarHiddenModules = ["dock_minimize", "clipboard", "port_killer", "screen_ocr"]
        animTestConfig.callControls.enabled = true
        animTestConfig.customCommands.enabled = true
        animTestConfig.customCommands.commands = [
            CustomCommand(
                id: "anim-cmd-1",
                name: "Run Smoke Test With Very Long Name That Must Truncate Cleanly",
                enabled: true,
                shortcut: ShortcutSpec(key: "r", modifiers: [.command, .option]),
                kind: .shell,
                payload: "echo ok"
            )
        ]
        animTestConfig.windowSnapper.enabled = true
        animTestConfig.windowSnapper.profiles = [
            WorkspaceProfile(
                id: "anim-prof-1",
                name: "Ultra Wide Coding & Documentation Workspace",
                shortcut: ShortcutSpec(key: "1", modifiers: [.command, .option])
            )
        ]
        animTestConfig.windowSnapper.activeProfileID = "anim-prof-1"
        ConfigManager.shared.config = animTestConfig
        menuBar.layoutAnimatorForTesting.reduceMotionOverrideForTesting = false
        menuBar.showPopoverForTesting()

        let initialTopY = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let expandedHeight = menuBar.popoverPanelForTesting?.frame.height ?? 0
        expect(expandedHeight > 300, "Expanded menu bar popover must have non-trivial height (got \(expandedHeight))")

        // Toggle Window Snapper OFF while popover is open
        ConfigManager.shared.config.windowSnapper.enabled = false
        expect(menuBar.layoutAnimatorForTesting.isAnimating, "Toggling Window Snapper off while open must start layout animation")
        let frame0TopY = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let frame0Height = menuBar.popoverPanelForTesting?.frame.height ?? 0
        expect(abs(frame0TopY - initialTopY) <= 0.5, "Frame 0 topY must stay anchored on toggle (expected \(initialTopY), got \(frame0TopY))")
        expect(abs(frame0Height - expandedHeight) <= 1.0, "Frame 0 height must stay at expanded height before stepping (expected \(expandedHeight), got \(frame0Height))")

        menuBar.stepLayoutAnimationForTesting(fraction: 0.25)
        let top25 = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let h25 = menuBar.popoverPanelForTesting?.frame.height ?? 0
        menuBar.stepLayoutAnimationForTesting(fraction: 0.50)
        let top50 = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let h50 = menuBar.popoverPanelForTesting?.frame.height ?? 0
        menuBar.stepLayoutAnimationForTesting(fraction: 0.75)
        let top75 = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let h75 = menuBar.popoverPanelForTesting?.frame.height ?? 0
        menuBar.stepLayoutAnimationForTesting(fraction: 1.0)
        let top100 = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let h100 = menuBar.popoverPanelForTesting?.frame.height ?? 0

        expect(
            abs(top25 - initialTopY) <= 0.5 && abs(top50 - initialTopY) <= 0.5 && abs(top75 - initialTopY) <= 0.5 && abs(top100 - initialTopY) <= 0.5,
            "Popover top edge must remain locked within 0.5pt across collapse steps (initial=\(initialTopY), steps=\([top25, top50, top75, top100]))"
        )
        expect(
            expandedHeight > h25 && h25 > h50 && h50 > h75 && h75 > h100,
            "Popover height must shrink strictly monotonically during collapse without RunLoop delay (heights=\([expandedHeight, h25, h50, h75, h100]))"
        )

        // Mid-flight reversal test: toggle ON -> step 0.5 -> toggle OFF immediately -> step 1.0
        ConfigManager.shared.config.windowSnapper.enabled = true
        menuBar.stepLayoutAnimationForTesting(fraction: 0.50)
        let midReversalProgress = menuBar.layoutAnimatorForTesting.progress.windowProfiles
        expect(abs(midReversalProgress - 0.5) < 0.05, "Midpoint progress must be near 0.5 (got \(midReversalProgress))")
        ConfigManager.shared.config.windowSnapper.enabled = false
        let afterFlipProgress = menuBar.layoutAnimatorForTesting.progress.windowProfiles
        expect(abs(afterFlipProgress - midReversalProgress) < 0.01, "Reversing mid-flight must not jump progress (before=\(midReversalProgress), after=\(afterFlipProgress))")
        menuBar.stepLayoutAnimationForTesting(fraction: 1.0)
        let revFinalTopY = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let revFinalHeight = menuBar.popoverPanelForTesting?.frame.height ?? 0
        expect(abs(revFinalTopY - initialTopY) <= 0.5, "Top edge must stay anchored after mid-flight reversal")
        expect(abs(revFinalHeight - h100) <= 0.5, "Mid-flight reversal back to OFF must settle at collapsed height \(h100) (got \(revFinalHeight))")

        // Toggle Call Controls OFF -> ON while open
        let baselineCollapsedPointers = menuBar.pointerCursorViewCountForTesting
        ConfigManager.shared.config.callControls.enabled = false
        menuBar.stepLayoutAnimationForTesting(fraction: 0.50)
        let callOffTop50 = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let callOffH50 = menuBar.popoverPanelForTesting?.frame.height ?? 0
        menuBar.stepLayoutAnimationForTesting(fraction: 1.0)
        let callOffTop100 = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let callOffH100 = menuBar.popoverPanelForTesting?.frame.height ?? 0
        let callOffPointers = menuBar.pointerCursorViewCountForTesting
        expect(abs(callOffTop50 - initialTopY) <= 0.5 && abs(callOffTop100 - initialTopY) <= 0.5, "Top edge must stay locked when Call Controls toggles OFF")
        expect(h100 > callOffH50 && callOffH50 > callOffH100, "Call Controls OFF must smoothly shrink height (h100=\(h100), h50=\(callOffH50), end=\(callOffH100))")
        expect(callOffPointers < baselineCollapsedPointers, "Collapsing Call Controls must drop its quick action & pill pointer overlays")

        ConfigManager.shared.config.callControls.enabled = true
        menuBar.stepLayoutAnimationForTesting(fraction: 0.50)
        let callOnTop50 = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let callOnH50 = menuBar.popoverPanelForTesting?.frame.height ?? 0
        menuBar.stepLayoutAnimationForTesting(fraction: 1.0)
        let callOnTop100 = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let callOnH100 = menuBar.popoverPanelForTesting?.frame.height ?? 0
        let callOnPointers = menuBar.pointerCursorViewCountForTesting
        expect(abs(callOnTop50 - initialTopY) <= 0.5 && abs(callOnTop100 - initialTopY) <= 0.5, "Top edge must stay locked when Call Controls toggles ON")
        expect(callOffH100 < callOnH50 && callOnH50 < callOnH100 && abs(callOnH100 - h100) <= 0.5, "Call Controls ON must smoothly restore height")
        expect(callOnPointers == baselineCollapsedPointers, "Restoring Call Controls must restore exact pointer cursor overlay count")

        // Toggle Custom Commands OFF -> ON while open
        ConfigManager.shared.config.customCommands.enabled = false
        menuBar.stepLayoutAnimationForTesting(fraction: 0.50)
        let cmdOffTop50 = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let cmdOffH50 = menuBar.popoverPanelForTesting?.frame.height ?? 0
        menuBar.stepLayoutAnimationForTesting(fraction: 1.0)
        let cmdOffTop100 = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let cmdOffH100 = menuBar.popoverPanelForTesting?.frame.height ?? 0
        let cmdOffPointers = menuBar.pointerCursorViewCountForTesting
        expect(abs(cmdOffTop50 - initialTopY) <= 0.5 && abs(cmdOffTop100 - initialTopY) <= 0.5, "Top edge must stay locked when Custom Commands toggles OFF")
        expect(h100 > cmdOffH50 && cmdOffH50 > cmdOffH100, "Custom Commands OFF must smoothly shrink height")
        expect(cmdOffPointers < baselineCollapsedPointers, "Collapsing Quick Commands must drop its pointer cursor overlays")

        ConfigManager.shared.config.customCommands.enabled = true
        menuBar.stepLayoutAnimationForTesting(fraction: 0.50)
        let cmdOnTop50 = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let cmdOnH50 = menuBar.popoverPanelForTesting?.frame.height ?? 0
        menuBar.stepLayoutAnimationForTesting(fraction: 1.0)
        let cmdOnTop100 = menuBar.popoverPanelForTesting?.frame.maxY ?? 0
        let cmdOnH100 = menuBar.popoverPanelForTesting?.frame.height ?? 0
        let cmdOnPointers = menuBar.pointerCursorViewCountForTesting
        expect(abs(cmdOnTop50 - initialTopY) <= 0.5 && abs(cmdOnTop100 - initialTopY) <= 0.5, "Top edge must stay locked when Custom Commands toggles ON")
        expect(cmdOffH100 < cmdOnH50 && cmdOnH50 < cmdOnH100 && abs(cmdOnH100 - h100) <= 0.5, "Custom Commands ON must smoothly restore height")
        expect(cmdOnPointers == baselineCollapsedPointers, "Restoring Quick Commands must restore exact pointer cursor overlay count")

        menuBar.layoutAnimatorForTesting.reduceMotionOverrideForTesting = nil
        ConfigManager.shared.config = savedMenuBarConfig
        registry.reloadAll(with: savedMenuBarConfig)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        menuBar.refreshHostedViewSizeForTesting()

        final class PopoverCloseObserverState: @unchecked Sendable {
            var didPost = false
        }
        let closeState = PopoverCloseObserverState()
        let closeObserver = NotificationCenter.default.addObserver(
            forName: .toolboxMenuBarPopoverDidClose,
            object: nil,
            queue: nil
        ) { _ in
            closeState.didPost = true
        }
        menuBar.hidePopoverForTesting()
        NotificationCenter.default.removeObserver(closeObserver)
        expect(closeState.didPost, "Dismissing the status bar popover must post toolboxMenuBarPopoverDidClose so hover highlights reset")
        expect(!menuBar.isPopoverVisibleForTesting, "hidePopoverForTesting must dismiss the status bar popover")
        menuBar.setVisible(false)
        expect(menuBar.statusButtonForTesting == nil, "Hiding status item must remove status bar button")

        let primaryScreen = (frame: NSRect(x: 0, y: 0, width: 1728, height: 1117), visibleFrame: NSRect(x: 0, y: 78, width: 1728, height: 1007))
        let secondaryScreen = (frame: NSRect(x: -132, y: 1117, width: 2560, height: 1440), visibleFrame: NSRect(x: -132, y: 1117, width: 2560, height: 1415))
        let originOnSecondDisplay = MenuBarController.popoverOrigin(
            size: NSSize(width: 340, height: 470),
            cursorPoint: NSPoint(x: 2100, y: 2545),
            buttonScreenRect: NSRect(x: 1320, y: 1088, width: 32, height: 24),
            screenFrames: [primaryScreen, secondaryScreen],
            fallbackVisibleFrame: primaryScreen.visibleFrame
        )
        expect(secondaryScreen.frame.contains(originOnSecondDisplay), "Menu bar click on secondary display must open popover on secondary display even if button.window frame is still on primary display (got \(originOnSecondDisplay))")

        let originWithUnpositionedButton = MenuBarController.popoverOrigin(
            size: NSSize(width: 340, height: 470),
            cursorPoint: NSPoint(x: 900, y: 1100),
            buttonScreenRect: NSRect(x: 0, y: 0, width: 24, height: 22),
            screenFrames: [primaryScreen],
            fallbackVisibleFrame: primaryScreen.visibleFrame
        )
        expect(
            originWithUnpositionedButton.y > primaryScreen.visibleFrame.minY + 100,
            "Unpositioned status button rect at (0, 0) must not pin popover to bottom of screen (got \(originWithUnpositionedButton))"
        )

        let win = MainWindowController.shared.ensureWindow()
        win.layoutIfNeeded()
        expect(win.acceptsMouseMovedEvents, "Dashboard NSWindow must accept mouse moved events so hover cursors reset outside clickable items")
        expect(
            win.contentView is PointerCursorHostingView<MainSplitView>,
            "Main window must use PointerCursorHostingView so SwiftUI hover and click state updates never revert pointingHand to arrow"
        )
        expect(
            PointerCursorNSView.isManagedCursorWindow(win),
            "Main window must be recognized as a managed cursor window"
        )
        let menuPopoverPanel = MenuBarController()
        _ = menuPopoverPanel.pointerCursorViewCountForTesting
        if let popPanel = menuPopoverPanel.popoverPanelForTesting {
            expect(
                popPanel is PointerCursorNSPanel && PointerCursorNSView.isManagedCursorWindow(popPanel),
                "Menu bar popover panel at .popUpMenu level must use PointerCursorNSPanel and be managed by PointerCursorNSView"
            )
        }
        let backWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let frontWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        expect(backWindow.windowNumber > 0 && frontWindow.windowNumber > 0 && backWindow.windowNumber != frontWindow.windowNumber,
               "Buffered test windows must receive distinct positive window numbers")
        expect(
            PointerCursorNSView.selectTopmostManagedWindow(from: [backWindow, frontWindow], topWindowNumber: frontWindow.windowNumber) === frontWindow,
            "Z-order selector must pick the WindowServer-topmost window rather than falling back to occluded same-level windows"
        )
        expect(
            PointerCursorNSView.selectTopmostManagedWindow(from: [backWindow, frontWindow], topWindowNumber: 999_999_999) == nil,
            "Z-order selector must return nil when an external unmanaged window is topmost"
        )
        if let rootView = win.contentView?.superview ?? win.contentView {
            let contentTop = win.contentLayoutRect.maxY
            let windowTop = rootView.bounds.maxY

            // 1. Blank areas on the page (e.g. header banner, bottom margin below grid) must NOT match PointerCursorNSView.
            let emptyBannerPt = NSPoint(x: 500, y: contentTop - 30)
            let emptySideMarginPt = NSPoint(x: 230, y: 300)
            expect(!PointerCursorNSView.containsPointerCursorView(in: rootView, atWindowPoint: emptyBannerPt),
                   "Blank header area on Dashboard must not trigger pointingHand cursor")
            expect(!PointerCursorNSView.containsPointerCursorView(in: rootView, atWindowPoint: emptySideMarginPt),
                   "Empty margin on Dashboard must not trigger pointingHand cursor")

            // 2. Clickable toolbar sidebar toggle and sidebar Dashboard item must match PointerCursorNSView.
            let toolbarBtnPt = NSPoint(x: 104, y: windowTop - 16)
            let sidebarDashboardPt = NSPoint(x: 80, y: contentTop - 42)
            expect(PointerCursorNSView.containsPointerCursorView(in: rootView, atWindowPoint: toolbarBtnPt),
                   "Toolbar sidebar toggle button must match PointerCursorNSView")
            expect(PointerCursorNSView.containsPointerCursorView(in: rootView, atWindowPoint: sidebarDashboardPt),
                   "Sidebar Dashboard row must match PointerCursorNSView")

            // 3. Verify all other destinations keep PointerCursorNSView tightly scoped to clickable controls (not empty areas).
            let detailEmptyY = contentTop - 80
            let destinations: [(String, SidebarDestination, NSPoint)] = [
                ("settings", .settings, NSPoint(x: 350, y: detailEmptyY)),
                ("support", .support, NSPoint(x: 500, y: detailEmptyY)),
                ("jsonConfig", .jsonConfig, NSPoint(x: 500, y: 350)),
                ("dock_minimize", .module("dock_minimize"), NSPoint(x: 500, y: detailEmptyY)),
                ("clipboard", .module("clipboard"), NSPoint(x: 500, y: detailEmptyY)),
                ("keep_awake", .module("keep_awake"), NSPoint(x: 500, y: detailEmptyY)),
                ("custom_commands", .module("custom_commands"), NSPoint(x: 500, y: detailEmptyY)),
                ("scroll_direction", .module("scroll_direction"), NSPoint(x: 500, y: detailEmptyY)),
                ("screen_ocr", .module("screen_ocr"), NSPoint(x: 500, y: detailEmptyY)),
                ("call_controls", .module("call_controls"), NSPoint(x: 500, y: detailEmptyY)),
                ("window_snapper", .module("window_snapper"), NSPoint(x: 500, y: detailEmptyY)),
            ]
            for (label, dest, emptyPt) in destinations {
                MainWindowController.shared.navState.navigate(to: dest)
                win.layoutIfNeeded()
                expect(!PointerCursorNSView.containsPointerCursorView(in: rootView, atWindowPoint: emptyPt),
                       "Non-clickable area on \(label) page must not trigger pointingHand cursor")
                expect(PointerCursorNSView.containsPointerCursorView(in: rootView, atWindowPoint: toolbarBtnPt),
                       "Toolbar sidebar toggle button must stay active on \(label) page")
            }
            MainWindowController.shared.navState.selection = .dashboard
            MainWindowController.shared.navState.navigate(to: .settings)
            MainWindowController.shared.navState.goBack()
            expect(MainWindowController.shared.navState.selection == .dashboard, "NavigationState.goBack() must return to dashboard")
            win.layoutIfNeeded()
        }
        expect(win.contentMinSize.width == 340 && win.contentMinSize.height == 300, "Dashboard NSWindow contentMinSize must shrink to 340x300: \(win.contentMinSize)")
        expect(win.minSize.width == 340 && win.minSize.height >= 328 && win.minSize.height <= 380, "Dashboard NSWindow minSize mismatch: \(win.minSize)")

        for module in registry.modules {
            let texts = [module.name, module.tagline, module.aboutSummary] + module.featureTips
            for t in texts {
                expect(!t.contains("\u{2014}"), "Em dash found in module \(module.id) copy: \(t)")
            }
        }
        for mode in DockActionMode.allCases {
            expect(!mode.explanation.contains("\u{2014}"), "Em dash found in DockActionMode \(mode.rawValue)")
        }

        let activeIcon = MenuBarController.makeStatusBarIcon(isActive: true, style: .gearSpanner)
        let pausedIcon = MenuBarController.makeStatusBarIcon(isActive: false, style: .gearSpanner)
        expect(activeIcon.isTemplate && pausedIcon.isTemplate, "Status bar icons must be template images")
        expect(activeIcon.tiffRepresentation != pausedIcon.tiffRepresentation, "Active (filled) and paused (outlined) icons must differ")

        let activeSpanner = MenuBarController.makeStatusBarIcon(isActive: true, style: .spannerOnly)
        let pausedSpanner = MenuBarController.makeStatusBarIcon(isActive: false, style: .spannerOnly)
        expect(activeSpanner.isTemplate && pausedSpanner.isTemplate, "Spanner-only status bar icons must be template images")
        expect(activeSpanner.tiffRepresentation != pausedSpanner.tiffRepresentation, "Active and paused spanner-only icons must differ")
        expect(activeSpanner.tiffRepresentation != activeIcon.tiffRepresentation, "Spanner-only and Gear & Spanner icons must differ")
    }
    static func testUpdateManagerAndCustomDialog() {
        expect(UpdateManager.isNewerVersion("1.1", than: "1.0"), "1.1 should be newer than 1.0")
        expect(UpdateManager.isNewerVersion("1.10", than: "1.9"), "1.10 should be newer than 1.9 numerically")
        expect(!UpdateManager.isNewerVersion("1.0", than: "1.0"), "Equal versions must not count as newer")
        expect(!UpdateManager.isNewerVersion("0.9", than: "1.0"), "Older version must not count as newer")
        expect(UpdateManager.isNewerVersion("1.2", than: "1.2-beta"), "Plain release should supersede suffixed prerelease")
        expect(!UpdateManager.isNewerVersion("1.2-beta", than: "1.2"), "Prerelease must not supersede plain release")

        let manager = UpdateManager.shared
        expect(!manager.currentVersion.isEmpty, "UpdateManager.currentVersion must not be empty")

        let baseNow = Date()
        manager.configureStateForTesting(lastCheckedAt: nil)
        expect(manager.formattedLastChecked(relativeTo: baseNow) == "Never", "Nil lastCheckedAt must format as Never")

        manager.configureStateForTesting(lastCheckedAt: baseNow.addingTimeInterval(-10))
        expect(manager.formattedLastChecked(relativeTo: baseNow).hasPrefix("Just now"), "Recent check must format as Just now")

        manager.configureStateForTesting(lastCheckedAt: baseNow.addingTimeInterval(-3600))
        let hourAgoFormatted = manager.formattedLastChecked(relativeTo: baseNow)
        expect(hourAgoFormatted.hasPrefix("Today at ") || hourAgoFormatted.hasPrefix("Yesterday at "),
               "Check from 1h ago formatted unexpectedly: \(hourAgoFormatted)")

        manager.configureStateForTesting(
            isSparkleAvailable: true,
            isChecking: true,
            checkProgress: 0.45,
            pendingUpdateVersion: nil,
            lastCheckedAt: baseNow
        )
        expect(manager.isChecking && manager.checkProgress == 0.45, "Checking progress state mismatch")

        manager.configureStateForTesting(
            isSparkleAvailable: true,
            isChecking: false,
            checkProgress: 0,
            pendingUpdateVersion: "1.1",
            pendingUpdateSizeBytes: 2_500_000,
            lastCheckedAt: baseNow
        )
        expect(manager.pendingUpdateVersion == "1.1", "pendingUpdateVersion mismatch")
        expect(manager.formattedPendingSize != nil, "formattedPendingSize should format non-zero byte counts")

        let dialog = ToolboxUpdateWindowController()
        dialog.populatePreviewAvailable(
            version: "1.1",
            currentVersion: "1.0",
            sizeBytes: 2_500_000,
            notes: "<p><b>New Update</b></p>"
        )
        expect(dialog.currentTitleForTesting == "Toolbox v1.1 is available", "Custom update dialog title mismatch")
        expect(dialog.currentSubtitleForTesting.contains("v1.0"), "Custom update dialog subtitle must include current version")
        expect(!dialog.window.isVisible, "populatePreviewAvailable must stay offscreen during headless testing")

        let mdSections = ReleaseNotesParser.parse(
            text: """
            ### Added

            - **Hyper Key** — hold for `⌃ ⌥ ⌘`


            ### Changed
            - **Window Snapper** — cleaner editor

            ### Fixed
            - **Port Killer** — auto close
            """,
            format: "markdown"
        )
        expectEqual(mdSections.count, 3, "Markdown release notes should parse into 3 sections")
        expectEqual(mdSections[0].kind, .added, "First section should classify as .added")
        expectEqual(mdSections[0].items, [.bullet("**Hyper Key** — hold for `⌃ ⌥ ⌘`")], "Added section should drop blank lines and preserve inline markers")
        expectEqual(mdSections[1].kind, .changed, "Second section should classify as .changed")
        expectEqual(mdSections[2].kind, .fixed, "Third section should classify as .fixed")

        let htmlSections = ReleaseNotesParser.parse(
            text: "<h3>Release</h3><p>Bug fixes &amp; polish</p>",
            format: "html"
        )
        expectEqual(htmlSections.count, 1, "HTML release notes should parse into a clean section")
        expectEqual(htmlSections[0].items, [.paragraph("Release"), .paragraph("Bug fixes & polish")], "HTML parser should strip tags and decode entities")

        let inlineTokens = ReleaseNotesParser.parseInline("**Bold** and `code` with *unclosed **tail")
        expectEqual(
            inlineTokens,
            [.bold("Bold"), .text(" and "), .code("code"), .text(" with *unclosed **tail")],
            "Inline parser should parse bold and code spans and keep unclosed markers literal"
        )

        manager.configureStateForTesting(
            isChecking: false,
            checkProgress: 0,
            pendingUpdateVersion: nil,
            lastCheckedAt: nil
        )
    }
    static func testMenuBarCustomizationOrderAndVisibility() {
        var cfg = ToolboxConfig()
        let registry = ModuleRegistry.shared
        let expectedDefaultOrder = ["dock_minimize", "clipboard", "port_killer", "screen_ocr", "keep_awake", "custom_commands", "scroll_direction", "call_controls", "window_snapper", "finder_enhancer", "window_switcher", "quick_screenshot", "image_compressor"]

        expect(!cfg.general.hasCustomMenuBarLayout, "Default config should not report custom menu bar layout")
        expect(cfg.general.showQuickActionsInMenuBar, "Quick actions should be shown in menu bar by default")
        expect(cfg.general.showQuickCommandsInMenuBar, "Quick commands should be shown in menu bar by default")
        expect(
            registry.orderedMenuBarModules(for: cfg).map(\.id) == expectedDefaultOrder,
            "Default menu bar module order mismatch: \(registry.orderedMenuBarModules(for: cfg).map(\.id))"
        )
        expect(
            registry.visibleMenuBarModules(for: cfg).map(\.id) == ["screen_ocr", "keep_awake", "quick_screenshot"],
            "Screen OCR, Keep Awake, and Quick Screenshot should be visible in menu bar by default"
        )

        cfg.general.moveModuleInMenuBar(id: "keep_awake", direction: -1)
        expect(
            registry.orderedMenuBarModules(for: cfg).map(\.id) == ["dock_minimize", "clipboard", "port_killer", "keep_awake", "screen_ocr", "custom_commands", "scroll_direction", "call_controls", "window_snapper", "finder_enhancer", "window_switcher", "quick_screenshot", "image_compressor"],
            "Moving keep_awake up by 1 should place it before screen_ocr"
        )
        expect(cfg.general.hasCustomMenuBarLayout, "Reordering should mark hasCustomMenuBarLayout = true")

        cfg.general.moveModuleInMenuBar(fromId: "scroll_direction", toId: "dock_minimize")
        expect(
            registry.orderedMenuBarModules(for: cfg).map(\.id) == ["scroll_direction", "dock_minimize", "clipboard", "port_killer", "keep_awake", "screen_ocr", "custom_commands", "call_controls", "window_snapper", "finder_enhancer", "window_switcher", "quick_screenshot", "image_compressor"],
            "Dragging scroll_direction to dock_minimize should place it first"
        )

        cfg.screenOCR.enabled = true
        cfg.general.setModuleVisibleInMenuBar("screen_ocr", visible: false)
        expect(
            registry.visibleMenuBarModules(for: cfg).map(\.id) == ["keep_awake", "quick_screenshot"],
            "Hiding screen_ocr from menu bar should omit it from visibleMenuBarModules"
        )
        expect(cfg.screenOCR.enabled, "Hiding screen_ocr from status bar menu must not disable the module itself")
        expect(cfg.general.menuBarHiddenModules.contains("dock_minimize"), "dock_minimize should remain hidden from menu bar")
        cfg.general.setModuleVisibleInMenuBar("screen_ocr", visible: true)
        expect(
            registry.visibleMenuBarModules(for: cfg).map(\.id) == ["keep_awake", "screen_ocr", "quick_screenshot"],
            "Re-showing screen_ocr should restore it to visibleMenuBarModules"
        )

        cfg.general.menuBarModuleOrder = ["keep_awake", "clean_lock", "keep_awake", "unknown_id"]
        expect(
            registry.orderedMenuBarModules(for: cfg).map(\.id) == ["keep_awake", "dock_minimize", "clipboard", "port_killer", "screen_ocr", "custom_commands", "scroll_direction", "call_controls", "window_snapper", "finder_enhancer", "window_switcher", "quick_screenshot", "image_compressor"],
            "Partial, non-menu-bar, or unknown menuBarModuleOrder must normalize with remaining eligible modules and no duplicates"
        )

        cfg.general.showQuickActionsInMenuBar = false
        cfg.general.showQuickCommandsInMenuBar = false
        expect(cfg.general.hasCustomMenuBarLayout, "Hiding quick actions/commands should mark custom layout")

        cfg.general.resetMenuBarLayout()
        expect(!cfg.general.hasCustomMenuBarLayout, "resetMenuBarLayout must clear custom layout state")
        expect(registry.visibleMenuBarModules(for: cfg).map(\.id) == ["screen_ocr", "keep_awake", "quick_screenshot"], "resetMenuBarLayout must restore default visible modules")
        expect(cfg.general.showQuickActionsInMenuBar && cfg.general.showQuickCommandsInMenuBar, "resetMenuBarLayout must restore quick actions & quick commands")

        // VerticalDragReorderLayout<String> & VerticalDragReorderState<String> (Settings Status Bar Menu drag-to-reorder)
        let eligibleIDs = registry.modules.filter(\.supportsMenuBar).map(\.id)
        expect(!eligibleIDs.contains("clean_lock"), "Eligible menu bar IDs must exclude clean_lock")
        expect(!eligibleIDs.contains("hyper_key"), "Eligible menu bar IDs must exclude hyper_key")
        let settingsHeights = Dictionary(uniqueKeysWithValues: expectedDefaultOrder.map { ($0, CGFloat(52)) })
        guard let settingsLayout = VerticalDragReorderLayout(
            itemIDs: expectedDefaultOrder,
            heights: settingsHeights,
            draggedID: "keep_awake",
            spacing: 8,
            topInset: 0
        ) else {
            failures.append("VerticalDragReorderLayout<String> should initialize for Settings menu bar rows")
            return
        }
        expect(settingsLayout.distanceAboveDraggedCenter == 266, "distanceAboveDraggedCenter for index 4 should be 266 (got \(settingsLayout.distanceAboveDraggedCenter))")
        expect(settingsLayout.distanceBelowDraggedCenter == 506, "distanceBelowDraggedCenter for index 4 of 13 should be 506 (got \(settingsLayout.distanceBelowDraggedCenter))")
        expect(settingsLayout.restingShift(forRowAt: 2, targetIndex: 1) == 60, "Row shifting down past 52pt card + 8pt spacing should shift +60")

        let dragState = VerticalDragReorderState<String>()
        dragState.rowHeights = settingsHeights

        // Downward drag: dock_minimize (0) -> keep_awake slot (4)
        let currentOrder1 = registry.orderedMenuBarModules(for: cfg).map(\.id)
        let bounds1 = dragState.beginDrag(id: "dock_minimize", itemIDs: currentOrder1, spacing: 8, topInset: 0, fallbackHeight: 52)
        expect(bounds1 != nil && dragState.isDragging, "VerticalDragReorderState should start downward drag")
        dragState.updateDrag(rawDeltaY: 240)
        dragState.finishDrag { draggedID, targetID, _ in
            cfg.general.moveModuleInMenuBar(fromId: draggedID, toId: targetID, allModuleIDs: eligibleIDs)
        }
        expect(!dragState.isDragging, "finishDrag should end active drag")
        expect(
            registry.orderedMenuBarModules(for: cfg).map(\.id) == ["clipboard", "port_killer", "screen_ocr", "keep_awake", "dock_minimize", "custom_commands", "scroll_direction", "call_controls", "window_snapper", "finder_enhancer", "window_switcher", "quick_screenshot", "image_compressor"],
            "Downward Settings drag should place dock_minimize after keep_awake (got \(registry.orderedMenuBarModules(for: cfg).map(\.id)))"
        )
        expect(!cfg.general.menuBarModuleOrder.contains("clean_lock"), "menuBarModuleOrder must never include non-menu-bar clean_lock")

        // Upward drag: call_controls (7) -> top slot (0)
        let currentOrder2 = registry.orderedMenuBarModules(for: cfg).map(\.id)
        let bounds2 = dragState.beginDrag(id: "call_controls", itemIDs: currentOrder2, spacing: 8, topInset: 0, fallbackHeight: 52)
        expect(bounds2 != nil, "VerticalDragReorderState should start upward drag")
        dragState.updateDrag(rawDeltaY: -420)
        dragState.finishDrag { draggedID, targetID, _ in
            cfg.general.moveModuleInMenuBar(fromId: draggedID, toId: targetID, allModuleIDs: eligibleIDs)
        }
        expect(
            registry.orderedMenuBarModules(for: cfg).map(\.id) == ["call_controls", "clipboard", "port_killer", "screen_ocr", "keep_awake", "dock_minimize", "custom_commands", "scroll_direction", "window_snapper", "finder_enhancer", "window_switcher", "quick_screenshot", "image_compressor"],
            "Upward Settings drag should place call_controls at top (got \(registry.orderedMenuBarModules(for: cfg).map(\.id)))"
        )

        // Cancel drag without mutating order
        let preCancelOrder = registry.orderedMenuBarModules(for: cfg).map(\.id)
        var settingsCancelHooks = 0
        let bounds3 = dragState.beginDrag(
            id: "port_killer",
            itemIDs: preCancelOrder,
            spacing: 8,
            topInset: 0,
            fallbackHeight: 52,
            onExternalCancel: { settingsCancelHooks += 1 }
        )
        expect(bounds3 != nil, "Third Settings drag should start")
        dragState.updateDrag(rawDeltaY: -120)
        dragState.cancelActiveDrag()
        expect(!dragState.isDragging && settingsCancelHooks == 1, "cancelActiveDrag should invoke cancel hook and clear isDragging")
        expect(registry.orderedMenuBarModules(for: cfg).map(\.id) == preCancelOrder, "cancelActiveDrag must not reorder modules")
    }
}
