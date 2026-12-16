import Foundation

extension SelfTestRunner {
    /// The mic shortcut must only go to an app that is actually in a call. Before, an idle frontmost
    /// Slack (or a background Slack with a stray "Mute" button) took it, Slack ignored it, and Toolbox
    /// still reported "Mic Muted · Slack" while the mic stayed live.
    static func testCallControlsRoutingEvidence() {
        testIdleFrontmostCallAppDoesNotTakeMicShortcut()
        testFrontmostCallAppInACallStillGetsMicShortcut()
        testIdleRuleOnlyAppliesToMicShortcut()
        testRoutingSnapshotsOnlyTrustCallEvidence()
        testMicCaptureByChildProcessBelongsToApp()
    }

    private static let routeMic = ShortcutSpec(key: "space", modifiers: [.control, .option, .command])
    private static let routeSlackPID: pid_t = 4100
    private static let routeZoomPID: pid_t = 4200
    private static let routeChromePID: pid_t = 4300

    private static var routeMappings: [CallAppShortcutMapping] {
        CallAppShortcutMapping.defaults.map { mapping in
            var enabled = mapping
            enabled.enabled = true
            return enabled
        }
    }

    private static func slackSnapshot(audio: Bool = false, controls: Bool? = nil) -> RunningCallAppSnapshot {
        RunningCallAppSnapshot(
            bundleIdentifier: "com.tinyspeck.slackmacgap",
            pid: routeSlackPID,
            windowTitles: ["general - Slack"],
            hasActiveCallControl: controls,
            hasActiveAudioInput: audio
        )
    }

    private static let routeVideo = ShortcutSpec(key: "m", modifiers: [.control, .option, .command])

    private static func micDecision(
        frontBundle: String,
        frontPID: pid_t,
        frontTitle: String? = nil,
        running: [RunningCallAppSnapshot],
        scope: CallOverrideScope = .everywhere,
        callActive: Bool = false,
        pressing pressed: ShortcutSpec = routeMic,
        mappings: [CallAppShortcutMapping] = routeMappings
    ) -> CallRemapDecision {
        CallShortcutRemapper.resolveDecision(
            keyCode: UInt16(pressed.carbonKeyCode ?? 49),
            modifiers: pressed.modifiers,
            eventUserData: 0,
            micShortcut: routeMic,
            videoShortcut: routeVideo,
            overrideScope: scope,
            mappings: mappings,
            frontmostBundleID: frontBundle,
            frontmostPID: frontPID,
            frontmostWindowTitle: frontTitle,
            runningApps: running,
            isCallActivityActive: callActive
        )
    }

    private static func remapTargetID(_ decision: CallRemapDecision) -> String? {
        if case .remap(_, let app, _, _, _) = decision { return app.id }
        return nil
    }

    private static func testIdleFrontmostCallAppDoesNotTakeMicShortcut() {
        let idleSlack = micDecision(frontBundle: "com.tinyspeck.slackmacgap", frontPID: routeSlackPID, running: [slackSnapshot()])
        expectEqual(idleSlack, .globalHardwareOnly(action: .mic), "Idle frontmost Slack: the mic shortcut mutes the mic itself")

        let strayButtons = micDecision(
            frontBundle: "com.tinyspeck.slackmacgap",
            frontPID: routeSlackPID,
            running: [slackSnapshot(controls: false)]
        )
        expectEqual(strayButtons, .globalHardwareOnly(action: .mic), "Rejected Slack buttons are not a call")

        let appOnlyScope = micDecision(
            frontBundle: "com.tinyspeck.slackmacgap",
            frontPID: routeSlackPID,
            running: [slackSnapshot()],
            scope: .activeCallAppOnly
        )
        expectEqual(appOnlyScope, .passThrough, "Call-app-only scope leaves the key alone when Slack is idle")

        let zoomCall = RunningCallAppSnapshot(
            bundleIdentifier: "us.zoom.xos",
            pid: routeZoomPID,
            windowTitles: ["Zoom Meeting"],
            hasActiveAudioInput: true
        )
        let backgroundZoom = micDecision(
            frontBundle: "com.tinyspeck.slackmacgap",
            frontPID: routeSlackPID,
            running: [slackSnapshot(), zoomCall],
            callActive: true
        )
        expectEqual(remapTargetID(backgroundZoom), "zoom", "Idle frontmost Slack no longer steals the shortcut from a Zoom call")
    }

    private static func testFrontmostCallAppInACallStillGetsMicShortcut() {
        let huddle = micDecision(
            frontBundle: "com.tinyspeck.slackmacgap",
            frontPID: routeSlackPID,
            running: [slackSnapshot(audio: true)],
            callActive: true
        )
        expectEqual(remapTargetID(huddle), "slack", "Slack capturing the mic (huddle) gets the shortcut")

        let mutedHuddle = micDecision(
            frontBundle: "com.tinyspeck.slackmacgap",
            frontPID: routeSlackPID,
            running: [slackSnapshot(controls: true)],
            callActive: true
        )
        expectEqual(remapTargetID(mutedHuddle), "slack", "Slack owning the call session (muted, mic released) gets the shortcut")

        let unknownFront = micDecision(frontBundle: "com.tinyspeck.slackmacgap", frontPID: routeSlackPID, running: [])
        expectEqual(remapTargetID(unknownFront), "slack", "Without a snapshot yet, the frontmost call app keeps the shortcut")

        let unattributedCall = micDecision(
            frontBundle: "com.tinyspeck.slackmacgap",
            frontPID: routeSlackPID,
            running: [slackSnapshot()],
            callActive: true
        )
        expectEqual(remapTargetID(unattributedCall), "slack", "A live call nobody claims still falls back to the frontmost call app")

        let meetTab = RunningCallAppSnapshot(
            bundleIdentifier: "com.google.Chrome",
            pid: routeChromePID,
            windowTitles: ["Meet - abc-defg-hij"]
        )
        let meet = micDecision(
            frontBundle: "com.google.Chrome",
            frontPID: routeChromePID,
            frontTitle: "Meet - abc-defg-hij",
            running: [meetTab]
        )
        expectEqual(remapTargetID(meet), "google_meet", "A frontmost Meet window keeps the shortcut (its title is the gate)")

        let slack = routeMappings.first { $0.id == "slack" }
        let meetMapping = routeMappings.first { $0.id == "google_meet" }
        if let slack, let meetMapping {
            expect(
                CallShortcutRemapper.isIdleFrontmostCallApp(mapping: slack, frontmostPID: routeSlackPID, runningApps: [slackSnapshot()]),
                "Slack with no evidence is idle"
            )
            expect(
                !CallShortcutRemapper.isIdleFrontmostCallApp(mapping: slack, frontmostPID: nil, runningApps: [slackSnapshot()]),
                "No frontmost PID means not provably idle"
            )
            expect(
                !CallShortcutRemapper.isIdleFrontmostCallApp(mapping: meetMapping, frontmostPID: routeChromePID, runningApps: [meetTab]),
                "Title-gated apps are never treated as idle here"
            )
        } else {
            failures.append("Default Slack and Google Meet mappings are missing")
        }
    }

    private static func testIdleRuleOnlyAppliesToMicShortcut() {
        let idleZoom = RunningCallAppSnapshot(bundleIdentifier: "us.zoom.xos", pid: routeZoomPID, windowTitles: ["Zoom"])
        let zoomMic = micDecision(frontBundle: "us.zoom.xos", frontPID: routeZoomPID, running: [idleZoom])
        expectEqual(zoomMic, .globalHardwareOnly(action: .mic), "Idle frontmost Zoom: the mic shortcut mutes the mic itself")
        let zoomVideo = micDecision(frontBundle: "us.zoom.xos", frontPID: routeZoomPID, running: [idleZoom], pressing: routeVideo)
        expectEqual(remapTargetID(zoomVideo), "zoom", "The video shortcut still reaches a frontmost call app's lobby")

        // A custom, non-gated Chrome mapping listed before Google Meet must not hide Meet when idle.
        let genericChrome = CallAppShortcutMapping(
            id: "chrome_generic",
            appName: "Chrome",
            bundleIdentifier: "com.google.Chrome",
            micShortcut: ShortcutSpec(key: "m", modifiers: [.command, .shift])
        )
        let meetTab = RunningCallAppSnapshot(bundleIdentifier: "com.google.Chrome", pid: routeChromePID, windowTitles: ["Meet - abc"])
        let meet = micDecision(
            frontBundle: "com.google.Chrome",
            frontPID: routeChromePID,
            frontTitle: "Meet - abc",
            running: [meetTab],
            mappings: [genericChrome] + routeMappings
        )
        expectEqual(remapTargetID(meet), "google_meet", "Skipping an idle mapping moves on to the next one for the same app")
    }

    private static func testRoutingSnapshotsOnlyTrustCallEvidence() {
        expect(!slackSnapshot().hasCallEvidence, "No audio and no controls is no call")
        expect(!slackSnapshot(controls: false).hasCallEvidence, "Rejected controls are no call")
        expect(slackSnapshot(audio: true).hasCallEvidence, "Mic capture is a call")
        expect(slackSnapshot(controls: true).hasCallEvidence, "Accepted controls are a call")

        // A PID above macOS's process limit, so no live process (or mic capture) can match it.
        let fakePID: pid_t = 999_990
        let slackBundle = "com.tinyspeck.slackmacgap"
        func snapshot(owner: pid_t?) -> RunningCallAppSnapshot? {
            CallShortcutRemapper.buildRunningCallAppSnapshots(
                runningApps: [(bundleID: slackBundle, pid: fakePID)],
                enabledMappings: routeMappings,
                frontmostPID: nil,
                mruOrder: [:],
                isCallActivityActive: false,
                sessionOwnerPID: owner,
                isCameraActive: false,
                probeAX: true
            ).first
        }
        let idle = snapshot(owner: nil)
        expect(idle != nil, "Running Slack yields a snapshot")
        expect(idle?.hasActiveCallControl == nil, "An idle background Slack is not scanned for call buttons")
        expect(idle?.hasCallEvidence == false, "An idle background Slack is not in a call")

        let owner = snapshot(owner: fakePID)
        expect(owner?.hasActiveCallControl == true, "The call session's owner counts as in a call")
        expect(owner?.hasCallEvidence == true, "The call session's owner can receive the shortcut")
    }

    private static func testMicCaptureByChildProcessBelongsToApp() {
        let teamsPID: pid_t = 7000
        let webViewChild = ProcessInputCapture(pid: 7001, bundleID: "com.microsoft.edgemac.wdgExtension", deviceIDs: [], ancestorPIDs: [teamsPID])
        expectEqual(
            CallSessionEvidence.micAttribution(candidatePID: teamsPID, candidateBundleID: "com.microsoft.teams2", captures: [webViewChild]),
            .candidate,
            "A helper launched by the app captures for that app, whatever its bundle ID"
        )
        let audioGrandchild = ProcessInputCapture(pid: 7011, bundleID: "com.microsoft.edgemac.audio", deviceIDs: [], ancestorPIDs: [7010, teamsPID])
        expectEqual(
            CallSessionEvidence.micAttribution(candidatePID: teamsPID, candidateBundleID: "com.microsoft.teams2", captures: [audioGrandchild]),
            .candidate,
            "An audio helper launched by the app's WebView helper still belongs to the app"
        )
        let strangerChild = ProcessInputCapture(pid: 7002, bundleID: "com.example.recorder", deviceIDs: [], ancestorPIDs: [8000])
        expectEqual(
            CallSessionEvidence.micAttribution(candidatePID: teamsPID, candidateBundleID: "com.microsoft.teams2", captures: [strangerChild]),
            .otherApp,
            "Another app's child is not Teams' capture"
        )

        let ownParent = getppid()
        expectEqual(
            CoreAudioController.parentPID(of: getpid()),
            ownParent > 1 ? ownParent : nil,
            "Parent PID lookup matches getppid()"
        )
        let chain = CoreAudioController.ancestorPIDs(of: getpid())
        expectEqual(chain.first, ownParent > 1 ? ownParent : nil, "The ancestor chain starts at the parent")
        expect(chain.count <= 5 && !chain.contains(1) && Set(chain).count == chain.count, "The chain is bounded, unique, and stops before launchd")
        expectEqual(CoreAudioController.parentPID(of: 0), nil, "PID 0 has no parent to report")
    }
}
