import Foundation

/// What the Keyboard Lock page's Lock button can do right now. A lock in progress wins
/// over everything else, so "Unlock now" always stays available.
enum CleanLockActionState: Equatable {
    case ready
    case locked(remainingSeconds: Int)
    case paused
    case needsAccessibility

    static func resolve(
        appEnabled: Bool,
        accessibilityGranted: Bool,
        isLocked: Bool,
        remainingSeconds: Int
    ) -> CleanLockActionState {
        if isLocked { return .locked(remainingSeconds: remainingSeconds) }
        if !appEnabled { return .paused }
        if !accessibilityGranted { return .needsAccessibility }
        return .ready
    }

    /// Whether the button is clickable. When it isn't, it stays visible but greyed out.
    var isActionAllowed: Bool {
        switch self {
        case .ready, .locked: return true
        case .paused, .needsAccessibility: return false
        }
    }

    var isLocked: Bool {
        if case .locked = self { return true }
        return false
    }
}

/// One way out of a lock, listed in the "Other ways to unlock" disclosure.
struct CleanLockUnlockMethod: Identifiable, Equatable {
    let title: String
    let detail: String
    let symbolName: String
    /// Key caps shown next to the title, if any.
    let keys: [String]

    var id: String { title }
}

/// Copy and chip values for the Keyboard Lock settings page, kept out of the view so
/// self-tests can check them.
enum CleanLockSettingsSummary {
    /// Duration chips, unchanged from the earlier page.
    static let durationPresets: [Int] = [15, 30, 60, 120, 180, 300]

    /// Chip label: "15s", "1m", "90s".
    static func durationChipLabel(_ seconds: Int) -> String {
        seconds >= 60 && seconds % 60 == 0 ? "\(seconds / 60)m" : "\(seconds)s"
    }

    /// Button wording: "15 sec", "1 min", "90 sec".
    static func durationPhrase(_ seconds: Int) -> String {
        seconds >= 60 && seconds % 60 == 0 ? "\(seconds / 60) min" : "\(seconds) sec"
    }

    /// Chips to show: the presets, plus one extra chip for a saved value that matches no
    /// preset (for example one set in the JSON config), so the selection is always visible.
    static func durationChipValues(for savedSeconds: Int) -> [Int] {
        let clamped = CleanLockConfig.clampedDuration(savedSeconds)
        guard !durationPresets.contains(clamped) else { return durationPresets }
        return (durationPresets + [clamped]).sorted()
    }

    static func buttonTitle(state: CleanLockActionState, durationSeconds: Int) -> String {
        if case .locked(let remaining) = state {
            return "Unlock now (\(remaining)s)"
        }
        return "Lock for \(durationPhrase(CleanLockConfig.clampedDuration(durationSeconds)))"
    }

    static func buttonSymbol(state: CleanLockActionState) -> String {
        state.isLocked ? "lock.open.fill" : "lock.fill"
    }

    static func statusTitle(state: CleanLockActionState, lockMouseAndTrackpad: Bool) -> String {
        guard state.isLocked else { return "Ready to clean" }
        return lockMouseAndTrackpad ? "Keyboard and mouse locked" : "Keyboard locked"
    }

    static func statusDetail(state: CleanLockActionState, lockMouseAndTrackpad: Bool) -> String {
        switch state {
        case .ready:
            return lockMouseAndTrackpad
                ? "Blocks keys, clicks and scrolling."
                : "Blocks every key, including media keys."
        case .locked:
            return "Hold ⌃ ⌥ ⌘ Esc for 3 seconds to unlock early."
        case .paused:
            return "Resume Toolbox to start a lock."
        case .needsAccessibility:
            return "Allow Accessibility above to start a lock."
        }
    }

    /// Tooltip on the Lock button, including why it is greyed out.
    static func buttonHelp(state: CleanLockActionState) -> String {
        switch state {
        case .ready: return "Start the cleaning lock"
        case .locked: return "End the cleaning lock now"
        case .paused: return "Resume Toolbox first to use Keyboard Lock"
        case .needsAccessibility: return "Grant Accessibility permission first to use Keyboard Lock"
        }
    }

    /// The safety line that always stays visible on the page.
    static let safetyLine = "Unlocks by itself when the timer ends."

    static let durationSubtitle = "Any lock lasts 10 seconds to 5 minutes."

    static let otherWaysTitle = "Other ways to unlock"
    static let otherWaysSummary = "Hold ⌃ ⌥ ⌘ Esc, use Touch ID, or quit Toolbox."

    /// Every way a lock ends, matching `CleanLockModule` and `InputLockTap`.
    static let unlockMethods: [CleanLockUnlockMethod] = [
        CleanLockUnlockMethod(
            title: "Timer ends",
            detail: "Keys and clicks come back on their own at zero.",
            symbolName: "timer",
            keys: []
        ),
        CleanLockUnlockMethod(
            title: "Unlock early",
            detail: "Hold these keys together for 3 seconds.",
            symbolName: "key.fill",
            keys: ["⌃", "⌥", "⌘", "Esc"]
        ),
        CleanLockUnlockMethod(
            title: "System keys",
            detail: "Touch ID, Lock Screen (⌃ ⌘ Q) or quitting Toolbox frees input.",
            symbolName: "checkmark.shield.fill",
            keys: []
        )
    ]
}
