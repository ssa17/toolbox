import SwiftUI

/// The coloured edge for the rim styles. Rim light draws in once; the others move while the
/// toast is up, and settle to their resting frame with Reduce Motion or in test runs.
struct HUDToastRim: View {
    let style: HUDToastStyle
    let color: Color
    let radius: CGFloat
    let since: Date

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// One lap of the sweep, one breath of the pulse, and Rim light's draw-in.
    static let sweepPeriod: TimeInterval = 2.0
    static let pulsePeriod: TimeInterval = 1.8
    static let traceDelay: TimeInterval = 0.14
    static let traceDuration: TimeInterval = 0.85

    private var animates: Bool {
        style.isAnimated && !reduceMotion && !ToolboxMotion.isAutomatedRun
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !animates)) { timeline in
            rim(elapsed: animates ? max(0, timeline.date.timeIntervalSince(since)) : nil)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var shape: HUDToastRoundedShape {
        HUDToastRoundedShape(cornerRadius: radius)
    }

    /// `elapsed` is nil for the still frame.
    @ViewBuilder
    private func rim(elapsed: TimeInterval?) -> some View {
        switch style {
        case .rimSweep:
            let head = elapsed.map { ($0 / Self.sweepPeriod).truncatingRemainder(dividingBy: 1) } ?? 0.12
            ZStack {
                shape.strokeBorder(color.opacity(0.35), lineWidth: 1.5)
                sweep(head: head, length: 0.24, opacity: 0.55, width: 1.5)
                sweep(head: head, length: 0.09, opacity: 1, width: 2)
                sweep(head: head, length: 0.12, opacity: 0.8, width: 7).blur(radius: 5)
            }
        case .rimPulse:
            let phase = elapsed.map { (sin($0 * 2 * .pi / Self.pulsePeriod - .pi / 2) + 1) / 2 } ?? 0.7
            ZStack {
                shape.strokeBorder(color.opacity(0.5 + 0.5 * phase), lineWidth: 1.5)
                shape.strokeBorder(color.opacity(0.55 * phase), lineWidth: 7).blur(radius: 5)
            }
        default:
            // Rim light: glows start at the top and bottom middles, wrap around the corners
            // out to the sides, join there, then hold with a soft inner glow.
            let linear = elapsed.map { min(1, max(0, ($0 - Self.traceDelay) / Self.traceDuration)) } ?? 1
            let progress = 1 - pow(1 - linear, 3)
            ZStack {
                shape.strokeBorder(color.opacity(0.22), lineWidth: 1)
                tracedFromSides(progress: progress, width: 1.5, opacity: 0.95)
                tracedFromSides(progress: progress, width: 6, opacity: 0.35).blur(radius: 4)
            }
        }
    }

    /// A segment of the edge ending at `head` (0...1 around the perimeter), wrapping past 1.
    private func sweep(head: Double, length: Double, opacity: Double, width: CGFloat) -> some View {
        let path = HUDToastEdgePath(radius: radius, inset: 1)
        let start = head - length
        let style = StrokeStyle(lineWidth: width, lineCap: .round)
        return ZStack {
            if start >= 0 {
                path.trim(from: start, to: head).stroke(color.opacity(opacity), style: style)
            } else {
                path.trim(from: 0, to: head).stroke(color.opacity(opacity), style: style)
                path.trim(from: 1 + start, to: 1).stroke(color.opacity(opacity), style: style)
            }
        }
    }

    /// Normalised perimeter ranges for Rim light at `progress` (0...1). Glows start at the
    /// top (0 / 1) and bottom (0.5) middles and grow outward; at 1 they meet at the sides
    /// (0.25 and 0.75).
    static func traceSegments(progress: Double) -> [(from: Double, to: Double)] {
        let p = max(0, min(1, progress))
        let reach = 0.25 * p
        return [
            (0, reach),
            (0.5 - reach, 0.5),
            (0.5, 0.5 + reach),
            (1 - reach, 1)
        ]
    }

    /// The edge drawn outward from the top and bottom middles, meeting at the sides.
    private func tracedFromSides(progress: Double, width: CGFloat, opacity: Double) -> some View {
        let path = HUDToastEdgePath(radius: radius, inset: 1)
        let style = StrokeStyle(lineWidth: width, lineCap: .round)
        return ZStack {
            ForEach(Array(Self.traceSegments(progress: progress).enumerated()), id: \.offset) { _, segment in
                path.trim(from: CGFloat(segment.from), to: CGFloat(segment.to))
                    .stroke(color.opacity(opacity), style: style)
            }
        }
    }
}

/// The toast's edge as a path that starts at the top centre and runs clockwise, so trims
/// sweep at an even speed and the trace can grow both ways from the top.
struct HUDToastEdgePath: Shape {
    var radius: CGFloat
    var inset: CGFloat = 0

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        let corner = max(0, min(radius - inset, r.height / 2, r.width / 2))
        var path = Path()
        path.move(to: CGPoint(x: r.midX, y: r.minY))
        path.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: corner)
        path.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: corner)
        path.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: corner)
        path.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: corner)
        path.closeSubpath()
        return path
    }
}
