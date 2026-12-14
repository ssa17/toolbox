import CoreGraphics
import Foundation

/// Decides whether a window that reads back larger than its snap target really hit the
/// app's minimum size, or simply had not finished applying the AX writes yet.
///
/// A readback taken straight after the AX size/position writes is not proof of a minimum
/// size. Apps can apply those writes late: AppKit animates them while the app's
/// `AXEnhancedUserInterface` is on, and SwiftUI-hosted windows (Ghostty, for one) only let
/// go of the old content size on their next layout pass. Taking that transient frame as a
/// hard limit made a keyboard snap of a large window into a small zone report "hit min
/// size" and then pin the still-large window at a clamped origin, although the app takes
/// the target size fine (the same snap works when the window starts out smaller).
///
/// `settle` waits for the window to land or stop moving, rewrites the target for as long
/// as the rewrites bring the window closer, and only then reports the size as the app's
/// limit. All AX access is injected so the policy is testable without a live window.
enum FrameWriteSettler {
    struct Timing: Equatable {
        /// Delay between readbacks while waiting for the window to land.
        let pollInterval: TimeInterval
        /// Longest a single wait may last while the frame keeps changing.
        let maxWait: TimeInterval
        /// Consecutive unchanged readbacks that mean the window stopped moving.
        let stableReads: Int
        /// Most target rewrites before accepting the size as the app's limit.
        let maxRewrites: Int
        /// Cap on the whole settle, so a window that never stops changing cannot hold the AX queue.
        let totalBudget: TimeInterval

        static let standard = Timing(pollInterval: 0.03, maxWait: 0.45, stableReads: 3, maxRewrites: 3, totalBudget: 1.0)
    }

    enum Outcome: Equatable {
        /// The window reached the target size and origin.
        case landed
        /// The window fits the target size but did not take the target origin.
        case sizeFits
        /// The window stayed larger than the target: a real minimum size.
        case appLimit
    }

    struct Result: Equatable {
        let frame: CGRect
        let outcome: Outcome
        let rewrites: Int
    }

    static let tolerance: CGFloat = 2

    static func exceedsTarget(_ actual: CGRect, _ target: CGRect, tolerance: CGFloat = tolerance) -> Bool {
        actual.width > target.width + tolerance || actual.height > target.height + tolerance
    }

    /// Landed: no larger than the target and at the target origin. A window smaller than
    /// the target (an app maximum) still counts, since rewriting would not change it.
    static func matchesTarget(_ actual: CGRect, _ target: CGRect, tolerance: CGFloat = tolerance) -> Bool {
        !exceedsTarget(actual, target, tolerance: tolerance)
            && abs(actual.minX - target.minX) <= tolerance
            && abs(actual.minY - target.minY) <= tolerance
    }

    /// True when the app's reported `AXMinSize` accounts for the whole overshoot, so the
    /// readback is the real floor and waiting for it to shrink would only add latency.
    static func reportedMinSizeExplains(_ actual: CGRect, target: CGRect, minSize: CGSize?) -> Bool {
        guard let minSize, minSize.width > 1 || minSize.height > 1 else { return false }
        let floorWidth = max(target.width, minSize.width)
        let floorHeight = max(target.height, minSize.height)
        return actual.width <= floorWidth + tolerance && actual.height <= floorHeight + tolerance
    }

    /// Re-reads the frame until it matches the target, stops changing, or `maxWait` (or the
    /// settle's overall deadline) passes. A failed read (AX timeout while the app is busy
    /// resizing) keeps waiting.
    static func waitForFrame(
        target: CGRect,
        from initial: CGRect,
        timing: Timing,
        until overallDeadline: TimeInterval,
        readFrame: () -> CGRect?,
        sleep: (TimeInterval) -> Void,
        clock: () -> TimeInterval
    ) -> CGRect {
        var latest = initial
        var unchangedReads = 0
        let deadline = min(clock() + timing.maxWait, overallDeadline)
        while clock() < deadline {
            sleep(timing.pollInterval)
            guard let frame = readFrame() else { continue }
            if matchesTarget(frame, target) {
                return frame
            }
            if framesEqual(frame, latest) {
                unchangedReads += 1
                if unchangedReads >= timing.stableReads {
                    return frame
                }
            } else {
                unchangedReads = 0
            }
            latest = frame
        }
        return latest
    }

    static func settle(
        targetFrameAX target: CGRect,
        initialReadback: CGRect,
        reportedMinSize: CGSize?,
        timing: Timing = .standard,
        readFrame: () -> CGRect?,
        rewrite: () -> Void,
        sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
        clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) -> Result {
        if matchesTarget(initialReadback, target) {
            return Result(frame: initialReadback, outcome: .landed, rewrites: 0)
        }
        if reportedMinSizeExplains(initialReadback, target: target, minSize: reportedMinSize) {
            return Result(frame: initialReadback, outcome: .appLimit, rewrites: 0)
        }

        let overallDeadline = clock() + timing.totalBudget
        var latest = waitForFrame(
            target: target, from: initialReadback, timing: timing, until: overallDeadline,
            readFrame: readFrame, sleep: sleep, clock: clock
        )
        var rewrites = 0
        while !matchesTarget(latest, target) && rewrites < timing.maxRewrites && clock() < overallDeadline {
            let before = latest
            rewrite()
            rewrites += 1
            latest = readFrame() ?? latest
            if !matchesTarget(latest, target) {
                latest = waitForFrame(
                    target: target, from: latest, timing: timing, until: overallDeadline,
                    readFrame: readFrame, sleep: sleep, clock: clock
                )
            }
            if distance(latest, to: target) >= distance(before, to: target) - tolerance {
                break
            }
        }

        let outcome: Outcome
        if matchesTarget(latest, target) {
            outcome = .landed
        } else if exceedsTarget(latest, target) {
            outcome = .appLimit
        } else {
            outcome = .sizeFits
        }
        return Result(frame: latest, outcome: outcome, rewrites: rewrites)
    }

    private static func framesEqual(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) <= 0.5
            && abs(lhs.minY - rhs.minY) <= 0.5
            && abs(lhs.width - rhs.width) <= 0.5
            && abs(lhs.height - rhs.height) <= 0.5
    }

    private static func distance(_ frame: CGRect, to target: CGRect) -> CGFloat {
        abs(frame.minX - target.minX)
            + abs(frame.minY - target.minY)
            + max(0, frame.width - target.width)
            + max(0, frame.height - target.height)
    }
}
