import AppKit
import SwiftUI

/// Permission drag card (`docs/feature-specs/permission_drag_guide.md`): System Settings
/// window selection, coordinate conversion, placement on multi-display layouts, the
/// tracker's phase rules, and the card's copy and click handling. No real windows, TCC
/// state or System Settings are touched.
extension SelfTestRunner {
    private typealias Locator = SystemSettingsWindowLocator

    private static func window(
        _ number: Int,
        pid: pid_t,
        layer: Int = 0,
        _ rect: CGRect,
        title: String? = nil
    ) -> Locator.WindowInfo {
        Locator.WindowInfo(number: number, ownerPID: pid, layer: layer, bounds: rect, title: title)
    }

    static func testPermissionHelperLocatorAndPlacement() {
        let settingsPID: pid_t = 100
        let toolboxPID: pid_t = 200
        let otherPID: pid_t = 300
        let settingsMain = window(1, pid: settingsPID, CGRect(x: 200, y: 100, width: 800, height: 600))

        // Selection: only a System Settings pane in front counts.
        expectEqual(
            Locator.frontmostSettingsWindow(
                in: [window(9, pid: toolboxPID, layer: 3, CGRect(x: 0, y: 0, width: 400, height: 300)), settingsMain],
                settingsPIDs: [settingsPID]
            ),
            settingsMain,
            "Toolbox's floating panels (above layer 0) don't hide System Settings"
        )
        expect(
            Locator.frontmostSettingsWindow(
                in: [window(2, pid: otherPID, CGRect(x: 0, y: 0, width: 900, height: 700)), settingsMain],
                settingsPIDs: [settingsPID]
            ) == nil,
            "Another app's window in front means no card"
        )
        expectEqual(
            Locator.frontmostSettingsWindow(
                in: [window(3, pid: otherPID, CGRect(x: 0, y: 0, width: 200, height: 100)), settingsMain],
                settingsPIDs: [settingsPID]
            ),
            settingsMain,
            "Small windows in front are ignored"
        )
        expect(
            Locator.frontmostSettingsWindow(
                in: [window(4, pid: settingsPID, CGRect(x: 300, y: 200, width: 480, height: 300)), settingsMain],
                settingsPIDs: [settingsPID]
            ) == nil,
            "A System Settings sheet (Quit & Reopen) in front hides the card"
        )
        expect(
            Locator.frontmostSettingsWindow(in: [], settingsPIDs: [settingsPID]) == nil,
            "No windows, no card"
        )

        // CoreGraphics (top-left, y down) to AppKit (bottom-left, y up).
        expectEqual(
            Locator.appKitFrame(fromCG: CGRect(x: 100, y: 100, width: 800, height: 600), primaryScreenHeight: 1080),
            CGRect(x: 100, y: 380, width: 800, height: 600),
            "Primary screen rect flips its y"
        )
        expectEqual(
            Locator.appKitFrame(fromCG: CGRect(x: 0, y: -900, width: 800, height: 600), primaryScreenHeight: 1080),
            CGRect(x: 0, y: 1380, width: 800, height: 600),
            "A screen above the primary has negative CG y and lands above 1080 in AppKit"
        )

        // Screen choice on a two-display layout: secondary to the left of the primary.
        let primary = (frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1055))
        let left = (frame: CGRect(x: -1440, y: 200, width: 1440, height: 900), visibleFrame: CGRect(x: -1440, y: 200, width: 1440, height: 875))
        expectEqual(
            Locator.visibleFrame(containing: CGRect(x: -1200, y: 400, width: 800, height: 600), screens: [primary, left]),
            left.visibleFrame,
            "Settings on the left display uses that display"
        )
        expectEqual(
            Locator.visibleFrame(containing: CGRect(x: -200, y: 300, width: 900, height: 600), screens: [primary, left]),
            primary.visibleFrame,
            "A window straddling two displays uses the one holding most of it"
        )
        expectEqual(
            Locator.visibleFrame(containing: CGRect(x: 9000, y: 9000, width: 10, height: 10), screens: [primary, left]),
            primary.visibleFrame,
            "Off-screen falls back to the first screen"
        )

        // Placement: centered under the list column, top 44 pt inside Settings' bottom edge.
        let card = CGSize(width: 320, height: 150)
        expectEqual(
            PermissionHelperPlacement.cardFrame(
                settingsFrame: CGRect(x: 400, y: 300, width: 1000, height: 700),
                cardSize: card,
                visibleFrame: primary.visibleFrame
            ),
            CGRect(x: 852, y: 194, width: 320, height: 150),
            "Card sits centered under the app list"
        )
        expectEqual(
            PermissionHelperPlacement.cardFrame(
                settingsFrame: CGRect(x: 400, y: 20, width: 1000, height: 900),
                cardSize: card,
                visibleFrame: primary.visibleFrame
            ).minY,
            12,
            "Card never drops below the bottom of the screen"
        )
        expectEqual(
            PermissionHelperPlacement.cardFrame(
                settingsFrame: CGRect(x: 1500, y: 300, width: 1000, height: 700),
                cardSize: card,
                visibleFrame: primary.visibleFrame
            ).minX,
            1588,
            "Card never runs off the right edge"
        )
        let leftPlaced = PermissionHelperPlacement.cardFrame(
            settingsFrame: CGRect(x: -2000, y: 400, width: 800, height: 600),
            cardSize: card,
            visibleFrame: left.visibleFrame
        )
        expectEqual(leftPlaced.minX, -1428, "Card stays on a display left of the primary (negative x)")
        expect(left.visibleFrame.contains(leftPlaced), "Card fits inside the left display: \(leftPlaced)")

        // Routing from the URL Toolbox opens.
        expectEqual(PermissionHelperRoute.kind(forSettingsURL: PermissionsManager.accessibilitySettingsURL), .accessibility, "Accessibility URL")
        expectEqual(PermissionHelperRoute.kind(forSettingsURL: PermissionsManager.legacyAccessibilitySettingsURL), .accessibility, "Legacy Accessibility URL")
        expectEqual(PermissionHelperRoute.kind(forSettingsURL: PermissionsManager.screenRecordingSettingsURL), .screenRecording, "Screen Recording URL")
        expectEqual(PermissionHelperRoute.kind(forSettingsURL: PermissionsManager.inputMonitoringSettingsURL), .inputMonitoring, "Input Monitoring URL")
        expect(
            PermissionHelperRoute.kind(forSettingsURL: URL(string: "x-apple.systempreferences:com.apple.preference.dock")!) == nil,
            "Non-privacy panes get no card"
        )
    }

    static func testPermissionHelperTrackerPhases() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        let frame = CGRect(x: 100, y: 200, width: 800, height: 600)
        func settings(_ number: Int = 7, title: String? = "Accessibility") -> Locator.SettingsWindow {
            Locator.SettingsWindow(number: number, frame: frame, title: title)
        }

        do {
            var tracker = PermissionHelperTracker(startedAt: t0)
            expectEqual(tracker.step(settings: nil, settingsRunning: false, granted: false, now: t0 + 1), .wait, "Waits while System Settings launches")
            expectEqual(tracker.step(settings: nil, settingsRunning: false, granted: false, now: t0 + 7), .close, "Gives up after the startup grace")
        }
        do {
            var tracker = PermissionHelperTracker(startedAt: t0)
            expectEqual(tracker.step(settings: settings(), settingsRunning: true, granted: false, now: t0), .follow(frame), "Shows once Settings is in front")
            expectEqual(tracker.phase, .showing, "Phase becomes showing")
            expectEqual(tracker.step(settings: nil, settingsRunning: true, granted: false, now: t0 + 1), .hide, "Hides while Settings is behind another window")
            expectEqual(tracker.phase, .showing, "Hiding keeps tracking")
            expectEqual(tracker.step(settings: settings(), settingsRunning: true, granted: false, now: t0 + 2), .follow(frame), "Comes back with Settings")
            expectEqual(tracker.step(settings: nil, settingsRunning: false, granted: false, now: t0 + 3), .close, "Closes when Settings quits")
        }
        do {
            var tracker = PermissionHelperTracker(startedAt: t0)
            _ = tracker.step(settings: settings(), settingsRunning: true, granted: false, now: t0)
            let late = t0 + PermissionHelperTracker.hiddenTimeout + 1
            expectEqual(tracker.step(settings: nil, settingsRunning: true, granted: false, now: late), .close, "Gives up after Settings stays hidden too long")
        }
        do {
            var tracker = PermissionHelperTracker(startedAt: t0)
            _ = tracker.step(settings: settings(7), settingsRunning: true, granted: false, now: t0)
            expectEqual(tracker.step(settings: settings(8), settingsRunning: true, granted: false, now: t0 + 1), .close, "A different Settings window closes the card")
        }
        do {
            // Cold launch shows "Privacy & Security" before the pane; the title pins after 1 s.
            var tracker = PermissionHelperTracker(startedAt: t0)
            _ = tracker.step(settings: settings(title: "Privacy & Security"), settingsRunning: true, granted: false, now: t0)
            expectEqual(tracker.step(settings: settings(), settingsRunning: true, granted: false, now: t0 + 0.5), .follow(frame), "Early title change is fine")
            _ = tracker.step(settings: settings(), settingsRunning: true, granted: false, now: t0 + 1.2)
            expectEqual(tracker.pinnedTitle, "Accessibility", "Title pins after the delay")
            expectEqual(
                tracker.step(settings: settings(title: "Screen Recording"), settingsRunning: true, granted: false, now: t0 + 2),
                .close,
                "Switching panes closes the card"
            )
        }
        do {
            // Without Screen Recording, window titles read as nil: never close on them.
            var tracker = PermissionHelperTracker(startedAt: t0)
            _ = tracker.step(settings: settings(title: nil), settingsRunning: true, granted: false, now: t0)
            expectEqual(tracker.step(settings: settings(title: nil), settingsRunning: true, granted: false, now: t0 + 5), .follow(frame), "Nil titles keep following")
            expect(tracker.pinnedTitle == nil, "Nothing pinned without a title")
        }
        do {
            var tracker = PermissionHelperTracker(startedAt: t0)
            tracker.beginDrag()
            expectEqual(tracker.phase, .waitingForSettings, "No drag before the card is shown")
            _ = tracker.step(settings: settings(), settingsRunning: true, granted: false, now: t0)
            tracker.beginDrag()
            expectEqual(tracker.phase, .dragging, "Drag starts from showing")
            expectEqual(tracker.step(settings: nil, settingsRunning: true, granted: false, now: t0 + 1), .keep, "Card stays put during a drag")
            tracker.endDrag()
            expectEqual(tracker.phase, .showing, "Drag end returns to showing")
        }
        do {
            var tracker = PermissionHelperTracker(startedAt: t0)
            _ = tracker.step(settings: settings(), settingsRunning: true, granted: false, now: t0)
            expectEqual(tracker.step(settings: settings(), settingsRunning: true, granted: true, now: t0 + 1), .follow(frame), "Grant keeps the card to show the check")
            expectEqual(tracker.phase, .granted, "Phase becomes granted")
            expectEqual(tracker.step(settings: nil, settingsRunning: true, granted: true, now: t0 + 2), .keep, "Granted card stays while Toolbox comes forward")
        }
        do {
            var tracker = PermissionHelperTracker(startedAt: t0)
            expectEqual(tracker.step(settings: nil, settingsRunning: true, granted: true, now: t0), .close, "Granted before showing: no card")
        }
    }

    static func testPermissionHelperCardAndController() {
        expectEqual(PermissionHelperSummary.title(for: .accessibility), "Accessibility", "Title is the pane's name")
        expectEqual(PermissionHelperSummary.badge(granted: false), "Not granted", "Pending badge matches Settings rows")
        expectEqual(PermissionHelperSummary.badge(granted: true), "Granted", "Granted badge matches Settings rows")
        expectEqual(
            PermissionHelperSummary.detail(appName: "Toolbox", granted: false),
            "Turn on the switch next to Toolbox.",
            "Pending detail"
        )
        expectEqual(PermissionHelperSummary.successTitle(for: .inputMonitoring), "Input Monitoring is on", "Granted row title")
        for kind in ModulePermissionNeed.Kind.allCases {
            expect(!PermissionHelperSummary.symbol(for: kind).isEmpty, "Every permission has a symbol")
        }

        let copy = [
            PermissionHelperSummary.detail(appName: "Toolbox", granted: false),
            PermissionHelperSummary.detail(appName: "Toolbox", granted: true),
            PermissionHelperSummary.wellCaption,
            PermissionHelperSummary.waitingStatus,
            PermissionHelperSummary.grantedStatus,
            PermissionHelperSummary.successCaption,
            PermissionHelperSummary.dragHelp
        ] + ModulePermissionNeed.Kind.allCases.map { PermissionHelperSummary.successTitle(for: $0) }
        for line in copy {
            expect(!line.contains("\u{2014}"), "No em dashes in card copy: \(line)")
            expect(line.split(separator: " ").count <= 10, "Card copy stays short: \(line)")
        }

        let model = PermissionHelperModel(kind: .accessibility)
        let size = PermissionHelperPanelController.measuredCardSize(model: model)
        expectEqual(size.width, PermissionHelperView.width, "Card keeps its fixed width")
        expect((120...240).contains(size.height), "Card height stays compact: \(size.height)")
        let granted = PermissionHelperPanelController.measuredCardSize(
            model: PermissionHelperModel(kind: .accessibility, phase: .granted)
        )
        expectEqual(granted.height, size.height, "Both states share one height, so the panel never jumps")

        // Diagnostic runs (this one) never open a real panel.
        let controller = PermissionHelperPanelController.shared
        controller.show(.accessibility)
        expect(controller.trackedKind == nil, "show() is a no-op in --self-test")
        expect(controller.panelForTesting == nil, "No panel is created in --self-test")

        // Drag source: a press without movement is a click (reveal in Finder), not a drag.
        let source = AppBundleDragSourceNSView(frame: NSRect(x: 0, y: 0, width: 200, height: 48))
        var clicks = 0
        var drags = 0
        source.onClick = { clicks += 1 }
        source.onDragBegan = { drags += 1 }
        func mouse(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )!
        }
        source.mouseDown(with: mouse(.leftMouseDown, NSPoint(x: 20, y: 20)))
        source.mouseDragged(with: mouse(.leftMouseDragged, NSPoint(x: 21, y: 21)))
        source.mouseUp(with: mouse(.leftMouseUp, NSPoint(x: 21, y: 21)))
        expectEqual(clicks, 1, "A press that moves under the drag threshold counts as a click")
        expectEqual(drags, 0, "No drag below the threshold")
        expect(source.acceptsFirstMouse(for: nil), "First click works in the non-activating panel")
    }

    static func testDeveloperPermissionsTools() {
        for override in DeveloperGrantOverride.allCases {
            expectEqual(DeveloperGrantOverride(simulated: override.simulated), override, "Override round-trips: \(override)")
        }

        let permissions = PermissionsManager.shared
        let saved = ModulePermissionNeed.Kind.allCases.map { permissions.simulatedGrant($0) }
        defer {
            for (kind, value) in zip(ModulePermissionNeed.Kind.allCases, saved) {
                permissions.setSimulatedGrant(kind, value)
            }
        }

        for kind in ModulePermissionNeed.Kind.allCases {
            permissions.setSimulatedGrant(kind, false)
            expect(!permissions.isGranted(kind), "Forcing \(kind.title) off shows it as missing")
            expectEqual(permissions.simulatedGrant(kind), false, "Override reads back for \(kind.title)")
            permissions.setSimulatedGrant(kind, true)
            expect(permissions.isGranted(kind), "Forcing \(kind.title) on shows it as granted")
        }
        expect(permissions.hasSimulatedGrant, "Any override counts as a simulation")
        expect(DeveloperModeManager.shared.hasActiveSimulation, "Permission overrides light the Simulation badge")

        DeveloperModeManager.shared.resetAllSimulations()
        for kind in ModulePermissionNeed.Kind.allCases {
            expect(permissions.simulatedGrant(kind) == nil, "Reset clears the \(kind.title) override")
        }
        expect(!permissions.hasSimulatedGrant, "No overrides after reset")

        expectEqual(
            DeveloperPermissionsSummary.cardStatus(kind: nil, phase: nil, isOnScreen: false).text,
            "Closed",
            "No card"
        )
        expectEqual(
            DeveloperPermissionsSummary.cardStatus(kind: .accessibility, phase: .showing, isOnScreen: true).text,
            "Showing Accessibility",
            "Card on screen"
        )
        expectEqual(
            DeveloperPermissionsSummary.cardStatus(kind: .accessibility, phase: .showing, isOnScreen: false).text,
            "Hidden behind a window",
            "Card tracking but hidden"
        )

        expect(!DeveloperPermissionsSummary.canPlayGrant(isPreview: true, phase: .waitingForSettings), "No grant before the card shows; it would close silently")
        expect(DeveloperPermissionsSummary.canPlayGrant(isPreview: true, phase: .showing), "A showing preview can play the grant")
        expect(DeveloperPermissionsSummary.canPlayGrant(isPreview: true, phase: .dragging), "A dragging preview can play the grant")
        expect(!DeveloperPermissionsSummary.canPlayGrant(isPreview: true, phase: .granted), "Already granted")
        expect(!DeveloperPermissionsSummary.canPlayGrant(isPreview: false, phase: .showing), "Only previews fake a grant")
        var tracker = PermissionHelperTracker(startedAt: Date())
        expect(tracker.step(settings: nil, settingsRunning: true, granted: true, now: Date()) == .close, "Granted before shown closes, which is why the button waits")

        expect(DeveloperSection.allCases.contains(.permissions), "Permissions has its own Developer page")
        expect(
            DeveloperSection.permissions.subtitle.split(separator: " ").count <= 10,
            "Permissions page subtitle stays short"
        )
    }
}
