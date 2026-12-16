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

    /// An app window that takes AX size writes synchronously, clamped to `minSize`, except that
    /// (like Ghostty in the 2026-12-16 recording) it ignores a height-only shrink below
    /// `stallHeight`, while a resize that also changes the width, or grows it, goes through.
    private final class StallingResizeWindow {
        private(set) var frame: CGRect
        let stallHeight: CGFloat
        let minSize: CGSize
        private(set) var rewrites = 0
        private(set) var approachMoves = 0
        private(set) var animatedMoves = 0
        private(set) var now: TimeInterval = 0
        /// Clock reading at the latest approach move.
        private(set) var lastMoveAt: TimeInterval = 0

        init(frame: CGRect, stallHeight: CGFloat = 0, minSize: CGSize = .zero) {
            self.frame = frame
            self.stallHeight = stallHeight
            self.minSize = minSize
        }

        func setSize(_ requested: CGSize) {
            let size = CGSize(width: max(requested.width, minSize.width), height: max(requested.height, minSize.height))
            let heightOnlyShrink = abs(size.width - frame.width) < 0.5 && size.height < frame.height
            if heightOnlyShrink && size.height < stallHeight { return }
            frame.size = size
        }

        /// The snap's own shrinking write order: size, position, size.
        func write(_ target: CGRect) {
            setSize(target.size)
            frame.origin = target.origin
            setSize(target.size)
        }

        /// The approach's final writes: size first when shrinking, position first when growing.
        func move(to frame: CGRect) {
            if frame.width < self.frame.width - 1 || frame.height < self.frame.height - 1 {
                setSize(frame.size)
                self.frame.origin = frame.origin
            } else {
                self.frame.origin = frame.origin
                setSize(frame.size)
            }
        }

        func settle(
            target: CGRect,
            preSnapSize: CGSize,
            reportedMinSize: CGSize? = nil,
            approach: Bool = true,
            forceApproach: Bool = false,
            shouldContinue: @escaping () -> Bool = { true }
        ) -> FrameWriteSettler.Result {
            FrameWriteSettler.settle(
                targetFrameAX: target,
                initialReadback: frame,
                reportedMinSize: reportedMinSize,
                preSnapSize: preSnapSize,
                readFrame: { self.frame },
                rewrite: {
                    self.rewrites += 1
                    self.write(target)
                },
                approachMove: approach ? { _, to, animated in
                    self.approachMoves += 1
                    if animated { self.animatedMoves += 1 }
                    self.move(to: to)
                    self.lastMoveAt = self.now
                } : nil,
                forceApproach: forceApproach,
                shouldContinue: shouldContinue,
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
            var shrinks = 0
            let result = FrameWriteSettler.settle(
                targetFrameAX: target,
                initialReadback: fullWindow,
                reportedMinSize: nil,
                readFrame: { stuck },
                rewrite: { rewrites += 1 },
                approachMove: { _, _, _ in shrinks += 1 },
                shouldContinue: { false },
                sleep: { _ in },
                clock: { 0 }
            )
            expectEqual(rewrites, 0, "A cancelled settle must not write the old target again")
            expectEqual(shrinks, 0, "A cancelled settle must not shrink the window either")
            expectEqual(result.outcome, .appLimit, "Cancelled settle reports what it last read")
            expect(!result.approachedFromBelow, "A cancelled settle never approaches from below")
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

        // 15-18: the 2026-12-16 Ghostty recording, on a 2560pt-wide display. Bottom-right zone
        // (1280,735) 1280x705; the window started at (1280,152) 1280x1288. Shrinking the height
        // stalled at 734pt (38 rows) and Toolbox reported "Ghostty hit min size (1280×734)",
        // although the same window took 705pt when snapped from a smaller size.
        let wideTarget = CGRect(x: 1280, y: 735, width: 1280, height: 705)
        let ghosttyPreSnap = CGSize(width: 1280, height: 1288)

        // 15. Stalled shrink: approaching from below lands on the zone
        do {
            let stalledAtLanding = CGRect(x: 1280, y: 735, width: 1280, height: 734)
            let old = StallingResizeWindow(frame: stalledAtLanding, stallHeight: 729)
            let oldResult = old.settle(target: wideTarget, preSnapSize: ghosttyPreSnap, approach: false)
            expectEqual(oldResult.outcome, .appLimit, "Precondition: rewrites alone reproduce the false min size")
            expectEqual(oldResult.frame.size, CGSize(width: 1280, height: 734), "Precondition: stalled at the recorded 734pt")

            let window = StallingResizeWindow(frame: stalledAtLanding, stallHeight: 729)
            let result = window.settle(target: wideTarget, preSnapSize: ghosttyPreSnap)
            expectEqual(result.outcome, .landed, "Stalled shrink must land once it's approached from below")
            expectEqual(result.frame, wideTarget, "Window ends exactly on the zone")
            expect(result.approachedFromBelow, "Result records the approach from below")
            expectEqual(window.approachMoves, 2, "One move in to the probe, one out to the zone")
            expectEqual(window.animatedMoves, 2, "An unexplained stall gets the animated dip")
            expect(window.now < 0.6, "Approach from below must stay quick (waited \(window.now)s)")

            // Third snap in the recording: from 729pt the size never changed at all.
            let nudged = StallingResizeWindow(frame: CGRect(x: 1280, y: 711, width: 1280, height: 729), stallHeight: 729)
            nudged.write(wideTarget)
            expectEqual(nudged.frame.height, 729, "Precondition: the snap's writes leave the height alone")
            let nudgedResult = nudged.settle(target: wideTarget, preSnapSize: CGSize(width: 1280, height: 729))
            expectEqual(nudgedResult.outcome, .landed, "A window that didn't shrink at all lands from below too")
            expectEqual(nudgedResult.frame, wideTarget, "And ends on the zone")

            // A min size reported at the stall height must not skip the approach.
            let reported = StallingResizeWindow(frame: stalledAtLanding, stallHeight: 729)
            let reportedResult = reported.settle(
                target: wideTarget, preSnapSize: ghosttyPreSnap, reportedMinSize: CGSize(width: 400, height: 734)
            )
            expectEqual(reportedResult.outcome, .landed, "A reported min matching the stall still gets the approach")
            expectEqual(reported.animatedMoves, 0, "Without animation, since the reported min says it probably can't help")
        }

        // 16. A real minimum is still reported, after one bounded probe
        do {
            let realMin = CGSize(width: 960, height: 660)
            let window = StallingResizeWindow(frame: fullWindow, minSize: realMin)
            window.write(target)
            let result = window.settle(target: target, preSnapSize: fullWindow.size)
            expectEqual(result.outcome, .appLimit, "A window held at its real minimum is still an app limit")
            expectEqual(result.frame.size, realMin, "It reports the real minimum")
            expect(result.approachedFromBelow, "The approach was tried first")
            expectEqual(window.animatedMoves, 2, "With no AXMinSize to go on, the dip animates")
            expect(window.now < 0.7, "A real minimum must still be reported promptly (waited \(window.now)s)")

            let reported = StallingResizeWindow(frame: fullWindow, minSize: realMin)
            reported.write(target)
            let reportedResult = reported.settle(target: target, preSnapSize: fullWindow.size, reportedMinSize: realMin)
            expectEqual(reportedResult.outcome, .appLimit, "A reported real minimum stays an app limit")
            expectEqual(reported.rewrites, 0, "No plain rewrites when AXMinSize explains it")
            expectEqual(reported.approachMoves, 2, "But the approach from below still runs once")
            expectEqual(reported.animatedMoves, 0, "Instantly: no visible wobble for an app that says it can't fit")
        }

        // 17. Probe size: three quarters of the zone, never below a small floor
        expectEqual(
            FrameWriteSettler.approachProbeSize(for: wideTarget.size), CGSize(width: 960, height: 529),
            "Probe is 75% of the zone"
        )
        expectEqual(
            FrameWriteSettler.approachProbeSize(for: CGSize(width: 200, height: 120)), CGSize(width: 160, height: 100),
            "Probe stops at the 160x100 floor"
        )
        expectEqual(
            FrameWriteSettler.approachProbeSize(for: CGSize(width: 150, height: 90)), CGSize(width: 150, height: 90),
            "A zone under the floor is never probed below its own size"
        )
        expectEqual(
            FrameWriteSettler.approachProbeFrame(for: wideTarget), CGRect(x: 1440, y: 823, width: 960, height: 529),
            "The probe frame is centred in the zone, so the dip draws in and fills out evenly"
        )
        expectEqual(
            FrameWriteSettler.approachProbeFrame(for: target, minSize: CGSize(width: 340, height: 328)),
            CGRect(x: 972, y: 605, width: 648, height: 382),
            "A small minimum (Toolbox's own window) leaves the probe alone"
        )
        expectEqual(
            FrameWriteSettler.approachProbeFrame(for: target, minSize: CGSize(width: 700, height: 450)),
            CGRect(x: 946, y: 571, width: 700, height: 450),
            "A known minimum raises the probe and keeps it centred"
        )
        expectEqual(
            FrameWriteSettler.approachProbeFrame(for: target, minSize: CGSize(width: 900, height: 600)),
            target,
            "A minimum above the zone caps the probe at the zone itself"
        )
        let breakpoint = MainWindowController.compactSidebarBreakpoint
        expectEqual(
            AXWindowController.selfFitDipProbeMinSize(windowMinSize: CGSize(width: 340, height: 328), finalWidth: 864),
            CGSize(width: breakpoint, height: 328),
            "Toolbox's window never dips into its compact sidebar layout when the zone is wider"
        )
        expectEqual(
            FrameWriteSettler.approachProbeFrame(
                for: CGRect(x: 864, y: 542, width: 864, height: 508),
                minSize: AXWindowController.selfFitDipProbeMinSize(windowMinSize: CGSize(width: 340, height: 328), finalWidth: 864)
            ).width,
            breakpoint,
            "So its probe in an 864-wide zone stops at the compact width"
        )
        expectEqual(
            AXWindowController.selfFitDipProbeMinSize(windowMinSize: CGSize(width: 340, height: 328), finalWidth: 600),
            CGSize(width: 340, height: 328),
            "A zone already in the compact layout keeps the window's own minimum"
        )

        // 18. The approach only runs for an oversized window, and stops for a newer snap
        do {
            let offOrigin = CGRect(x: 700, y: 541, width: 864, height: 509)
            var shrinks = 0
            let result = FrameWriteSettler.settle(
                targetFrameAX: target,
                initialReadback: offOrigin,
                reportedMinSize: nil,
                readFrame: { offOrigin },
                rewrite: {},
                approachMove: { _, _, _ in shrinks += 1 },
                sleep: { _ in },
                clock: { 0 }
            )
            expectEqual(result.outcome, .sizeFits, "Right size at the wrong origin stays sizeFits")
            expectEqual(shrinks, 0, "A window that already fits is never shrunk")

            // A newer snap takes over while the probe settles.
            let window = StallingResizeWindow(frame: CGRect(x: 1280, y: 735, width: 1280, height: 734), stallHeight: 729)
            let cancelled = window.settle(target: wideTarget, preSnapSize: ghosttyPreSnap, shouldContinue: { window.approachMoves == 0 })
            expectEqual(window.approachMoves, 1, "Precondition: the move in to the probe ran")
            expectEqual(
                cancelled.frame, FrameWriteSettler.approachProbeFrame(for: wideTarget),
                "Superseded mid-approach: the window is not moved out to the old zone"
            )

            // Superseded while an app at its real minimum would still be settling: no wait at all.
            let held = StallingResizeWindow(frame: fullWindow, minSize: CGSize(width: 960, height: 660))
            held.write(target)
            _ = held.settle(target: target, preSnapSize: fullWindow.size, shouldContinue: { held.approachMoves == 0 })
            expectEqual(held.approachMoves, 1, "Precondition: the move in to the probe ran")
            expectEqual(held.now, held.lastMoveAt, "A superseded approach returns without waiting for the app")
        }

        // 18b. Toolbox's own dip stops if anything moved its window between legs
        do {
            let expected = CGRect(x: 864, y: 33, width: 864, height: 508)
            expect(
                AXWindowController.selfFitDipLegMayRun(generation: 3, currentGeneration: 3, windowFrame: expected, expectedFrame: expected),
                "The next leg runs when the window is where the last one left it"
            )
            expect(
                AXWindowController.selfFitDipLegMayRun(
                    generation: 3, currentGeneration: 3,
                    windowFrame: expected.offsetBy(dx: 1, dy: -1), expectedFrame: expected
                ),
                "Sub-point rounding still counts as in place"
            )
            expect(
                !AXWindowController.selfFitDipLegMayRun(generation: 3, currentGeneration: 4, windowFrame: expected, expectedFrame: expected),
                "A newer Toolbox snap or resize stops the dip"
            )
            expect(
                !AXWindowController.selfFitDipLegMayRun(
                    generation: 3, currentGeneration: 3,
                    windowFrame: CGRect(x: 864, y: 33, width: 864, height: 400), expectedFrame: expected
                ),
                "A native resize in between stops the dip, even to a smaller size"
            )
            expect(
                !AXWindowController.selfFitDipLegMayRun(
                    generation: 3, currentGeneration: 3,
                    windowFrame: expected.offsetBy(dx: -40, dy: 0), expectedFrame: expected
                ),
                "So does moving the window"
            )
        }

        // 19. Developer preview: a window that landed at once still plays the animated dip
        do {
            let window = StallingResizeWindow(frame: wideTarget)
            let result = window.settle(target: wideTarget, preSnapSize: ghosttyPreSnap, forceApproach: true)
            expectEqual(result.outcome, .landed, "The previewed dip ends on the zone")
            expectEqual(result.frame, wideTarget, "And exactly on it")
            expect(result.approachedFromBelow, "The preview is logged like a real dip")
            expectEqual(window.approachMoves, 2, "Previewed dip moves in, then out")
            expectEqual(window.animatedMoves, 2, "Previewed dip animates")
            expectEqual(window.rewrites, 0, "No plain rewrites for a window that already landed")

            let unforced = StallingResizeWindow(frame: wideTarget)
            _ = unforced.settle(target: wideTarget, preSnapSize: ghosttyPreSnap)
            expectEqual(unforced.approachMoves, 0, "Without the preview, a landed window is left alone")
        }

        // 20. The preview only plays on snaps that make the window smaller
        expect(
            FrameWriteSettler.shouldPreviewApproach(preSnapSize: ghosttyPreSnap, target: wideTarget.size),
            "A tall window snapped into a shorter zone previews the dip"
        )
        expect(
            FrameWriteSettler.shouldPreviewApproach(preSnapSize: CGSize(width: 1400, height: 705), target: wideTarget.size),
            "Narrowing alone counts as shrinking"
        )
        expect(
            !FrameWriteSettler.shouldPreviewApproach(preSnapSize: CGSize(width: 1114, height: 577), target: wideTarget.size),
            "A snap that grows the window never previews the dip"
        )
        expect(
            !FrameWriteSettler.shouldPreviewApproach(preSnapSize: wideTarget.size, target: wideTarget.size),
            "A same-size move never previews the dip"
        )
    }
}
