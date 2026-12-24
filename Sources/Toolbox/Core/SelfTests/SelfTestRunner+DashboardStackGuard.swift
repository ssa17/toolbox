import AppKit
import CoreGraphics
import Foundation

extension SelfTestRunner {
    private static func windowEntry(_ number: Int, pid: pid_t, layer: Int = 0) -> [String: Any] {
        [
            kCGWindowNumber as String: number,
            kCGWindowOwnerPID as String: pid,
            kCGWindowLayer as String: layer
        ]
    }

    static func testDashboardStackGuard() {
        let me: pid_t = 100
        let other: pid_t = 200
        let dashboard = 40

        // Stack position: nearest other-app window above, skipping Toolbox's own windows.
        expectEqual(
            DashboardStackGuard.stackPosition(of: dashboard, ownerPID: me, in: [
                windowEntry(10, pid: other),
                windowEntry(30, pid: other + 1),
                windowEntry(20, pid: me),
                windowEntry(dashboard, pid: me),
                windowEntry(50, pid: other)
            ]),
            .below(windowNumber: 30),
            "Dashboard position should anchor to the nearest other-app window above it, not Image Studio"
        )
        expectEqual(
            DashboardStackGuard.stackPosition(of: dashboard, ownerPID: me, in: [
                windowEntry(20, pid: me),
                windowEntry(dashboard, pid: me),
                windowEntry(50, pid: other)
            ]),
            .top,
            "Only Toolbox windows above the Dashboard means it was already on top"
        )
        expectEqual(
            DashboardStackGuard.stackPosition(of: dashboard, ownerPID: me, in: [
                windowEntry(10, pid: other),
                windowEntry(11, pid: other, layer: 25),
                windowEntry(dashboard, pid: me)
            ]),
            .below(windowNumber: 10),
            "Menu bar, overlay and other non-normal-level windows must not be used as anchors"
        )
        expectEqual(
            DashboardStackGuard.stackPosition(of: dashboard, ownerPID: me, in: [
                windowEntry(10, pid: other),
                windowEntry(50, pid: other)
            ]),
            .offScreen,
            "A Dashboard missing from the on-screen list (minimized, other Space) is off screen"
        )

        // Restore decision: only put it back when it is not the window being focused.
        let buried = DashboardStackGuard.StackPosition.below(windowNumber: 30)
        expectEqual(
            DashboardStackGuard.restoreTarget(snapshot: buried, dashboardVisible: true, dashboardFocused: false, userIsClickingDashboard: false),
            30,
            "Activation for Image Studio must put a buried Dashboard back under the same window"
        )
        expectEqual(
            DashboardStackGuard.restoreTarget(snapshot: buried, dashboardVisible: true, dashboardFocused: true, userIsClickingDashboard: false),
            nil,
            "Explicitly focusing the Dashboard (Cmd-Tab, Dock, open) must let it come forward"
        )
        expectEqual(
            DashboardStackGuard.restoreTarget(snapshot: buried, dashboardVisible: true, dashboardFocused: false, userIsClickingDashboard: true),
            nil,
            "Clicking the Dashboard to switch to Toolbox must let it come forward"
        )
        expectEqual(
            DashboardStackGuard.restoreTarget(snapshot: buried, dashboardVisible: false, dashboardFocused: false, userIsClickingDashboard: false),
            nil,
            "A hidden or minimized Dashboard must not be ordered back in"
        )
        expectEqual(
            DashboardStackGuard.restoreTarget(snapshot: .top, dashboardVisible: true, dashboardFocused: false, userIsClickingDashboard: false),
            nil,
            "A Dashboard that was already on top stays where it is"
        )
        expectEqual(
            DashboardStackGuard.restoreTarget(snapshot: .offScreen, dashboardVisible: true, dashboardFocused: false, userIsClickingDashboard: false),
            nil,
            "Nothing to restore for an off-screen snapshot"
        )

        // A restore only ever pushes the Dashboard back; it must never raise it.
        let raised = [windowEntry(dashboard, pid: me), windowEntry(10, pid: other), windowEntry(30, pid: other)]
        expect(DashboardStackGuard.isAhead(dashboard, of: 30, in: raised), "A Dashboard raised over its old neighbor must be put back")
        let reshuffled = [windowEntry(30, pid: other), windowEntry(10, pid: other), windowEntry(dashboard, pid: me)]
        expect(!DashboardStackGuard.isAhead(dashboard, of: 30, in: reshuffled), "A Dashboard already behind that window must stay there, not move up under it")
        expect(!DashboardStackGuard.isAhead(dashboard, of: 99, in: raised), "A closed neighbor window can't be an anchor")
        expect(!DashboardStackGuard.isAhead(dashboard, of: 30, in: [windowEntry(30, pid: other)]), "An off-screen Dashboard must not be ordered back in")

        // Clipboard and Port Killer popovers: hold the Dashboard in place only over another app.
        expect(
            DashboardStackGuard.shouldKeepInPlace(dashboardVisible: true, frontmostPID: other, ownPID: me),
            "A popover opened over another app must not bring the Dashboard forward"
        )
        expect(
            !DashboardStackGuard.shouldKeepInPlace(dashboardVisible: true, frontmostPID: me, ownPID: me),
            "Closing a popover opened from the Dashboard must go back to the Dashboard"
        )
        expect(
            !DashboardStackGuard.shouldKeepInPlace(dashboardVisible: false, frontmostPID: other, ownPID: me),
            "Nothing to hold in place when the Dashboard is closed or minimized"
        )
        var popoverChanges = 0
        DashboardStackGuard().keepDashboardInPlace { popoverChanges += 1 }
        expectEqual(popoverChanges, 1, "The popover must open or close exactly once, even with no Dashboard")

        testDashboardStaysHidden()

        // Focus check: the Dashboard itself or a sheet/child of it counts; other windows don't.
        let dash = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        let studio = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        let child = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 50), styleMask: [.borderless], backing: .buffered, defer: true)
        dash.isReleasedWhenClosed = false
        studio.isReleasedWhenClosed = false
        child.isReleasedWhenClosed = false
        dash.addChildWindow(child, ordered: .above)
        expect(DashboardStackGuard.isFocused(dash, keyWindow: dash), "Dashboard key window counts as focused")
        expect(DashboardStackGuard.isFocused(dash, keyWindow: child), "A child window of the Dashboard counts as focused")
        expect(!DashboardStackGuard.isFocused(dash, keyWindow: studio), "Image Studio as key window must not count as Dashboard focus")
        expect(!DashboardStackGuard.isFocused(dash, keyWindow: nil), "No key window must not count as Dashboard focus")
        dash.removeChildWindow(child)

        // Hand-off: while suspended the Dashboard can't be promoted to key; an explicit open lifts it.
        let toolboxWindow = ToolboxWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        toolboxWindow.isReleasedWhenClosed = false
        // canBecomeMain also needs the window on screen, so only key is checked for the normal case.
        expect(toolboxWindow.canBecomeKey, "Dashboard window must normally be able to become key")
        toolboxWindow.refusesFocusPromotion = true
        expect(!toolboxWindow.canBecomeKey, "Suspended Dashboard must refuse key so AppKit can't raise it when a tool window hides")
        expect(!toolboxWindow.canBecomeMain, "Suspended Dashboard must refuse main as well")
        let stackGuard = DashboardStackGuard()
        stackGuard.install(for: toolboxWindow)
        stackGuard.noteExplicitShow()
        expect(!toolboxWindow.refusesFocusPromotion, "Explicitly opening the Dashboard must lift a hand-off suspension")
        expect(toolboxWindow.canBecomeKey, "Dashboard must become key again after an explicit open")

        // Holds (save panels): nest, release independently, and a deliberate click clears them.
        let firstHold = stackGuard.holdFocusPromotion()
        let secondHold = stackGuard.holdFocusPromotion()
        expect(toolboxWindow.refusesFocusPromotion, "A hold must stop the Dashboard from being promoted")
        stackGuard.releaseFocusPromotionHold(firstHold)
        expect(toolboxWindow.refusesFocusPromotion, "Releasing one of two holds must keep the Dashboard held")
        stackGuard.releaseFocusPromotionHold(secondHold)
        expect(!toolboxWindow.refusesFocusPromotion, "Releasing every hold must let the Dashboard be focused again")
        _ = stackGuard.holdFocusPromotion()
        stackGuard.noteDeliberateClick()
        expect(!toolboxWindow.refusesFocusPromotion, "Clicking the Dashboard must clear any hold")

        testDashboardHandOffDecision()
        testDashboardToolWindowClassification(dashboard: toolboxWindow)

        // Whose modal panel is it?
        expect(
            DashboardStackGuard.modalBelongsToDashboard(hasModal: true, runningPanelForAnotherApp: false, lastKeyWasDashboard: true),
            "A modal opened from the Dashboard (e.g. a settings Open panel) belongs to it"
        )
        expect(
            !DashboardStackGuard.modalBelongsToDashboard(hasModal: true, runningPanelForAnotherApp: true, lastKeyWasDashboard: true),
            "Clipboard Save As from another app must not count as the Dashboard's, even if it was key earlier"
        )
        expect(
            !DashboardStackGuard.modalBelongsToDashboard(hasModal: true, runningPanelForAnotherApp: false, lastKeyWasDashboard: false),
            "A modal from a tool window (an editor's save panel) is not the Dashboard's"
        )
        expect(
            !DashboardStackGuard.modalBelongsToDashboard(hasModal: false, runningPanelForAnotherApp: false, lastKeyWasDashboard: true),
            "No modal: nothing to own"
        )
    }

    /// Where focus goes when Image Studio, a Screenshot Editor, the update dialog or a save panel hides.
    private static func testDashboardHandOffDecision() {
        func decide(
            active: Bool = true,
            fromDashboard: Bool = false,
            dashboardFocused: Bool = false,
            toolKey: Bool = true,
            returnApp: pid_t? = nil,
            otherTool: Bool = false,
            lastOutside: pid_t? = nil
        ) -> DashboardStackGuard.HandOff {
            DashboardStackGuard.handOffDecision(
                appIsActive: active,
                fromDashboard: fromDashboard,
                dashboardFocused: dashboardFocused,
                toolWindowIsKey: toolKey,
                returnAppPID: returnApp,
                otherToolWindowVisible: otherTool,
                lastOutsidePID: lastOutside
            )
        }
        expectEqual(decide(active: false, returnApp: 7), .none, "Nothing to hand off while Toolbox isn't active")
        expectEqual(decide(toolKey: false, returnApp: 7), .none, "Closing a background tool window must not move focus")
        expectEqual(decide(fromDashboard: true, returnApp: 7), .none, "Opened from the Dashboard: closing goes back to it")
        expectEqual(decide(dashboardFocused: true, returnApp: 7), .none, "User already moved to the Dashboard: leave focus there")
        expectEqual(decide(returnApp: 7, otherTool: true, lastOutside: 9), .returnTo(pid: 7), "Opened from another app: closing returns to that app")
        expectEqual(decide(otherTool: true, lastOutside: 9), .stayInToolbox, "Opened from a tool window: closing returns to that tool window")
        expectEqual(decide(lastOutside: 9), .returnTo(pid: 9), "Tool window gone: return to the last app used outside Toolbox")
        expectEqual(decide(), .deactivate, "Nowhere to return to: let macOS pick the next app instead of the Dashboard")
    }

    /// Toolbox hidden (Cmd-H, Dock click): only asking for the Dashboard may bring it back.
    private static func testDashboardStaysHidden() {
        // macOS unhides the whole app for any panel that can hide, so none of these may.
        expect(!ClipboardModule().ensurePanel().canHide, "Opening Clipboard must not unhide Toolbox")
        expect(!PortKillerModule().ensurePanel().canHide, "Opening Port Killer must not unhide Toolbox")
        let rect = NSRect(x: 0, y: 0, width: 100, height: 50)
        let popover = PointerCursorNSPanel(contentRect: rect, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: true)
        popover.isReleasedWhenClosed = false
        expect(!popover.canHide, "Every shared popover, toast and HUD panel must leave a hidden Toolbox hidden")

        // Cmd-Tab to a hidden Toolbox is asking for it; a shortcut that opens another window isn't.
        func isSwitch(justUnhid: Bool = true, otherWindow: Bool = false, savePanel: Bool = false) -> Bool {
            DashboardStackGuard.isSwitchToToolbox(
                justUnhid: justUnhid,
                hasOtherWindow: otherWindow,
                runningPanelForAnotherApp: savePanel
            )
        }
        expect(isSwitch(), "Switching to a hidden Toolbox must bring its Dashboard back")
        expect(!isSwitch(otherWindow: true), "Image Studio opened by shortcut must not bring the Dashboard with it")
        expect(!isSwitch(savePanel: true), "Clipboard Save As must not bring the Dashboard with it")
        expect(!isSwitch(justUnhid: false), "Toolbox becoming active on its own must not bring the Dashboard back")
        expect(!DashboardStackGuard().isPutAway, "Nothing is put away before Toolbox hides")
    }

    /// One shared definition of "a tool window that can take focus instead of the Dashboard".
    private static func testDashboardToolWindowClassification(dashboard: NSWindow) {
        let rect = NSRect(x: 0, y: 0, width: 200, height: 150)
        let hidden = NSWindow(contentRect: rect, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        hidden.isReleasedWhenClosed = false
        let panel = NSPanel(contentRect: rect, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        expect(!DashboardStackGuard.isToolWindow(hidden, dashboard: dashboard), "A window that isn't on screen must not count as a tool window")
        expect(!DashboardStackGuard.isToolWindow(panel, dashboard: dashboard), "Panels (popovers, HUDs, save panels) must not count as tool windows")
        expect(!DashboardStackGuard.isToolWindow(dashboard, dashboard: dashboard), "The Dashboard is never a tool window")
        expect(
            !DashboardStackGuard.isToolWindow(hidden, excluding: hidden, dashboard: dashboard),
            "The window being hidden must never count as another tool window"
        )
    }
}
