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
/// limit. It runs for any readback that misses the target, so a window that took the size
/// but not the origin is rewritten too. All AX access is injected so the policy is testable
/// without a live window.
///
/// A window that stops shrinking short of the target is not proof of a minimum either.
/// Ghostty, shrinking a tall window into a bottom-right zone, stopped one terminal row
/// above the zone height and ignored every further write of the target, yet took that
/// exact size when it was snapped from a smaller window. So before reporting an app limit,
/// `settle` draws the window in to a smaller frame centred in the zone
/// (`approachProbeFrame`) and back out to the target, so the app grows into the zone.
///
/// A readback that says "landed" is not final either: some apps take the target and then,
/// a moment later, put an older and larger size back (a late layout pass, or a stale resize
/// from the animation steps). `watchStep` decides, for the short watch that follows a
/// landed snap, whether to keep watching, write the target again, or accept the app's size.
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
        /// The window was made smaller than the target and grown back into it.
        let approachedFromBelow: Bool
    }

    static let tolerance: CGFloat = 2

    /// Share of the target size the window is shrunk to before it is grown back into the zone.
    static let approachProbeScale: CGFloat = 0.75
    /// The probe never asks for less than this (or the target, if that is smaller).
    static let approachProbeFloor = CGSize(width: 160, height: 100)

    /// The size a window that won't shrink into the target is first made, so that the target
    /// write grows it. Both dimensions shrink: in the Ghostty recording, shrinking the height
    /// alone stalled, while a resize that also changed the width went straight through.
    static func approachProbeSize(for target: CGSize) -> CGSize {
        CGSize(
            width: max(min(target.width, approachProbeFloor.width), (target.width * approachProbeScale).rounded()),
            height: max(min(target.height, approachProbeFloor.height), (target.height * approachProbeScale).rounded())
        )
    }

    /// The probe size centred in the target, so the dip reads as the window drawing in and
    /// then filling its zone, wherever the zone is. A known `minSize` raises the probe (never
    /// past the target), for windows whose minimum is known up front.
    static func approachProbeFrame(for target: CGRect, minSize: CGSize = .zero) -> CGRect {
        let probe = approachProbeSize(for: target.size)
        let size = CGSize(
            width: min(target.width, max(probe.width, minSize.width)),
            height: min(target.height, max(probe.height, minSize.height))
        )
        return CGRect(
            x: (target.midX - size.width / 2).rounded(),
            y: (target.midY - size.height / 2).rounded(),
            width: size.width,
            height: size.height
        )
    }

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
    ///
    /// With `preSnapSize`, a minimum that is no smaller than the window was before the snap
    /// explains nothing in that dimension: it can't be told apart from one that just tracks
    /// the current content size (SwiftUI-hosted windows can report that), and trusting it
    /// would skip the wait for a window that is merely slow to shrink.
    static func reportedMinSizeExplains(
        _ actual: CGRect,
        target: CGRect,
        minSize: CGSize?,
        preSnapSize: CGSize? = nil
    ) -> Bool {
        guard let minSize, minSize.width > 1 || minSize.height > 1 else { return false }
        let credibleWidth = preSnapSize.map { minSize.width < $0.width - tolerance } ?? true
        let credibleHeight = preSnapSize.map { minSize.height < $0.height - tolerance } ?? true
        let floorWidth = max(target.width, credibleWidth ? minSize.width : 0)
        let floorHeight = max(target.height, credibleHeight ? minSize.height : 0)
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
        preSnapSize: CGSize? = nil,
        timing: Timing = .standard,
        readFrame: () -> CGRect?,
        rewrite: () -> Void,
        approachMove: ((_ from: CGRect, _ to: CGRect, _ animated: Bool) -> Void)? = nil,
        forceApproach: Bool = false,
        shouldContinue: () -> Bool = { true },
        sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
        clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) -> Result {
        let landedAtOnce = matchesTarget(initialReadback, target)
        if landedAtOnce && !forceApproach {
            return Result(frame: initialReadback, outcome: .landed, rewrites: 0, approachedFromBelow: false)
        }

        var latest = initialReadback
        var rewrites = 0
        // A reported minimum that explains the overshoot skips the wait and the rewrites, but
        // not the approach from below (Ghostty's stall looked exactly like a minimum); there
        // the approach runs without animation, since it most likely can't help.
        let explainedByReportedMin = reportedMinSizeExplains(
            initialReadback, target: target, minSize: reportedMinSize, preSnapSize: preSnapSize
        )
        if !explainedByReportedMin && !landedAtOnce {
            let overallDeadline = clock() + timing.totalBudget
            latest = waitForFrame(
                target: target, from: initialReadback, timing: timing, until: overallDeadline,
                readFrame: readFrame, sleep: sleep, clock: clock
            )
            while !matchesTarget(latest, target)
                && rewrites < timing.maxRewrites
                && clock() < overallDeadline
                && shouldContinue() {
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
        }

        var approachedFromBelow = false
        if exceedsTarget(latest, target) || forceApproach, let approachMove, shouldContinue() {
            approachedFromBelow = true
            let animated = forceApproach || !explainedByReportedMin
            latest = approachFromBelow(
                target: target, from: latest, timing: timing,
                readFrame: readFrame,
                move: { from, to in approachMove(from, to, animated) },
                shouldContinue: shouldContinue, sleep: sleep, clock: clock
            )
        }

        let outcome: Outcome
        if matchesTarget(latest, target) {
            outcome = .landed
        } else if exceedsTarget(latest, target) {
            outcome = .appLimit
        } else {
            outcome = .sizeFits
        }
        return Result(frame: latest, outcome: outcome, rewrites: rewrites, approachedFromBelow: approachedFromBelow)
    }

    /// Draws the window in to the probe frame, lets the app settle there, then moves it out to
    /// the target so the app grows into it. `move` animates when snaps do. Bounded by two
    /// short waits (`maxWait` each), so a real minimum is still reported promptly.
    private static func approachFromBelow(
        target: CGRect,
        from latest: CGRect,
        timing: Timing,
        readFrame: () -> CGRect?,
        move: (_ from: CGRect, _ to: CGRect) -> Void,
        shouldContinue: () -> Bool,
        sleep: (TimeInterval) -> Void,
        clock: () -> TimeInterval
    ) -> CGRect {
        let probe = approachProbeFrame(for: target)
        move(latest, probe)
        let afterShrink = readFrame() ?? latest
        // A newer snap took over during the move: leave the window to it, without waiting.
        guard shouldContinue() else { return afterShrink }
        let shrunk = matchesTarget(afterShrink, probe)
            ? afterShrink
            : waitForFrame(
                target: probe, from: afterShrink, timing: timing, until: clock() + timing.maxWait,
                readFrame: readFrame, sleep: sleep, clock: clock
            )
        // A newer snap took over while the app settled: leave the window to it.
        guard shouldContinue() else { return shrunk }
        move(shrunk, target)
        let grown = readFrame() ?? shrunk
        if matchesTarget(grown, target) {
            return grown
        }
        return waitForFrame(
            target: target, from: grown, timing: timing, until: clock() + timing.maxWait,
            readFrame: readFrame, sleep: sleep, clock: clock
        )
    }

    // MARK: - Post-Landing Watch

    struct WatchPlan: Equatable {
        /// Delays after the snap completes at which the window is read again.
        let checkDelays: [TimeInterval]
        /// Most times the target is written again before the app's size is accepted.
        let maxReapplies: Int
        /// When the target is rewritten at the last planned check, one more check this long after.
        let trailingCheckDelay: TimeInterval

        static let standard = WatchPlan(checkDelays: [0.15, 0.4, 0.8, 1.4], maxReapplies: 2, trailingCheckDelay: 0.5)
    }

    enum WatchStep: Equatable {
        /// Still on target (or unreadable for now): check again at the next delay.
        case keepWatching
        /// Drifted off the target: write the target again.
        case reapply
        /// Grew back after every reapply: keep the app's size and fit it on screen.
        case acceptAppSize
        /// Stop watching: the user is moving it, it left the zone, or only the origin is off.
        case stop
    }

    /// One check of the post-landing watch. Only drift that still overlaps most of the zone
    /// counts as the app undoing the snap; a window that left the zone was moved on purpose.
    static func watchStep(
        current: CGRect?,
        target: CGRect,
        reapplies: Int,
        plan: WatchPlan = .standard,
        userIsInteracting: Bool
    ) -> WatchStep {
        if userIsInteracting { return .stop }
        guard let current else { return .keepWatching }
        if matchesTarget(current, target) { return .keepWatching }
        let overlap = current.intersection(target)
        let targetArea = target.width * target.height
        guard !overlap.isNull, targetArea > 0, overlap.width * overlap.height >= targetArea * 0.5 else {
            return .stop
        }
        if reapplies < plan.maxReapplies { return .reapply }
        return exceedsTarget(current, target) ? .acceptAppSize : .stop
    }

    /// The Developer fit-dip preview plays only on snaps that make the window smaller in some
    /// dimension, the only kind the real dip can follow.
    static func shouldPreviewApproach(preSnapSize: CGSize, target: CGSize) -> Bool {
        preSnapSize.width > target.width + tolerance || preSnapSize.height > target.height + tolerance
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
