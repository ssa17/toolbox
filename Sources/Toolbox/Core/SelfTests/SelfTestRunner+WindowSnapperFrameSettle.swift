import ApplicationServices
import CoreGraphics
import Foundation

extension SelfTestRunner {
    /// A window whose readbacks follow a script of (read index, rewrites so far), on a
    /// simulated clock so the settle policy's latency can be checked.
    private final class ScriptedSettleWindow {
        private let script: (_ readIndex: Int, _ rewrites: Int) -> CGRect?
        private(set) var readCount = 0
        private(set) var rewrites = 0
        private(set) var now: TimeInterval = 0

        init(_ script: @escaping (_ readIndex: Int, _ rewrites: Int) -> CGRect?) {
            self.script = script
        }

        func settle(target: CGRect, initial: CGRect, minSize: CGSize?, preSnapSize: CGSize? = nil) -> FrameWriteSettler.Result {
            FrameWriteSettler.settle(
                targetFrameAX: target,
                initialReadback: initial,
                reportedMinSize: minSize,
                preSnapSize: preSnapSize,
                readFrame: {
                    defer { self.readCount += 1 }
                    return self.script(self.readCount, self.rewrites)
                },
                rewrite: { self.rewrites += 1 },
                sleep: { self.now += $0 },
                clock: { self.now }
            )
        }
    }

    static func testWindowSnapperFrameWriteSettling() {
        // Bottom-right quarter of a 1728x1050 laptop display, snapped from a full-size window.
        let target = CGRect(x: 864, y: 541, width: 864, height: 509)
        let fullWindow = CGRect(x: 0, y: 33, width: 1728, height: 1017)
        let smallReportedMin = CGSize(width: 340, height: 160)

        // 1. Tolerance and landing predicates
        expect(!FrameWriteSettler.exceedsTarget(CGRect(x: 864, y: 541, width: 866, height: 511), target), "2pt overshoot is within tolerance")
        expect(FrameWriteSettler.exceedsTarget(CGRect(x: 864, y: 541, width: 867, height: 509), target), "3pt overshoot must count as oversized")
        expect(
            FrameWriteSettler.matchesTarget(CGRect(x: 864, y: 541, width: 700, height: 400), target),
            "A window held smaller than the target (app maximum) at the target origin counts as landed"
        )
        expect(!FrameWriteSettler.matchesTarget(CGRect(x: 700, y: 541, width: 864, height: 509), target), "Wrong origin must not count as landed")

        // 2. Ghostty case: the window ignores the first writes, then takes the rewrite.
        // Before the fix this readback was reported as "hit min size" and the big window was pinned at a clamped origin.
        do {
            let window = ScriptedSettleWindow { _, rewrites in rewrites == 0 ? fullWindow : target }
            let result = window.settle(target: target, initial: fullWindow, minSize: smallReportedMin)
            expectEqual(result.outcome, .landed, "Late-applying app must land on the target, not report a min size")
            expectEqual(result.frame, target, "Settled frame must be the target")
            expectEqual(window.rewrites, 1, "One rewrite once the window stops moving")
            expect(window.now < 0.2, "Rewrite must follow a short stability check, not the whole wait (waited \(window.now)s)")
        }

        // 3. Animated shrink lands during the wait without a rewrite
        do {
            let steps = [
                CGRect(x: 300, y: 250, width: 1500, height: 900),
                CGRect(x: 600, y: 400, width: 1200, height: 760),
                CGRect(x: 800, y: 500, width: 960, height: 600),
                target
            ]
            let window = ScriptedSettleWindow { index, _ in steps[min(index, steps.count - 1)] }
            let result = window.settle(target: target, initial: fullWindow, minSize: nil)
            expectEqual(result.outcome, .landed, "Animated shrink must land")
            expectEqual(window.rewrites, 0, "No rewrite needed once the animation lands")
        }

        // 4. App that shrinks one step per rewrite keeps getting rewrites while they make progress
        do {
            let window = ScriptedSettleWindow { _, rewrites in
                rewrites >= 2
                    ? target
                    : CGRect(x: 864, y: 541, width: 1728 - CGFloat(rewrites) * 400, height: 1017 - CGFloat(rewrites) * 250)
            }
            let result = window.settle(target: target, initial: fullWindow, minSize: nil)
            expectEqual(result.outcome, .landed, "Progressive shrink must land")
            expectEqual(window.rewrites, 2, "Rewrites continue while each one brings the window closer")
        }

        // 5. Unreported real minimum: one rewrite, no progress, report the limit quickly
        do {
            let stuck = CGRect(x: 864, y: 541, width: 1000, height: 700)
            let window = ScriptedSettleWindow { _, _ in stuck }
            let result = window.settle(target: target, initial: stuck, minSize: nil)
            expectEqual(result.outcome, .appLimit, "Window that never shrinks is an app limit")
            expectEqual(result.frame, stuck, "Limit frame is the window's actual frame")
            expectEqual(window.rewrites, 1, "Stop rewriting once a rewrite changes nothing")
            expect(window.now < 0.3, "Real limit must be reported without long waits (waited \(window.now)s)")
        }

        // 6. Reported AXMinSize that explains the overshoot short-circuits with no extra AX reads
        do {
            let atMin = CGRect(x: 864, y: 541, width: 1000, height: 700)
            let window = ScriptedSettleWindow { _, _ in atMin }
            let result = window.settle(target: target, initial: atMin, minSize: CGSize(width: 1000, height: 700))
            expectEqual(result.outcome, .appLimit, "Reported min size explaining the overshoot is an app limit")
            expectEqual(window.readCount, 0, "No settle reads when AXMinSize already explains the size")
            expectEqual(window.rewrites, 0, "No rewrites when AXMinSize already explains the size")
        }
        expect(
            !FrameWriteSettler.reportedMinSizeExplains(fullWindow, target: target, minSize: smallReportedMin),
            "A small AXMinSize must not explain a full-size readback"
        )
        expect(
            FrameWriteSettler.reportedMinSizeExplains(CGRect(x: 864, y: 541, width: 1000, height: 509), target: target, minSize: CGSize(width: 1000, height: 300)),
            "Width-only minimum explains a width-only overshoot"
        )
        expect(
            !FrameWriteSettler.reportedMinSizeExplains(fullWindow, target: target, minSize: nil),
            "No AXMinSize explains nothing"
        )

        // 7. AX timeouts while the app is busy resizing keep waiting
        do {
            let window = ScriptedSettleWindow { index, _ in index < 3 ? nil : target }
            let result = window.settle(target: target, initial: fullWindow, minSize: nil)
            expectEqual(result.outcome, .landed, "Failed reads must not end the wait early")
            expectEqual(window.rewrites, 0, "Landing after timeouts needs no rewrite")
        }

        // 8. A window that never stops changing is still bounded
        do {
            let window = ScriptedSettleWindow { index, _ in
                CGRect(x: 864, y: 541, width: 1200 + CGFloat(index % 2) * 10, height: 800)
            }
            let result = window.settle(target: target, initial: fullWindow, minSize: nil)
            expectEqual(result.outcome, .appLimit, "Jittering oversized window ends as an app limit")
            let timing = FrameWriteSettler.Timing.standard
            let bound = timing.totalBudget + timing.pollInterval + 0.01
            expect(window.now <= bound, "Settle must stay bounded (waited \(window.now)s, bound \(bound)s)")
        }

        // 9. Size lands but the origin is refused: not a min-size clamp
        do {
            let offOrigin = CGRect(x: 700, y: 541, width: 864, height: 509)
            let window = ScriptedSettleWindow { _, _ in offOrigin }
            let result = window.settle(target: target, initial: fullWindow, minSize: nil)
            expectEqual(result.outcome, .sizeFits, "Right size at the wrong origin is not an app limit")
            expect(!FrameWriteSettler.exceedsTarget(result.frame, target), "sizeFits frame must not be oversized")
        }

        // 10. Size lands but the origin lags: a rewrite puts it on target
        do {
            let offOrigin = CGRect(x: 864, y: 470, width: 864, height: 509)
            let window = ScriptedSettleWindow { _, rewrites in rewrites == 0 ? offOrigin : target }
            let result = window.settle(target: target, initial: offOrigin, minSize: nil)
            expectEqual(result.outcome, .landed, "Origin-only miss must be rewritten onto the target")
            expectEqual(window.rewrites, 1, "One rewrite fixes a lagging origin")
        }

        // 11. An AXMinSize no smaller than the window was before the snap can't short-circuit the wait
        do {
            let trackingMin = CGSize(width: 1728, height: 1017)
            expect(
                FrameWriteSettler.reportedMinSizeExplains(fullWindow, target: target, minSize: trackingMin),
                "Without the pre-snap size, a min equal to the readback explains it (old behaviour)"
            )
            expect(
                !FrameWriteSettler.reportedMinSizeExplains(fullWindow, target: target, minSize: trackingMin, preSnapSize: fullWindow.size),
                "A min that matches the window's own pre-snap size must not explain the overshoot"
            )
            expect(
                FrameWriteSettler.reportedMinSizeExplains(
                    CGRect(x: 768, y: 390, width: 960, height: 660),
                    target: target,
                    minSize: CGSize(width: 960, height: 660),
                    preSnapSize: fullWindow.size
                ),
                "A real min smaller than the pre-snap window still explains the overshoot"
            )
            let window = ScriptedSettleWindow { _, rewrites in rewrites == 0 ? fullWindow : target }
            let result = window.settle(target: target, initial: fullWindow, minSize: trackingMin, preSnapSize: fullWindow.size)
            expectEqual(result.outcome, .landed, "Slow shrink with a size-tracking AXMinSize must still land")
            expectEqual(window.rewrites, 1, "It gets the normal rewrite instead of an instant min-size report")
        }

        // 12. Cancellation (a newer snap) stops rewriting
        do {
            let stuck = CGRect(x: 864, y: 541, width: 1000, height: 700)
            var rewrites = 0
            let result = FrameWriteSettler.settle(
                targetFrameAX: target,
                initialReadback: fullWindow,
                reportedMinSize: nil,
                readFrame: { stuck },
                rewrite: { rewrites += 1 },
                shouldContinue: { false },
                sleep: { _ in },
                clock: { 0 }
            )
            expectEqual(rewrites, 0, "A cancelled settle must not write the old target again")
            expectEqual(result.outcome, .appLimit, "Cancelled settle reports what it last read")
        }

        // 13. Post-landing watch: Claude case, the window grew 77pt taller after it had landed
        do {
            let grewBack = CGRect(x: 864, y: 465, width: 864, height: 586)
            let step = { (current: CGRect?, reapplies: Int, interacting: Bool) in
                FrameWriteSettler.watchStep(current: current, target: target, reapplies: reapplies, userIsInteracting: interacting)
            }
            expectEqual(step(target, 0, false), .keepWatching, "On target keeps watching")
            expectEqual(step(nil, 0, false), .keepWatching, "An unreadable frame (AX timeout) keeps watching")
            expectEqual(step(grewBack, 0, false), .reapply, "Growing back after landing must be re-snapped")
            expectEqual(step(grewBack, 1, false), .reapply, "A second regrowth gets one more reapply")
            expectEqual(step(grewBack, 2, false), .acceptAppSize, "Still growing after every reapply: accept the app's size")
            expectEqual(step(grewBack, 0, true), .stop, "A held mouse button means the user is moving it: never fight that")
            expectEqual(
                step(CGRect(x: 864, y: 470, width: 864, height: 509), 0, false), .reapply,
                "An origin nudge after landing is re-snapped"
            )
            expectEqual(
                step(CGRect(x: 864, y: 470, width: 864, height: 509), 2, false), .stop,
                "An origin that won't hold after every reapply is left alone, not reported as a min size"
            )
            expectEqual(step(fullWindow, 0, false), .reapply, "Snapping back to the old full size overlaps the zone: re-snap")
            expectEqual(
                step(CGRect(x: -2560, y: -364, width: 1280, height: 705), 0, false), .stop,
                "A window moved away from the zone (another display) was moved on purpose"
            )
            let plan = FrameWriteSettler.WatchPlan.standard
            expect(plan.checkDelays == plan.checkDelays.sorted(), "Watch checks must run in order")
            expect((plan.checkDelays.last ?? 0) <= 1.5, "The watch must stay short (last check at \(plan.checkDelays.last ?? 0)s)")
        }

        // 14. When the watch settles for the app's size, restore still recognises the window as snapped
        do {
            var store = PreSnapFrameStore()
            let pid: pid_t = ProcessInfo.processInfo.processIdentifier + 50007
            let box = AXElementBox(AXUIElementCreateApplication(pid))
            let makeWindow: (CGRect) -> DiscoveredAXWindow = { frame in
                DiscoveredAXWindow(
                    pid: pid,
                    windowNumber: nil,
                    bundleIdentifier: "com.example.regrow",
                    appName: "Regrow",
                    title: "Main",
                    frameAX: frame,
                    isFullscreen: false,
                    isMinimized: false,
                    elementBox: box
                )
            }
            let grewBack = CGRect(x: 864, y: 465, width: 864, height: 586)
            store.recordSnap(window: makeWindow(fullWindow), preSnapFrameAX: fullWindow, appliedFrameAX: target)
            expect(
                store.lookupOriginalFrameIfSnapped(for: makeWindow(grewBack)) == nil,
                "Precondition: a 77pt regrowth is outside the record's size tolerance"
            )
            store.recordSnap(window: makeWindow(fullWindow), preSnapFrameAX: fullWindow, appliedFrameAX: grewBack)
            expectEqual(
                store.lookupOriginalFrameIfSnapped(for: makeWindow(grewBack)), fullWindow,
                "After the late clamp is recorded, restore finds the pre-snap frame"
            )
        }
    }
}
