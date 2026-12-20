import AppKit

/// A damped spring described the way SwiftUI and iOS do: `response` is roughly how long
/// it takes (seconds), `dampingFraction` how much it bounces (1 = no bounce). Progress is
/// normalised so it reaches exactly 1 at `response`, which makes it usable as a timed curve.
struct HUDToastSpring: Equatable, Sendable {
    var response: TimeInterval
    var dampingFraction: Double

    /// Opening and growing: a slow, soft settle with a little give.
    static let open = HUDToastSpring(response: 0.5, dampingFraction: 0.8)
    /// Closing and shrinking: quicker, no bounce.
    static let close = HUDToastSpring(response: 0.45, dampingFraction: 1)
    /// Hover card opening: quick and confident, with a soft landing.
    static let expand = HUDToastSpring(response: 0.38, dampingFraction: 0.86)
    /// Hover card closing: crisp, with just a hint of give.
    static let collapse = HUDToastSpring(response: 0.30, dampingFraction: 0.92)
    /// Words arriving once the shape has room.
    static let content = HUDToastSpring(response: 0.34, dampingFraction: 0.88)
    /// Non-Island banner opening after its circle beat: quick and confident.
    static let bannerOpen = HUDToastSpring(response: 0.42, dampingFraction: 0.84)
    /// Non-Island banner collapsing back into its circle: crisp and clean.
    static let bannerClose = HUDToastSpring(response: 0.34, dampingFraction: 0.96)
    /// Circle appear and disappear beat for non-Island toasts.
    static let circlePop = HUDToastSpring(response: 0.18, dampingFraction: 0.86)

    /// The raw spring from 0 toward 1 at `time` seconds.
    func raw(_ time: TimeInterval) -> Double {
        guard time > 0 else { return 0 }
        let omega = 2 * Double.pi / response
        let zeta = dampingFraction
        if zeta >= 1 {
            return 1 - exp(-omega * time) * (1 + omega * time)
        }
        let damped = omega * (1 - zeta * zeta).squareRoot()
        let envelope = exp(-zeta * omega * time)
        return 1 - envelope * (cos(damped * time) + (zeta * omega / damped) * sin(damped * time))
    }

    /// Progress at `fraction` (0...1) of `response`, ending exactly at 1.
    func progress(_ fraction: Double) -> Double {
        if fraction >= 1 { return 1 }
        if fraction <= 0 { return 0 }
        return raw(fraction * response) / raw(response)
    }
}

/// Moves one window's frame along a spring, frame by frame (AppKit's own timing curves can't
/// overshoot and settle). A new animation on the same window takes over from where it is.
@MainActor
final class HUDToastFrameAnimator {
    private weak var window: NSWindow?
    private var timer: Timer?
    private var completion: (() -> Void)?

    init(window: NSWindow) {
        self.window = window
    }

    var isAnimating: Bool { timer != nil }

    func animate(to target: NSRect, spring: HUDToastSpring, completion: (() -> Void)? = nil) {
        stop()
        guard let window else { return }
        let start = window.frame
        let began = CACurrentMediaTime()
        self.completion = completion
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let window = self.window else { return }
                let fraction = (CACurrentMediaTime() - began) / spring.response
                let p = spring.progress(fraction)
                window.setFrame(Self.mix(start, target, p), display: true)
                window.invalidateShadow()
                if fraction >= 1 {
                    window.setFrame(target, display: true)
                    window.invalidateShadow()
                    self.finish()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Stops where it is, without running the completion.
    func stop() {
        timer?.invalidate()
        timer = nil
        completion = nil
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        let done = completion
        completion = nil
        done?()
    }

    nonisolated static func mix(_ a: NSRect, _ b: NSRect, _ p: Double) -> NSRect {
        let t = CGFloat(p)
        // Anchored by the top edge, so an island stays flush with the screen while it grows.
        let width = max(1, (a.width + (b.width - a.width) * t).rounded())
        let height = max(1, (a.height + (b.height - a.height) * t).rounded())
        let midX = a.midX + (b.midX - a.midX) * t
        let maxY = (a.maxY + (b.maxY - a.maxY) * t).rounded()
        return NSRect(x: (midX - width / 2).rounded(), y: maxY - height, width: width, height: height)
    }
}
