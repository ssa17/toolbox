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
}
