import AppKit
import SwiftUI

/// Shared motion: one ease-out curve and three durations, so every card, dialog and
/// panel in Toolbox moves the same way. Reduce Motion swaps movement for a short fade;
/// self-test and snapshot runs skip motion entirely.
enum ToolboxMotion {
    /// True for `--self-test` and `--snapshot-ui` runs: these check or capture a page
    /// right after a change, so page-level motion (switch transitions, intro cascades)
    /// is skipped and every view lands in its final state at once.
    static let isAutomatedRun = CommandLine.arguments.contains("--self-test")
        || CommandLine.arguments.contains("--snapshot-ui")

    /// Hover, press and small state flips.
    static let fast: Double = 0.16
    /// Backdrops, fades and most transitions.
    static let normal: Double = 0.24
    /// Things arriving: dialogs, cards, checks drawing on.
    static let slow: Double = 0.32

    /// Starts quickly and settles softly: (0.23, 1, 0.32, 1).
    static let easeOutControlPoints: (Double, Double, Double, Double) = (0.23, 1, 0.32, 1)

    static func easeOut(_ duration: Double = normal) -> Animation {
        let p = easeOutControlPoints
        return .timingCurve(p.0, p.1, p.2, p.3, duration: duration)
    }

    /// The animation to use for a change: nil in automated runs, a short fade-speed
    /// ease with Reduce Motion, otherwise the shared ease-out.
    static func animation(_ duration: Double = normal, reduceMotion: Bool) -> Animation? {
        if isAutomatedRun { return nil }
        return reduceMotion ? .easeOut(duration: fast) : easeOut(duration)
    }

    /// The same curve for AppKit window animations.
    static var easeOutTimingFunction: CAMediaTimingFunction {
        let p = easeOutControlPoints
        return CAMediaTimingFunction(controlPoints: Float(p.0), Float(p.1), Float(p.2), Float(p.3))
    }
}

/// A short side-to-side shake that dies out, for rejected input. Drive it with a counter:
/// each increment plays one shake. At whole numbers the offset is zero.
struct ToolboxShakeEffect: GeometryEffect {
    static let travel: CGFloat = 7
    static let shakesPerTrigger: CGFloat = 3
    static let duration: Double = 0.42

    var animatableData: CGFloat

    static func offset(at value: CGFloat) -> CGFloat {
        let fraction = value - floor(value)
        guard fraction > 0 else { return 0 }
        return travel * (1 - fraction) * sin(fraction * .pi * 2 * shakesPerTrigger)
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: Self.offset(at: animatableData), y: 0))
    }
}

private struct ToolboxShakeModifier: ViewModifier {
    let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .modifier(ToolboxShakeEffect(animatableData: CGFloat(trigger)))
            .animation(
                reduceMotion || ToolboxMotion.isAutomatedRun ? nil : .linear(duration: ToolboxShakeEffect.duration),
                value: trigger
            )
    }
}

extension View {
    /// Shakes once each time `trigger` goes up. Off with Reduce Motion.
    func toolboxShake(trigger: Int) -> some View {
        modifier(ToolboxShakeModifier(trigger: trigger))
    }
}
