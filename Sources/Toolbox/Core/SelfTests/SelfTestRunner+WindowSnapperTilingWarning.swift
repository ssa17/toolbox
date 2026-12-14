import Combine
import Foundation

extension SelfTestRunner {
    /// The "turn off macOS tiling" warning must follow one rule on the dashboard and on the
    /// Window Snapper page: warn only while Window Snapper is on and snapping drags.
    static func testWindowSnapperNativeTilingWarning() {
        // Apple's defaults on macOS 15+: every tiling option is on.
        let tilingOn = SnapGeometry.evaluateSequoiaTilingConflict(
            windowManagerDefaults: [:],
            macOSMajorVersion: 15
        )
        let tilingOff = SnapGeometry.evaluateSequoiaTilingConflict(
            windowManagerDefaults: [
                "EnableTilingByEdgeDrag": false,
                "EnableTopTilingByEdgeDrag": false,
                "EnableTilingOptionAccelerator": false
            ],
            macOSMajorVersion: 15
        )

        // Fresh install: Window Snapper starts off, so macOS tiling is no conflict yet and
        // the Window Snapper page must not warn when the dashboard doesn't.
        let fresh = ToolboxConfig().windowSnapper
        expectEqual(fresh.enabled, false, "Window Snapper should start disabled on a fresh install")
        expectEqual(
            tilingOn.shouldWarn(for: fresh),
            false,
            "Fresh install with macOS tiling on must not warn while Window Snapper is off"
        )

        // Turning Window Snapper on (drag snapping on by default) brings the warning up.
        var enabled = ToolboxConfig().windowSnapper
        enabled.enabled = true
        expectEqual(enabled.drag.enabled, true, "Drag snapping should default to on")
        expectEqual(
            tilingOn.shouldWarn(for: enabled),
            true,
            "Window Snapper on with drag snapping and macOS tiling on must warn"
        )
        expectEqual(
            tilingOff.shouldWarn(for: enabled),
            false,
            "Window Snapper on with every macOS tiling option off must not warn"
        )

        // Drag snapping off: macOS tiling doesn't compete with keyboard-only snapping.
        var dragOff = ToolboxConfig().windowSnapper
        dragOff.enabled = true
        dragOff.drag.enabled = false
        expectEqual(
            tilingOn.shouldWarn(for: dragOff),
            false,
            "Window Snapper with drag snapping off must not warn about macOS tiling"
        )
    }

    /// The tiling tip re-reads macOS's settings every couple of seconds while it's on screen,
    /// so a refresh that finds nothing new must not republish (and re-render the page), and
    /// turning tiling off must publish once so the tip goes away.
    static func testMacOSTilingTipRefreshPublishesOnlyChanges() {
        let tilingOn = SnapGeometry.evaluateSequoiaTilingConflict(
            windowManagerDefaults: [:],
            macOSMajorVersion: 15
        )
        let tilingOff = SnapGeometry.evaluateSequoiaTilingConflict(
            windowManagerDefaults: [
                "EnableTilingByEdgeDrag": false,
                "EnableTopTilingByEdgeDrag": false,
                "EnableTilingOptionAccelerator": false
            ],
            macOSMajorVersion: 15
        )

        let module = WindowSnapperModule()
        module.setSequoiaConflictStatusForTesting(tilingOn)
        expectEqual(module.sequoiaConflictStatus, tilingOn, "Pinned tiling status should be published")

        final class ChangeCounter { var count = 0 }
        let counter = ChangeCounter()
        let subscription = module.objectWillChange.sink { _ in counter.count += 1 }
        defer { subscription.cancel() }

        module.refreshSequoiaConflictStatus()
        module.refreshSequoiaConflictStatus()
        expectEqual(counter.count, 0, "Refreshing unchanged tiling settings must not republish")

        module.setSequoiaConflictStatusForTesting(tilingOff)
        expectEqual(counter.count, 1, "Turning tiling off must publish exactly once")
        expectEqual(
            module.sequoiaConflictStatus.hasConflictWithToolboxDrag,
            false,
            "With tiling off the tip must have nothing to show"
        )
    }

    /// **Turn Off** in the tiling tip: when macOS takes the change, the tip goes away and a
    /// toast says how to undo it; when macOS still reports tiling on, Desktop & Dock opens
    /// instead. Fake actions only, so this never changes the Mac's real System Settings.
    static func testMacOSTilingTipTurnOff() {
        let tilingOn = SnapGeometry.evaluateSequoiaTilingConflict(
            windowManagerDefaults: [:],
            macOSMajorVersion: 15
        )
        let tilingOff = SnapGeometry.evaluateSequoiaTilingConflict(
            windowManagerDefaults: Dictionary(
                uniqueKeysWithValues: SnapGeometry.sequoiaTilingPreferenceKeys.map { ($0, false as Any) }
            ),
            macOSMajorVersion: 15
        )
        expectEqual(
            tilingOff.hasConflictWithToolboxDrag,
            false,
            "Writing every key in sequoiaTilingPreferenceKeys off must clear the conflict"
        )

        final class Calls {
            var writes = 0
            var settingsOpened = 0
            var confirmations = 0
        }

        // macOS takes the change: the tip's status clears, and the user gets a confirmation.
        do {
            let module = WindowSnapperModule()
            module.setSequoiaConflictStatusForTesting(tilingOn)
            let calls = Calls()
            module.setMacOSTilingActionsForTesting(MacOSTilingActions(
                writeOff: { [weak module] in
                    calls.writes += 1
                    module?.setSequoiaConflictStatusForTesting(tilingOff)
                    return true
                },
                openSettings: { calls.settingsOpened += 1 },
                confirmTurnedOff: { calls.confirmations += 1 }
            ))

            module.turnOffMacOSTiling()
            expectEqual(calls.writes, 1, "Turn Off must write macOS's tiling settings once")
            expectEqual(
                module.sequoiaConflictStatus.hasConflictWithToolboxDrag,
                false,
                "After Turn Off works, the tip must go away"
            )
            expectEqual(calls.confirmations, 1, "Turn Off must confirm once it worked")
            expectEqual(calls.settingsOpened, 0, "Turn Off must not open Settings when it worked")
        }

        // macOS still reports tiling on (the write didn't take): fall back to Desktop & Dock.
        do {
            let module = WindowSnapperModule()
            module.setSequoiaConflictStatusForTesting(tilingOn)
            let calls = Calls()
            module.setMacOSTilingActionsForTesting(MacOSTilingActions(
                writeOff: {
                    calls.writes += 1
                    return true
                },
                openSettings: { calls.settingsOpened += 1 },
                confirmTurnedOff: { calls.confirmations += 1 }
            ))

            module.turnOffMacOSTiling()
            expectEqual(calls.settingsOpened, 1, "Turn Off must open Desktop & Dock when tiling stays on")
            expectEqual(calls.confirmations, 0, "Turn Off must not confirm when tiling stays on")
        }

        // The write itself fails: also fall back to Desktop & Dock.
        do {
            let module = WindowSnapperModule()
            module.setSequoiaConflictStatusForTesting(tilingOn)
            let calls = Calls()
            module.setMacOSTilingActionsForTesting(MacOSTilingActions(
                writeOff: { false },
                openSettings: { calls.settingsOpened += 1 },
                confirmTurnedOff: { calls.confirmations += 1 }
            ))

            module.turnOffMacOSTiling()
            expectEqual(calls.settingsOpened, 1, "Turn Off must open Desktop & Dock when the write fails")
            expectEqual(calls.confirmations, 0, "Turn Off must not confirm when the write fails")
        }
    }
}
