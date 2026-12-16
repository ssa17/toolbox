import Foundation

extension SelfTestRunner {
    /// The floating pill must not treat stray "Mute" buttons in an idle call app (Slack video clips,
    /// menus) as a call. These cover who may open a call session, mic attribution, and label matching.
    static func testCallControlsSessionEvidence() {
        testCallSessionMicAttribution()
        testCallSessionOpenRules()
        testCallSessionOwnerKeepsSession()
        testCallControlLabelMatchingIsWordAware()
        testAlwaysListeningSystemInputIsNotACall()
    }

    private static let slackBundle = "com.tinyspeck.slackmacgap"
    private static let slackPID: pid_t = 4100

    private static func capture(_ pid: pid_t, _ bundleID: String?) -> ProcessInputCapture {
        ProcessInputCapture(pid: pid, bundleID: bundleID, deviceIDs: [])
    }

    private static func slackAttribution(_ captures: [ProcessInputCapture]) -> CallSessionEvidence.MicAttribution {
        CallSessionEvidence.micAttribution(candidatePID: slackPID, candidateBundleID: slackBundle, captures: captures)
    }

    private static func testCallSessionMicAttribution() {
        expectEqual(slackAttribution([]), .idle, "No mic capture at all is idle")
        expectEqual(slackAttribution([capture(slackPID, slackBundle)]), .candidate, "Slack's own process capturing")
        expectEqual(
            slackAttribution([capture(4200, "com.tinyspeck.slackmacgap.helper")]),
            .candidate,
            "Slack's Electron helper capturing belongs to Slack"
        )
        expectEqual(
            slackAttribution([capture(4200, "COM.TinySpeck.SlackMacGap.Helper")]),
            .candidate,
            "Bundle matching ignores case"
        )
        expectEqual(
            slackAttribution([capture(4200, "com.tinyspeck.slackmacgapx")]),
            .otherApp,
            "A bundle that only shares a prefix without a dot is another app"
        )
        expectEqual(
            slackAttribution([capture(5000, "com.superwhisper.app")]),
            .otherApp,
            "A dictation app holding the mic is not Slack's call"
        )
        expectEqual(slackAttribution([capture(5001, nil)]), .otherApp, "Unbundled daemons are not Slack's call")
        expectEqual(
            slackAttribution([capture(5000, "com.google.Chrome.helper"), capture(4200, "com.tinyspeck.slackmacgap.helper")]),
            .candidate,
            "Slack still owns its capture when another app captures too"
        )

        let faceTime = CallSessionEvidence.micAttribution(
            candidatePID: 6000,
            candidateBundleID: "com.apple.FaceTime",
            captures: [capture(887, "com.apple.avconferenced")]
        )
        expectEqual(faceTime, .candidate, "FaceTime calls capture through avconferenced")
        expectEqual(
            slackAttribution([capture(887, "com.apple.avconferenced")]),
            .otherApp,
            "A FaceTime call's capture does not belong to Slack"
        )
    }

    private static func testCallSessionOpenRules() {
        // The reported bug: Slack in front, no call, a stray "Mute" button found by Accessibility.
        expect(
            !CallSessionEvidence.mayOpenSession(passedWindowTitleGate: false, micAttribution: .idle, isCameraActive: false),
            "Idle Slack buttons must not open a call session"
        )
        expect(
            !CallSessionEvidence.mayOpenSession(passedWindowTitleGate: false, micAttribution: .otherApp, isCameraActive: false),
            "Another app's mic use must not let Slack's buttons open a session"
        )
        expect(
            !CallSessionEvidence.mayOpenSession(passedWindowTitleGate: false, micAttribution: .otherApp, isCameraActive: true),
            "A recorder using mic and camera must not let Slack's buttons open a session"
        )
        expect(
            CallSessionEvidence.mayOpenSession(passedWindowTitleGate: false, micAttribution: .candidate, isCameraActive: false),
            "A huddle capturing the mic opens a session"
        )
        expect(
            CallSessionEvidence.mayOpenSession(passedWindowTitleGate: false, micAttribution: .idle, isCameraActive: true),
            "A video call muted in-app (mic released, camera on) opens a session"
        )
        expect(
            CallSessionEvidence.mayOpenSession(passedWindowTitleGate: true, micAttribution: .idle, isCameraActive: false),
            "Google Meet (title-gated, in-page buttons) opens a session even while muted with camera off"
        )
    }

    private static func testCallSessionOwnerKeepsSession() {
        func owner(
            sessionOwner: pid_t? = slackPID,
            micLive: Bool = false,
            sinceMedia: TimeInterval? = 10
        ) -> Bool {
            CallSessionEvidence.ownerKeepsSession(
                candidatePID: slackPID,
                sessionOwnerPID: sessionOwner,
                reportsMicLive: micLive,
                secondsSinceOwnerMedia: sinceMedia
            )
        }
        let grace = CallSessionEvidence.ownerGraceWithoutMedia
        expect(owner(), "The owner stays in a call just after its mic stopped while it shows 'Unmute'")
        expect(owner(sinceMedia: grace - 1), "The owner keeps the call until the grace period ends")
        // The review's wedge: a huddle ends on a channel whose muted video clip shows "Unmute".
        expect(!owner(sinceMedia: grace), "Leftover 'Unmute' buttons cannot hold a call past the grace period")
        expect(!owner(sinceMedia: 3600), "…however long Slack stays on that channel")
        expect(!owner(micLive: true), "A 'Mute' (mic live) button with no capture by the owner is stray")
        expect(!owner(sinceMedia: nil), "An owner that never had media gets no grace")
        expect(!owner(sessionOwner: 7000), "Stray Slack buttons must not keep another app's call alive")
        expect(!owner(sessionOwner: nil), "With no session, unproven buttons are ignored")

        expect(
            CallSessionEvidence.acceptsControls(
                candidatePID: slackPID,
                sessionOwnerPID: nil,
                mayOpenSession: true,
                reportsMicLive: true,
                secondsSinceOwnerMedia: nil
            ),
            "With no session, proven buttons open one"
        )
        expect(
            CallSessionEvidence.acceptsControls(
                candidatePID: slackPID,
                sessionOwnerPID: 7000,
                mayOpenSession: true,
                reportsMicLive: false,
                secondsSinceOwnerMedia: nil
            ),
            "A live call takes the session over from another owner"
        )
        expect(
            !CallSessionEvidence.acceptsControls(
                candidatePID: slackPID,
                sessionOwnerPID: slackPID,
                mayOpenSession: false,
                reportsMicLive: false,
                secondsSinceOwnerMedia: grace + 1
            ),
            "An owner past its grace period no longer counts"
        )

        let meet = CallAppPollCandidate(pid: 1, bundleID: "com.google.Chrome", appName: "Meet", requiredWindowTitleSubstring: "Meet")
        let slack = CallAppPollCandidate(pid: 2, bundleID: slackBundle, appName: "Slack", requiredWindowTitleSubstring: nil)
        let blankGate = CallAppPollCandidate(pid: 3, bundleID: nil, appName: "X", requiredWindowTitleSubstring: "")
        expect(meet.isTitleGated, "A Meet mapping is title-gated")
        expect(!slack.isTitleGated, "Slack is not title-gated")
        expect(!blankGate.isTitleGated, "An empty title needle is not a gate")
    }

    private static func testCallControlLabelMatchingIsWordAware() {
        let classify = CallShortcutRemapper.classifyCallMuteControlLabel

        // Labels real call apps use keep working.
        expectEqual(classify("Mute (⌘ ⇧ M)", false, true), false, "Teams bare 'Mute' means live")
        expectEqual(classify("Unmute (⌘ ⇧ M)", false, true), true, "Teams bare 'Unmute' means muted")
        expectEqual(classify("Mute me", false, true), false, "'Mute me' means live")
        expectEqual(classify("Unmute me", false, true), true, "'Unmute me' means muted")
        expectEqual(classify("Turn off microphone (⌘ + d)", false, false), false, "Meet live label")
        expectEqual(classify("Turn on microphone", false, false), true, "Meet muted label")
        expectEqual(classify("Mute Audio", true, true), false, "Zoom menu 'Mute Audio'")
        expectEqual(classify("Unmute Audio", true, true), true, "Zoom menu 'Unmute Audio'")
        expectEqual(classify("Mute", true, true), false, "Bare menu 'Mute'")

        // Things you can mute that are not your call mic, and look-alike words.
        expectEqual(classify("Mute messages", false, true), nil, "'mute me' must not match 'Mute messages'")
        expectEqual(classify("Unmute mentions", false, true), nil, "Slack 'Unmute mentions'")
        expectEqual(classify("Unmute meeting reminders", false, true), nil, "'unmute me' must not match 'Unmute meeting…'")
        expectEqual(classify("Mute conversation", true, true), nil, "Slack 'Mute conversation' menu item")
        expectEqual(classify("Mute Server", true, true), nil, "Discord 'Mute Server' menu item")
        expectEqual(classify("Mute Category", true, true), nil, "Discord 'Mute Category' menu item")
        expectEqual(classify("Muted Items", true, true), nil, "'Muted …' is a list, not a mic control")
        expectEqual(classify("Mutex", true, true), nil, "A word that only starts with 'mute'")
        expectEqual(classify("The comic is on page 2", false, true), nil, "'mic is on' must not match 'comic is on'")
        expectEqual(classify("Unmute player", false, true), nil, "Media player mute is not the mic")

        let video = CallShortcutRemapper.classifyCallVideoControlLabel
        expectEqual(video("Turn off camera (⌘ + e)"), true, "Meet camera-on label")
        expectEqual(video("Start Video"), false, "Zoom camera-off label")
        expectEqual(video("This camera is only for demos"), nil, "'camera is on' must not match 'camera is only'")
        expectEqual(video("Restart video export"), nil, "'start video' must not match 'restart video'")

        expect(CallShortcutRemapper.containsWholePhrase("unmute mic", "unmute mic"), "Exact phrase")
        expect(CallShortcutRemapper.containsWholePhrase("please mute me now", "mute me"), "Phrase inside a sentence")
        expect(CallShortcutRemapper.containsWholePhrase("mute/unmute audio", "unmute audio"), "Punctuation is a word break")
        expect(!CallShortcutRemapper.containsWholePhrase("unmute mic", "mute mic"), "'mute mic' is not a whole phrase in 'unmute mic'")
        expect(!CallShortcutRemapper.containsWholePhrase("mute microphone", "mute mic"), "'mute mic' is not a whole phrase in 'mute microphone'")
        expect(
            CallShortcutRemapper.containsWholePhrase("mute messages, then mute me", "mute me"),
            "A later whole match counts after an earlier partial one"
        )
    }

    private static func testAlwaysListeningSystemInputIsNotACall() {
        let listeners = [
            "com.apple.CoreSpeech", "com.apple.corespeechd", "com.apple.corespeechd_system",
            "com.apple.assistantd", "com.apple.SiriNCService", "com.apple.accessibility.heard", " com.apple.corespeech "
        ]
        for bundleID in listeners {
            expect(
                CoreAudioController.isAlwaysListeningSystemInputBundleID(bundleID),
                "\(bundleID) listens in the background and is not a call"
            )
        }
        for bundleID in [slackBundle, "com.apple.FaceTime", "com.apple.avconferenced", "", nil] as [String?] {
            expect(
                !CoreAudioController.isAlwaysListeningSystemInputBundleID(bundleID),
                "\(bundleID ?? "nil") must still count as mic use"
            )
        }
    }
}
