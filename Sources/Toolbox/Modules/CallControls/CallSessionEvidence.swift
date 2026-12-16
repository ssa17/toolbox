import Foundation

/// A running call app whose Accessibility tree the call poll inspects for mute/camera buttons.
struct CallAppPollCandidate: Equatable, Sendable {
    let pid: pid_t
    let bundleID: String?
    let appName: String
    let requiredWindowTitleSubstring: String?

    /// The mapping only counts windows whose title contains `requiredWindowTitleSubstring` (Google Meet).
    var isTitleGated: Bool { !(requiredWindowTitleSubstring ?? "").isEmpty }
}

/// Decides when a mute or camera button found in a call app's Accessibility tree counts as a live call.
///
/// A button alone is weak evidence. Slack's video-clip players, app menus and leftover UI carry
/// "Mute"/"Unmute" labels while no call is running, and counting them as a call showed the floating
/// pill over an idle Slack window. So a native app's controls may only *open* a call session while
/// call media is live and belongs to that app. Once the owner's own media stops, its buttons keep the
/// session alive only for a short grace period, never on a "Mute" button that claims the mic is live,
/// and any other app with a live call takes the session over. Native call apps keep capturing the mic
/// while muted, so a call that has really ended is the usual reason the owner's media stops.
enum CallSessionEvidence {
    /// How long a session's owner may keep its call alive on buttons alone after its own mic or camera
    /// use stopped. It bridges device switches and stream restarts, while a stray button in an app whose
    /// call ended (a muted Slack video clip showing "Unmute") cannot hold the pill up for longer.
    static let ownerGraceWithoutMedia: TimeInterval = 90

    /// Who is capturing the microphone, as seen from one call app.
    enum MicAttribution: Equatable, Sendable {
        /// Nothing is capturing the mic.
        case idle
        /// The call app itself, one of its helper or child processes, or a system service that runs its calls.
        case candidate
        /// Only other processes are capturing: a dictation tool, a browser tab, another call app, a daemon.
        case otherApp
    }

    /// System services that capture the mic on behalf of a call app instead of the app's own process
    /// (FaceTime calls run in `avconferenced`). Keys and values are lowercased bundle identifiers.
    static let callServiceBundleIDsByApp: [String: [String]] = [
        "com.apple.facetime": ["com.apple.avconferenced", "com.apple.telephonyutilities"]
    ]

    static func micAttribution(
        candidatePID: pid_t,
        candidateBundleID: String?,
        captures: [ProcessInputCapture]
    ) -> MicAttribution {
        guard !captures.isEmpty else { return .idle }
        let ownBundleIDs = ownCaptureBundleIDs(for: candidateBundleID)
        for capture in captures {
            if capture.pid == candidatePID || capture.ancestorPIDs.contains(candidatePID) { return .candidate }
            guard let raw = capture.bundleID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !raw.isEmpty else {
                continue
            }
            // Electron and Chromium apps capture audio in helper processes such as `<bundle id>.helper`.
            if ownBundleIDs.contains(where: { raw == $0 || raw.hasPrefix($0 + ".") }) {
                return .candidate
            }
        }
        return .otherApp
    }

    /// Whether controls found in a call app may open a new call session.
    static func mayOpenSession(
        passedWindowTitleGate: Bool,
        micAttribution: MicAttribution,
        isCameraActive: Bool
    ) -> Bool {
        // Title-gated calls (Google Meet in a browser) already need a matching window title plus in-page
        // call buttons (a bare "Mute" is ignored there), and the browser may stop capturing the mic
        // while you are muted.
        if passedWindowTitleGate { return true }
        switch micAttribution {
        case .candidate:
            return true
        case .idle:
            // Muted in a video call whose app released the mic: only the camera says a call is running.
            return isCameraActive
        case .otherApp:
            // The live media belongs to someone else (dictation, a recorder, another call), so this
            // app's buttons say nothing about a call of its own.
            return false
        }
    }

    /// Whether the session's owner keeps its call alive on buttons alone (its controls failed
    /// `mayOpenSession`, so it has no live mic or camera of its own).
    /// - Parameters:
    ///   - reportsMicLive: the button found says the mic is live ("Mute"). With no capture by this app
    ///     that contradicts a call, so the button is stray.
    ///   - secondsSinceOwnerMedia: time since the owner last had live media, or `nil` if never.
    static func ownerKeepsSession(
        candidatePID: pid_t,
        sessionOwnerPID: pid_t?,
        reportsMicLive: Bool,
        secondsSinceOwnerMedia: TimeInterval?
    ) -> Bool {
        guard let sessionOwnerPID, sessionOwnerPID == candidatePID, !reportsMicLive,
              let secondsSinceOwnerMedia else {
            return false
        }
        return secondsSinceOwnerMedia < ownerGraceWithoutMedia
    }

    /// Whether controls found in `candidatePID` count toward a call session right now.
    static func acceptsControls(
        candidatePID: pid_t,
        sessionOwnerPID: pid_t?,
        mayOpenSession: Bool,
        reportsMicLive: Bool,
        secondsSinceOwnerMedia: TimeInterval?
    ) -> Bool {
        mayOpenSession || ownerKeepsSession(
            candidatePID: candidatePID,
            sessionOwnerPID: sessionOwnerPID,
            reportsMicLive: reportsMicLive,
            secondsSinceOwnerMedia: secondsSinceOwnerMedia
        )
    }

    private static func ownCaptureBundleIDs(for candidateBundleID: String?) -> [String] {
        guard let own = candidateBundleID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !own.isEmpty else {
            return []
        }
        return [own] + (callServiceBundleIDsByApp[own] ?? [])
    }
}
