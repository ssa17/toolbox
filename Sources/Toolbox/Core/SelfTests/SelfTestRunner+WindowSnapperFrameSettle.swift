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

        func settle(target: CGRect, initial: CGRect, minSize: CGSize?) -> FrameWriteSettler.Result {
            FrameWriteSettler.settle(
                targetFrameAX: target,
                initialReadback: initial,
                reportedMinSize: minSize,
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
    }
}
