import SwiftUI

/// What the Keep Awake page's main button and status line show right now. A running timer
/// wins over everything else, so "Allow Sleep" always stays available (the module lets a
/// timer stop even while Toolbox is paused).
enum KeepAwakeActionState: Equatable {
    /// No session. `minutes` is the length the button would start (0 = no end time).
    case idle(minutes: Int)
    /// Toolbox is paused, so the timer can't start.
    case paused
    /// The timer (button, shortcut, menu bar or launch) is running. `pendingMinutes` is the
    /// "Ends after" value, which applies the next time the timer starts.
    case timer(minutes: Int, pendingMinutes: Int)
    /// An "After every wake" session is running.
    case afterWake(minutes: Int)

    static func resolve(
        appEnabled: Bool,
        sessionKind: KeepAwakeSessionKind?,
        activeMinutes: Int?,
        timerMinutes: Int,
        persistentMinutes: Int
    ) -> KeepAwakeActionState {
        switch sessionKind {
        case .temp:
            return .timer(minutes: activeMinutes ?? timerMinutes, pendingMinutes: timerMinutes)
        case .persistent where appEnabled:
            return .afterWake(minutes: activeMinutes ?? persistentMinutes)
        default:
            return appEnabled ? .idle(minutes: timerMinutes) : .paused
        }
    }

    var isTimerRunning: Bool {
        if case .timer = self { return true }
        return false
    }

    var isAwake: Bool {
        switch self {
        case .timer, .afterWake: return true
        case .idle, .paused: return false
        }
    }

    /// Whether the main button is clickable. When it isn't, it stays visible but greyed out.
    var isActionAllowed: Bool {
        self != .paused
    }
}

/// Copy, chip values and one-line summaries for the Keep Awake settings page, kept out of
/// the view so self-tests can check them (plan G10).
enum KeepAwakeSettingsSummary {
    /// Neutral tint for this page's button, chips and switches (decision 5). The module's
    /// brand color stays orange for the header, sidebar and Dashboard; orange controls here
    /// would read as a permission prompt.
    static let controlTint = ToolboxTheme.accentBlue

    // MARK: Durations (minutes, 0 = no end time)

    static let durationPresets: [Int] = [15, 30, 60, 120, 240, 0]
    static let customDurationRange: ClosedRange<Int> = 1...1440

    /// Chip label: "15m", "1h", "90m", "Never".
    static func durationChipLabel(_ minutes: Int) -> String {
        if minutes <= 0 { return "Never" }
        return minutes >= 60 && minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes)m"
    }

    /// Phrase for sentences: "15 min", "1 h", "90 min".
    static func durationPhrase(_ minutes: Int) -> String {
        minutes >= 60 && minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes) min"
    }

    static func durationHelp(_ minutes: Int) -> String {
        minutes <= 0 ? "Stay awake until you stop it" : "End after \(durationPhrase(minutes)) without activity"
    }

    // MARK: Right now

    static let rightNowTitle = "Right now"
    static let endsAfterTitle = "Ends after"
    static let endsAfterSubtitle = "Any activity restarts the countdown."

    static func statusTitle(_ state: KeepAwakeActionState) -> String {
        switch state {
        case .idle, .paused:
            return "Sleeping normally"
        case .timer(let minutes, _):
            return minutes > 0 ? "Awake · ends after \(durationPhrase(minutes)) idle" : "Awake until you stop it"
        case .afterWake:
            return "Awake after wake"
        }
    }

    static func statusDetail(_ state: KeepAwakeActionState) -> String {
        switch state {
        case .idle:
            return "Keep Awake holds off sleep for a while."
        case .paused:
            return "Resume Toolbox to start."
        case .timer(let minutes, let pending):
            return pending != minutes ? "New length applies next time." : "Your Mac won't sleep until it ends."
        case .afterWake(let minutes):
            let ends = minutes > 0 ? "Ends after \(durationPhrase(minutes)) idle." : "No end time."
            return "\(ends) Keep Awake starts the timer."
        }
    }

    static func buttonTitle(_ state: KeepAwakeActionState) -> String {
        state.isTimerRunning ? "Allow Sleep" : "Keep Awake"
    }

    static func buttonSymbol(_ state: KeepAwakeActionState) -> String {
        state.isTimerRunning ? "moon.zzz.fill" : "sun.max.fill"
    }

    /// The prominent button's tone: neutral blue to start, grey to stop. Never orange.
    static func buttonTone(_ state: KeepAwakeActionState) -> ToolboxProminentTone {
        state.isTimerRunning ? .neutral : .accent
    }

    /// Tooltip on the main button, including why it is greyed out.
    static func buttonHelp(_ state: KeepAwakeActionState) -> String {
        switch state {
        case .idle(let minutes):
            return minutes > 0 ? "Start a \(durationPhrase(minutes)) timer" : "Stay awake until you stop it"
        case .paused: return "Resume Toolbox first to start the timer"
        case .timer: return "Stop the timer and let the Mac sleep"
        case .afterWake: return "Switch to the timer"
        }
    }

    /// The one live line shown while the Mac is kept awake, e.g.
    /// "Ends in 59:12 · Next nudge 2:10 · Idle 12 s · 4 nudges".
    static func liveStats(
        remainingSeconds: Int?,
        strategy: KeepAwakeStrategy,
        preventDisplaySleep: Bool,
        nextNudgeSeconds: Int?,
        idleSeconds: Int,
        nudgeCount: Int
    ) -> String {
        var parts: [String] = []
        if let remainingSeconds {
            parts.append("Ends in \(clock(remainingSeconds))")
        } else {
            parts.append("No end time")
        }
        if nudgesApply(strategy) {
            if let nextNudgeSeconds {
                parts.append("Next nudge \(clock(nextNudgeSeconds))")
            }
        } else {
            parts.append(preventDisplaySleep ? "Screen stays on" : "Screen can sleep")
        }
        parts.append(idleSeconds < 60 ? "Idle \(max(0, idleSeconds)) s" : "Idle \(clock(idleSeconds))")
        if nudgesApply(strategy) {
            parts.append(nudgeCount == 1 ? "1 nudge" : "\(nudgeCount) nudges")
        }
        return parts.joined(separator: " · ")
    }

    /// "2:10", "59:12", "1:02:03".
    static func clock(_ totalSeconds: Int) -> String {
        let seconds = max(0, totalSeconds)
        let hours = seconds / 3600
        let mins = (seconds % 3600) / 60
        let secs = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }

    // MARK: After every wake

    static let afterWakeTitle = "After every wake"
    static let afterWakeSubtitle = "Turned on with the switch at the top of this page."
    static let stayAwakeTitle = "Stay awake for"

    static func stayAwakeSubtitle(persistentEnabled: Bool) -> String {
        persistentEnabled ? "On. Restarts each time the Mac wakes." : "Off. Used once you turn it on."
    }

    // MARK: How

    static let howTitle = "How"
    static let methodTitle = "Method"

    /// Segment order: Automatic first (the default), then the two single methods.
    static let methodOrder: [KeepAwakeStrategy] = [.both, .smartMouseJiggle, .powerAssertion]

    static func methodLabel(_ strategy: KeepAwakeStrategy) -> String {
        switch strategy {
        case .both: return "Automatic"
        case .smartMouseJiggle: return "Mouse nudge"
        case .powerAssertion: return "Power assertion"
        }
    }

    static func methodSymbol(_ strategy: KeepAwakeStrategy) -> String {
        switch strategy {
        case .both: return "bolt.shield.fill"
        case .smartMouseJiggle: return "cursorarrow.motionlines"
        case .powerAssertion: return "battery.100.bolt"
        }
    }

    /// The one caption under Method: what the selected method does.
    static func methodCaption(_ strategy: KeepAwakeStrategy) -> String {
        switch strategy {
        case .both: return "Holds the Mac awake and nudges the cursor if needed."
        case .smartMouseJiggle: return "Moves the cursor 1 px just before the screen sleeps."
        case .powerAssertion: return "Holds the Mac awake without moving the cursor."
        }
    }

    static let screenOnTitle = "Keep the screen on"

    /// The screen switch only changes the power assertion, which Mouse nudge doesn't hold.
    static func screenSwitchApplies(_ strategy: KeepAwakeStrategy) -> Bool {
        strategy != .smartMouseJiggle
    }

    static func screenOnSubtitle(_ strategy: KeepAwakeStrategy) -> String {
        screenSwitchApplies(strategy)
            ? "Stops the display from dimming or sleeping."
            : "Mouse nudge keeps the screen on by itself."
    }

    static let screenOnDisabledHelp = "Mouse nudge doesn't hold a power assertion, so this has no effect."

    // MARK: Shortcut

    static let shortcutTitle = "Start or stop the timer"
    static let shortcutSubtitle = "Works from any app."

    // MARK: Fine-tuning

    static let fineTuningTitle = "Fine-tuning"
    static let launchTitle = "Start when Toolbox opens"

    static func launchSubtitle(persistentEnabled: Bool) -> String {
        persistentEnabled ? "After every wake already starts on open." : "Starts the timer when Toolbox opens."
    }

    static func launchHelp(persistentEnabled: Bool) -> String {
        persistentEnabled
            ? "Turn off After every wake to change this."
            : "Starts the timer when Toolbox opens."
    }

    static let displaySleepTitle = "Display sleep"

    /// "10 min now · Never on power · 2 min on battery".
    static func displaySleepSummary(_ info: MacPowerSleepInfo) -> String {
        guard let active = info.activeDisplaySleepMinutes else {
            return "Couldn't read the display sleep setting."
        }
        func phrase(_ minutes: Int) -> String { minutes == 0 ? "Never" : "\(minutes) min" }
        var parts = ["\(phrase(active)) now"]
        if let ac = info.acDisplaySleepMinutes { parts.append("\(phrase(ac)) on power") }
        if let battery = info.batteryDisplaySleepMinutes { parts.append("\(phrase(battery)) on battery") }
        return parts.joined(separator: " · ")
    }

    static let refreshHelp = "Read the display sleep setting again. Refreshes every 30 s while awake."

    /// Nudge rows only matter when the method moves the cursor.
    static func nudgesApply(_ strategy: KeepAwakeStrategy) -> Bool {
        strategy != .powerAssertion
    }

    static let nudgeDisabledSubtitle = "Not used with Power assertion."
    static let nudgeDisabledHelp = "Power assertion doesn't move the cursor, so nudges are off."

    static let leadTitle = "Nudge before sleep"
    static let leadSubtitle = "How early to nudge before the screen sleeps."
    static let leadPresets: [Int] = [10, 20, 30, 60]
    static let leadRange: ClosedRange<Int> = 5...300

    static let fallbackTitle = "Backup nudge every"
    static let fallbackSubtitle = "Used when display sleep is set to Never."
    static let fallbackPresets: [Int] = [60, 120, 240, 480]
    static let fallbackRange: ClosedRange<Int> = 15...600

    /// Lead-time chip label, always in seconds: "10s", "60s", "90s".
    static func leadChipLabel(_ seconds: Int) -> String {
        "\(seconds)s"
    }

    /// Chip label for seconds: "10s", "1m", "90s".
    static func secondsChipLabel(_ seconds: Int) -> String {
        seconds >= 60 && seconds % 60 == 0 ? "\(seconds / 60)m" : "\(seconds)s"
    }

    /// Phrase for seconds: "20 s", "4 min", "90 s".
    static func secondsPhrase(_ seconds: Int) -> String {
        seconds >= 60 && seconds % 60 == 0 ? "\(seconds / 60) min" : "\(seconds) s"
    }

    /// Summary line of the collapsed Fine-tuning card.
    static func fineTuning(_ config: KeepAwakeConfig) -> String {
        var parts: [String] = []
        if config.activeOnLaunch && !config.persistentEnabled {
            parts.append("Starts when Toolbox opens")
        }
        if nudgesApply(config.strategy) {
            parts.append("Nudge \(secondsPhrase(config.jiggleLeadSeconds)) before sleep")
            parts.append("backup every \(secondsPhrase(config.fallbackJiggleIntervalSeconds))")
        }
        guard !parts.isEmpty else { return "Start on open and display sleep." }
        return parts.joined(separator: " · ")
    }
}
