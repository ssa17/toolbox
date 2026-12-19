import Foundation

/// Copy for the Scroll Direction settings page, kept in model code so self-tests can check it
/// (page grammar G10).
enum ScrollDirectionSettingsSummary {
    /// Section and disclosure titles.
    static let deviceSectionTitle = "Device to flip"
    static let shortcutSectionTitle = "Shortcut"
    static let shortcutTitle = "Turn on or off"
    static let shortcutSubtitle = "Flip scrolling on or off from any app."
    static let testPadTitle = "Test your mouse and trackpad"
    static let testPadSummary = "See which device macOS reports when you scroll."

    /// Device card title.
    static func cardTitle(for target: ScrollTarget) -> String {
        switch target {
        case .mouse: return "Mouse wheel"
        case .trackpad: return "Trackpad"
        }
    }

    /// Device card subtitle: one short line.
    static func cardSubtitle(for target: ScrollTarget) -> String {
        switch target {
        case .mouse: return "Classic wheels. The trackpad stays as is."
        case .trackpad: return "Trackpad gestures and smooth mice like Magic Mouse."
        }
    }

    static func cardSymbol(for target: ScrollTarget) -> String {
        switch target {
        case .mouse: return "computermouse"
        case .trackpad: return "rectangle.and.hand.point.up.left"
        }
    }

    /// Caption under the device cards: what gets flipped and what keeps the system setting.
    static func caption(for target: ScrollTarget) -> String {
        switch target {
        case .mouse: return "Flips only the mouse wheel. The trackpad follows System Settings."
        case .trackpad: return "Flips only the trackpad. The mouse wheel follows System Settings."
        }
    }

    /// One-line status under the test pad.
    static func testStatus(
        isEnabled: Bool,
        accessibilityGranted: Bool,
        target: ScrollTarget,
        observed: ScrollTarget?
    ) -> String {
        let device = target.label.lowercased()
        guard isEnabled else {
            if !accessibilityGranted {
                return "Allow Accessibility and turn this on to flip the \(device)."
            }
            return "Turn this on, then scroll with your \(device) to check."
        }
        guard let observed else {
            return "Waiting for the first scroll from your mouse or trackpad."
        }
        if observed == target {
            return "Flipping \(observed.label.lowercased()) scrolling as intended."
        }
        return "Your device scrolls like a \(observed.label.lowercased()). Pick \(cardTitle(for: observed)) to flip it."
    }

    /// What the pad last saw, e.g. "Mouse, line events".
    static func detectedDevice(_ device: ScrollTarget) -> String {
        switch device {
        case .mouse: return "Mouse, line events"
        case .trackpad: return "Trackpad, pixel events"
        }
    }

    static func direction(movingUp: Bool) -> String {
        movingUp ? "Moving up" : "Moving down"
    }

    static let padIdleHint = "Hover here and scroll with your mouse or trackpad."
}
