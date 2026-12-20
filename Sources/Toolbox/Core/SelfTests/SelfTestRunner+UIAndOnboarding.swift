import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testMultiScreenOnboardingClipboardScrollAndMicSync() {
        // 1. Multi-screen window frame centering clamps cleanly inside secondary display bounds
        let secondaryVisible = NSRect(x: 1920, y: 25, width: 1440, height: 875)
        let centered = MainWindowController.centeredWindowFrame(
            currentSize: NSSize(width: 960, height: 680),
            onScreenVisibleFrame: secondaryVisible
        )
        expect(secondaryVisible.contains(centered), "Centered window frame must fit inside secondary screen visibleFrame: \(centered)")
        expect(abs(centered.midX - secondaryVisible.midX) <= 1.0, "Window should horizontally center on target screen")
        expect(abs(centered.midY - secondaryVisible.midY) <= 1.0, "Window should vertically center on target screen")

        // 2. First-open Accessibility onboarding modal state & seen flag persistence
        var cfg = ToolboxConfig()
        expect(!cfg.general.hasSeenAccessibilityOnboarding, "hasSeenAccessibilityOnboarding should default to false")
        cfg.general.hasSeenAccessibilityOnboarding = true
        if let data = try? JSONEncoder().encode(cfg),
           let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(decoded.general.hasSeenAccessibilityOnboarding, "hasSeenAccessibilityOnboarding must survive JSON round-trip")
        } else {
            failures.append("GeneralConfig with hasSeenAccessibilityOnboarding failed Codable round-trip")
        }

        let perms = PermissionsManager.shared
        let prevSeen = ConfigManager.shared.config.general.hasSeenAccessibilityOnboarding
        perms.presentOnboardingModal()
        expect(perms.isPresentingOnboardingModal, "presentOnboardingModal() must set isPresentingOnboardingModal = true")
        perms.dismissOnboardingModal(markSeen: true)
        expect(!perms.isPresentingOnboardingModal, "dismissOnboardingModal() must close onboarding modal")
        expect(ConfigManager.shared.config.general.hasSeenAccessibilityOnboarding, "dismissOnboardingModal(markSeen: true) must mark flag seen")
        ConfigManager.shared.config.general.hasSeenAccessibilityOnboarding = prevSeen

        // 3. Clipboard minimal scroll math keeps down-arrow selection at bottom (not top) and preserves selection on preview open/close
        let docBounds = NSRect(x: 0, y: 0, width: 400, height: 1000)
        let flippedVisible = NSRect(x: 0, y: 0, width: 400, height: 300)
        expect(
            ClipboardRowVisibilityNSView.minimalVerticalScrollOriginY(
                rowRect: NSRect(x: 8, y: 120, width: 384, height: 50),
                visibleRect: flippedVisible,
                documentBounds: docBounds,
                isFlipped: true
            ) == nil,
            "Fully visible row must not trigger scroll"
        )
        expect(
            ClipboardRowVisibilityNSView.minimalVerticalScrollOriginY(
                rowRect: NSRect(x: 8, y: 290, width: 384, height: 50),
                visibleRect: flippedVisible,
                documentBounds: docBounds,
                isFlipped: true
            ) == 40,
            "Scrolling down past bottom (flipped) should place row at bottom edge (y=40), not top (y=290)"
        )
        expect(
            ClipboardRowVisibilityNSView.minimalVerticalScrollOriginY(
                rowRect: NSRect(x: 8, y: 20, width: 384, height: 50),
                visibleRect: NSRect(x: 0, y: 100, width: 400, height: 300),
                documentBounds: docBounds,
                isFlipped: true
            ) == 20,
            "Scrolling up past top (flipped) should place row at top edge (y=20)"
        )
        expect(
            ClipboardRowVisibilityNSView.minimalVerticalScrollOriginY(
                rowRect: NSRect(x: 8, y: 360, width: 384, height: 50),
                visibleRect: NSRect(x: 0, y: 400, width: 400, height: 300),
                documentBounds: docBounds,
                isFlipped: false
            ) == 360,
            "Scrolling down past bottom (unflipped) should place row at bottom edge (y=360)"
        )

        // 4. Call Controls mute label classification, effective state sync, and idle background Teams guard
        expect(CallShortcutRemapper.classifyCallMuteControlLabel("Mute mic (⌘⇧M)") == false, "'Mute mic (⌘⇧M)' means currently unmuted (false)")
        expect(CallShortcutRemapper.classifyCallMuteControlLabel("Unmute mic (⌘⇧M)") == true, "'Unmute mic (⌘⇧M)' means currently muted (true)")
        expect(CallShortcutRemapper.classifyCallMuteControlLabel("Turn off microphone (⌘ + d)") == false, "Google Meet turn off mic label should classify as unmuted (false)")
        expect(CallShortcutRemapper.classifyCallMuteControlLabel("Turn on microphone (⌘ + d)") == true, "Google Meet turn on mic label should classify as muted (true)")
        expect(CallShortcutRemapper.classifyCallMuteControlLabel("Unmute huddle") == true, "Slack 'Unmute huddle' label should classify as muted (true)")
        expect(CallShortcutRemapper.classifyCallMuteControlLabel("Mute huddle") == false, "Slack 'Mute huddle' label should classify as unmuted (false)")
        expect(CallShortcutRemapper.classifyCallMuteControlLabel("Mute notifications") == nil, "Unrelated 'Mute notifications' must return nil")
        expect(CallShortcutRemapper.classifyCallMuteControlLabel("Mute all participants") == nil, "Unrelated 'Mute all participants' must return nil")

        expect(!CallControlsModule.resolveEffectiveMuteState(isTypingMuted: false, hardwareMuted: false, callAppMuted: false), "Live hardware + live app must resolve to live")
        expect(CallControlsModule.resolveEffectiveMuteState(isTypingMuted: false, hardwareMuted: false, callAppMuted: true), "App muted must resolve to muted even if hardware unmuted")
        expect(CallControlsModule.resolveEffectiveMuteState(isTypingMuted: false, hardwareMuted: true, callAppMuted: false), "Hardware muted must resolve to muted")
        expect(CallControlsModule.resolveEffectiveMuteState(isTypingMuted: true, hardwareMuted: false, callAppMuted: false), "Typing mute must resolve to muted")

        let initialSyncPlan = CallControlsModule.planObservedCallMuteSync(
            observedMuted: true,
            previousCallAppMuted: nil,
            hardwareInputMuted: false,
            syncHardwareWithApp: true,
            isTypingMuted: false,
            withinPostRelaySettleWindow: false,
            defaultInputAvailable: true
        )
        expect(
            initialSyncPlan == CallControlsModule.ObservedCallMutePlan(
                adoptCallAppMuted: true,
                hardwareMuteTarget: true,
                announceHardwareSyncLog: true
            ),
            "First read when joining an already-muted call with HW sync enabled must copy app mute to hardware"
        )
        let appOnlyPlan = CallControlsModule.planObservedCallMuteSync(
            observedMuted: true,
            previousCallAppMuted: nil,
            hardwareInputMuted: false,
            syncHardwareWithApp: false,
            isTypingMuted: false,
            withinPostRelaySettleWindow: false,
            defaultInputAvailable: true
        )
        expect(
            appOnlyPlan == CallControlsModule.ObservedCallMutePlan(
                adoptCallAppMuted: true,
                hardwareMuteTarget: nil,
                announceHardwareSyncLog: false
            ),
            "App-only mode must adopt app mute status in Toolbox without muting OS hardware (prevents Slack system-mute banner)"
        )
        let postRelayStale = CallControlsModule.planObservedCallMuteSync(
            observedMuted: false,
            previousCallAppMuted: true,
            hardwareInputMuted: true,
            syncHardwareWithApp: true,
            isTypingMuted: false,
            withinPostRelaySettleWindow: true,
            defaultInputAvailable: true
        )
        expect(postRelayStale == nil, "Post-relay settle window must ignore stale pre-flip AX poll")

        let micShortcut = ShortcutSpec(key: "m", modifiers: [.control, .option, .command])
        let mCode = UInt16(micShortcut.carbonKeyCode ?? 46)
        let idleTeamsEverywhere = CallShortcutRemapper.resolveDecision(
            keyCode: mCode,
            modifiers: [.control, .option, .command],
            eventUserData: 0,
            micShortcut: micShortcut,
            videoShortcut: .none,
            overrideScope: .everywhere,
            mappings: CallAppShortcutMapping.defaults,
            frontmostBundleID: "com.apple.Xcode",
            frontmostPID: 303,
            frontmostWindowTitle: "Toolbox.swift",
            runningApps: [RunningCallAppSnapshot(bundleIdentifier: "com.microsoft.teams2", pid: 202, windowTitles: ["Chat | Microsoft Teams"], hasActiveCallControl: false)],
            isCallActivityActive: false
        )
        expect(
            idleTeamsEverywhere == .globalHardwareOnly(action: .mic),
            "Idle background Teams without active call must not steal focus; should use globalHardwareOnly(.mic)"
        )

        expect(
            CoreAudioController.bundleID("com.tinyspeck.slackmacgap", matchesActiveInputProcessBundleIDs: ["com.tinyspeck.slackmacgap.helper"]),
            "Electron audio helper bundle ID must match its host call app"
        )
        expect(
            !CoreAudioController.bundleID("com.microsoft.teams", matchesActiveInputProcessBundleIDs: ["com.microsoft.teams2"]),
            "Similar bundle prefix without dot boundary must not cross-match"
        )
        expect(
            CoreAudioController.isNonCallSystemInputBundleID("com.apple.Sound-Settings.extension"),
            "System Settings Sound meter extension must be excluded from call mic activity detection"
        )
        expect(
            !CoreAudioController.isNonCallSystemInputBundleID("com.tinyspeck.slackmacgap.helper"),
            "Call app audio helpers must not be filtered as system settings extensions"
        )

        let videoShortcut = ShortcutSpec(key: "v", modifiers: [.control, .option, .command])
        let vCode = UInt16(videoShortcut.carbonKeyCode ?? 9)
        let slackActiveTeamsIdleSnapshots = [
            RunningCallAppSnapshot(
                bundleIdentifier: "com.microsoft.teams2",
                pid: 202,
                windowTitles: ["Chat | Microsoft Teams"],
                hasActiveCallControl: false,
                hasActiveAudioInput: false
            ),
            RunningCallAppSnapshot(
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                pid: 405,
                windowTitles: ["Slack Huddle"],
                hasActiveCallControl: true,
                hasActiveAudioInput: true
            )
        ]

        let frontSlackVideo = CallShortcutRemapper.resolveDecision(
            keyCode: vCode,
            modifiers: [.control, .option, .command],
            eventUserData: 0,
            micShortcut: micShortcut,
            videoShortcut: videoShortcut,
            overrideScope: .everywhere,
            mappings: CallAppShortcutMapping.defaults,
            frontmostBundleID: "com.tinyspeck.slackmacgap",
            frontmostPID: 405,
            frontmostWindowTitle: "Slack Huddle",
            runningApps: slackActiveTeamsIdleSnapshots,
            isCallActivityActive: true
        )
        expect(
            frontSlackVideo == .globalHardwareOnly(action: .video),
            "Frontmost Slack (no video shortcut) must not fall through to idle background Teams for .video"
        )

        let bgSlackCallVideo = CallShortcutRemapper.resolveTargetPreview(
            action: .video,
            overrideScope: .everywhere,
            mappings: CallAppShortcutMapping.defaults,
            frontmostBundleID: "com.apple.Xcode",
            frontmostPID: 303,
            frontmostWindowTitle: "Toolbox.swift",
            runningApps: slackActiveTeamsIdleSnapshots,
            isCallActivityActive: true
        )
        expect(
            bgSlackCallVideo == nil,
            "Active Slack Huddle owning mic input must block .video fallback to idle background Teams"
        )

        let bgSlackCallMic = CallShortcutRemapper.resolveTargetPreview(
            action: .mic,
            overrideScope: .everywhere,
            mappings: CallAppShortcutMapping.defaults,
            frontmostBundleID: "com.apple.Xcode",
            frontmostPID: 303,
            frontmostWindowTitle: "Toolbox.swift",
            runningApps: slackActiveTeamsIdleSnapshots,
            isCallActivityActive: true
        )
        expect(
            bgSlackCallMic?.app.id == "slack",
            "Active Slack Huddle owning mic input must receive .mic even if idle Teams precedes it in snapshot list"
        )

        // Browser / Google Meet safety: browser menu bar items (Bookmark This Tab Cmd+D, Use Selection Cmd+E) must never match call controls
        expect(
            CallShortcutRemapper.classifyControlKind(title: "Bookmark This Tab…", menuPath: "Bookmarks > Bookmark This Tab…") == nil,
            "Browser 'Bookmark This Tab…' must not classify as a call control"
        )
        expect(
            CallShortcutRemapper.classifyControlKind(title: "Use Selection for Find", menuPath: "Edit > Find > Use Selection for Find") == nil,
            "Browser 'Use Selection for Find' must not classify as a call control"
        )
        expect(
            CallShortcutRemapper.classifyControlKind(title: "Minimize", menuPath: "Window > Minimize") == nil,
            "Window 'Minimize' must not classify as a call control"
        )
        expect(
            CallShortcutRemapper.classifyControlKind(title: "Dynamic Island", menuPath: "View > Dynamic Island") == nil,
            "Unrelated word containing 'mic' substring must not classify as .mic"
        )
        expect(
            CallShortcutRemapper.classifyControlKind(title: "Mute All", menuPath: "Participants > Mute All") == nil,
            "Host 'Mute All' must not classify as personal mic mute"
        )
        expect(
            CallShortcutRemapper.classifyControlKind(title: "Mute", menuPath: "Video > Mute")?.kind == .mic,
            "FaceTime 'Video > Mute' must classify as .mic"
        )
        expect(
            CallShortcutRemapper.classifyControlKind(title: "Stop Video", menuPath: "Meeting > Stop Video")?.kind == .video,
            "Zoom 'Meeting > Stop Video' must classify as .video"
        )

        if let meetMapping = CallAppShortcutMapping.defaults.first(where: { $0.id == "google_meet" }),
           let zoomMapping = CallAppShortcutMapping.defaults.first(where: { $0.id == "zoom" }) {
            expect(CallShortcutRemapper.isBrowserMapping(meetMapping), "Google Meet preset must be identified as a browser mapping")
            expect(!CallShortcutRemapper.isBrowserMapping(zoomMapping), "Zoom preset must not be treated as a browser mapping")
        }
        expect(CallShortcutRemapper.isBrowserBundleID("com.google.Chrome"), "Chrome must be recognized as a browser bundle ID")
        expect(!CallShortcutRemapper.isBrowserBundleID("com.apple.FaceTime"), "FaceTime must not be recognized as a browser bundle ID")

        // Web-area mute classification rejects bare video-player "Mute"/"Unmute" while keeping Google Meet mic labels
        expect(
            CallShortcutRemapper.classifyCallMuteControlLabel("Mute (m)", isMenuItem: false, allowBareMuteWord: false) == nil,
            "Browser web-area inspection must ignore bare video-player 'Mute (m)' controls"
        )
        expect(
            CallShortcutRemapper.classifyCallMuteControlLabel("Turn off microphone (⌘ + d)", isMenuItem: false, allowBareMuteWord: false) == false,
            "Google Meet 'Turn off microphone' must classify as live (false) inside browser web area"
        )
        expect(
            CallShortcutRemapper.classifyCallMuteControlLabel("Turn on microphone", isMenuItem: false, allowBareMuteWord: false) == true,
            "Google Meet 'Turn on microphone' must classify as muted (true) inside browser web area"
        )

        // Video control classification for in-page Google Meet camera buttons
        expect(CallShortcutRemapper.classifyCallVideoControlLabel("Turn off camera (⌘ + e)") == true, "'Turn off camera' means camera is active (true)")
        expect(CallShortcutRemapper.classifyCallVideoControlLabel("Turn on camera") == false, "'Turn on camera' means camera is off (false)")
        expect(CallShortcutRemapper.classifyCallVideoControlLabel("Blur background") == nil, "'Blur background' must return nil")
        expect(CallShortcutRemapper.classifyCallVideoControlLabel("Video settings") == nil, "'Video settings' must return nil")

        // Floating pill stays visible when camera is turned off if active call app session remains open (e.g. muted Google Meet)
        expect(
            CallControlsModule.resolveCallOrMediaActive(isCameraActive: false, isMicStreamActive: false, hasActiveCallAppSession: true),
            "Active call app session must keep floating pill visible even when camera is off and mic stream is idle"
        )
        expect(
            !CallControlsModule.resolveCallOrMediaActive(isCameraActive: false, isMicStreamActive: false, hasActiveCallAppSession: false),
            "Floating pill must hide once camera, mic stream, and active call app session are all inactive"
        )

        // Both Ctrl+Opt+Cmd+M and Cmd+Shift+Space route to Google Meet when Meet tab is active in Chrome
        let slackStyleMic = ShortcutSpec(key: "space", modifiers: [.command, .shift])
        let slackSpaceCode = UInt16(slackStyleMic.carbonKeyCode ?? 49)
        for (label, testShortcut, code) in [("Ctrl+Opt+Cmd+M", micShortcut, mCode), ("Cmd+Shift+Space", slackStyleMic, slackSpaceCode)] {
            let meetFront = CallShortcutRemapper.resolveDecision(
                keyCode: code,
                modifiers: testShortcut.modifiers,
                eventUserData: 0,
                micShortcut: testShortcut,
                videoShortcut: videoShortcut,
                overrideScope: .everywhere,
                mappings: CallAppShortcutMapping.defaults,
                frontmostBundleID: "com.google.Chrome",
                frontmostPID: 707,
                frontmostWindowTitle: "Meet – qgs-xoum-qzq – Camera and microphone recording - Google Chrome",
                runningApps: []
            )
            if case .remap(let action, let app, _, let targetShortcut, _) = meetFront {
                expect(
                    action == .mic && app.id == "google_meet" && targetShortcut == ShortcutSpec(key: "d", modifiers: [.command]),
                    "\(label) on active Google Meet Chrome tab must remap to google_meet Cmd+D"
                )
            } else {
                failures.append("\(label) on active Google Meet Chrome tab should return .remap (got: \(meetFront))")
            }
        }

        // 5. Live Clipboard panel navigation: Down x12, Up x12, Right preview, Left back
        let liveClipboard = ClipboardModule()
        var clipCfg = ToolboxConfig()
        clipCfg.clipboard.maxItems = 30
        clipCfg.clipboard.persistHistory = false
        clipCfg.clipboard.captureImages = false
        liveClipboard.reload(with: clipCfg)
        liveClipboard.clearHistory(keepPinned: false)
        for idx in (1...20).reversed() {
            liveClipboard.recordText("Clip item \(idx)\nSecond line for realistic height")
        }
        let clipPanel = liveClipboard.ensurePanel(width: 420, height: 420)
        liveClipboard.showPopover()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
        let clipSearchField = clipPanel.firstEditableTextField()
        expect(clipSearchField != nil, "Clipboard popover must contain an editable NSTextField search box")
        let clipResponder = clipPanel.firstResponder
        let isClipSearchFocused = ((clipResponder as? NSTextView)?.delegate as AnyObject?) === clipSearchField || clipResponder === clipSearchField
        expect(isClipSearchFocused, "Clipboard showPopover must auto-focus search so character keys filter instead of beeping")

        func firstScrollView(in view: NSView?) -> NSScrollView? {
            guard let view else { return nil }
            if let sv = view as? NSScrollView { return sv }
            for sub in view.subviews {
                if let found = firstScrollView(in: sub) { return found }
            }
            return nil
        }

        let clipScrollView = firstScrollView(in: clipPanel.contentView)
        expect(clipScrollView != nil, "Clipboard popover must contain an NSScrollView")
        let initialClipY = clipScrollView?.contentView.documentVisibleRect.origin.y ?? -1

        for _ in 0..<12 {
            liveClipboard.popoverState.moveSelection(delta: 1, in: liveClipboard.entries)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        }
        expect(liveClipboard.popoverState.selectedEntryID == liveClipboard.entries[12].id, "12 down steps should select index 12")
        let downClipY = clipScrollView?.contentView.documentVisibleRect.origin.y ?? 0
        expect(downClipY > initialClipY + 20, "Navigating down 12 rows must scroll Clipboard downward (got \(downClipY) from \(initialClipY))")

        for _ in 0..<12 {
            liveClipboard.popoverState.moveSelection(delta: -1, in: liveClipboard.entries)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        }
        expect(liveClipboard.popoverState.selectedEntryID == liveClipboard.entries[0].id, "12 up steps should return to index 0")
        let upClipY = clipScrollView?.contentView.documentVisibleRect.origin.y ?? 999
        expect(abs(upClipY) <= 1.0, "Navigating back up to index 0 must align cleanly at top y=0 (got \(upClipY))")

        for _ in 0..<8 {
            liveClipboard.popoverState.moveSelection(delta: 1, in: liveClipboard.entries)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        }
        let viewedEntry = liveClipboard.entries[8]
        let yBeforePreview = clipScrollView?.contentView.documentVisibleRect.origin.y ?? 0
        expect(liveClipboard.popoverState.selectedEntryID == viewedEntry.id, "8 down steps should select index 8")
        liveClipboard.popoverState.previewEntryID = viewedEntry.id
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        if let previewID = liveClipboard.popoverState.previewEntryID {
            liveClipboard.popoverState.selectedEntryID = previewID
            liveClipboard.popoverState.previewEntryID = nil
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
        expect(liveClipboard.popoverState.previewEntryID == nil, "Closing preview must clear previewEntryID")
        expect(liveClipboard.popoverState.selectedEntryID == viewedEntry.id, "Closing preview must stay on viewed entry (index 8), never jump to another row")
        let yAfterPreview = clipScrollView?.contentView.documentVisibleRect.origin.y ?? -1
        expect(abs(yAfterPreview - yBeforePreview) <= 2.0, "Closing preview must preserve list scroll position (before=\(yBeforePreview), after=\(yAfterPreview))")

        // 5b. Detail preview arrow-key scrolling: up/down must scroll a long text preview
        expect(
            ClipboardModule.previewScrollTargetY(
                visibleOriginY: 0, deltaY: 48,
                documentBounds: NSRect(x: 0, y: 0, width: 400, height: 1000),
                visibleHeight: 300, isFlipped: true
            ) == 48,
            "Flipped preview scroll down should move origin +48"
        )
        expect(
            ClipboardModule.previewScrollTargetY(
                visibleOriginY: 690, deltaY: 48,
                documentBounds: NSRect(x: 0, y: 0, width: 400, height: 1000),
                visibleHeight: 300, isFlipped: true
            ) == 700,
            "Flipped preview scroll down must clamp at max origin (docHeight - visibleHeight)"
        )
        expect(
            ClipboardModule.previewScrollTargetY(
                visibleOriginY: 100, deltaY: 48,
                documentBounds: NSRect(x: 0, y: 0, width: 400, height: 1000),
                visibleHeight: 300, isFlipped: false
            ) == 52,
            "Non-flipped preview scroll down should decrease origin by 48"
        )
        expect(
            ClipboardModule.previewScrollTargetY(
                visibleOriginY: 0, deltaY: 48,
                documentBounds: NSRect(x: 0, y: 0, width: 400, height: 1000),
                visibleHeight: 300, isFlipped: false
            ) == nil,
            "Non-flipped preview already at top must not scroll further"
        )

        let longPreviewText = (1...60).map { "Preview line \($0): the quick brown fox jumps" }.joined(separator: "\n")
        liveClipboard.recordText(longPreviewText)
        if let longEntry = liveClipboard.entries.first(where: { $0.text == longPreviewText }) {
            liveClipboard.popoverState.selectedEntryID = longEntry.id
            liveClipboard.popoverState.previewEntryID = longEntry.id
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))

            let previewScrollView = ClipboardModule.findPreviewScrollView(in: clipPanel.contentView)
            expect(previewScrollView != nil, "Text detail preview must expose its NSScrollView via the scroll marker")
            if let previewScrollView {
                let previewY0 = previewScrollView.contentView.documentVisibleRect.origin.y
                expect(previewY0 <= 0.5, "Preview must open scrolled to top (y=\(previewY0))")
                liveClipboard.scrollPreviewContent(by: ClipboardModule.previewScrollStep, in: clipPanel)
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
                let previewY1 = previewScrollView.contentView.documentVisibleRect.origin.y
                expect(previewY1 > previewY0 + 20, "Down arrow must scroll a long preview down (y=\(previewY1) from \(previewY0))")
                liveClipboard.scrollPreviewContent(by: -ClipboardModule.previewScrollStep, in: clipPanel)
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
                let previewY2 = previewScrollView.contentView.documentVisibleRect.origin.y
                expect(abs(previewY2 - previewY0) <= 1.0, "Up arrow must scroll the preview back to top (y=\(previewY2))")
                liveClipboard.scrollPreviewContent(by: -ClipboardModule.previewScrollStep, in: clipPanel)
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
                let previewY3 = previewScrollView.contentView.documentVisibleRect.origin.y
                expect(abs(previewY3) <= 1.0, "Scrolling up past the top must clamp at y=0 (y=\(previewY3))")
            }
            liveClipboard.popoverState.previewEntryID = nil
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        } else {
            failures.append("Long preview text entry must be recorded")
        }

        liveClipboard.hidePopover()
        liveClipboard.clearHistory(keepPinned: false)
        liveClipboard.stop()

        // 6. PortKiller search bar auto-focus & openSequence tracking
        let pkModule = PortKillerModule()
        let pkPanel = pkModule.ensurePanel(width: 460, height: 480)
        let seqBefore = pkModule.popoverState.openSequence
        pkModule.showPopover()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
        expect(pkModule.popoverState.openSequence == seqBefore + 1, "PortKiller showPopover must increment openSequence")
        let pkSearchField = pkPanel.firstEditableTextField()
        expect(pkSearchField != nil, "PortKiller popover must provide an editable NSTextField search box")
        let pkResponder = pkPanel.firstResponder
        let isPKSearchFocused = ((pkResponder as? NSTextView)?.delegate as AnyObject?) === pkSearchField || pkResponder === pkSearchField
        expect(isPKSearchFocused, "PortKiller showPopover must focus the search bar automatically")
        pkModule.hidePopover()
        pkModule.stop()
    }
    static func testSupportLinks() {
        expect(SupportLinks.githubSponsors.scheme == "https", "GitHub Sponsors URL must use https")
        expect(SupportLinks.githubSponsors.host == "github.com", "GitHub Sponsors URL host mismatch")
        expect(SupportLinks.githubSponsors.path == "/sponsors/ssa17", "GitHub Sponsors URL path mismatch")
        expect(SupportLinks.koFi.scheme == "https", "Ko-fi URL must use https")
        expect(SupportLinks.koFi.host == "ko-fi.com", "Ko-fi URL host mismatch")
        expect(SupportLinks.koFi.path == "/ssa17", "Ko-fi URL path mismatch")
        expect(SupportLinks.githubRepo.scheme == "https", "GitHub Repo URL must use https")
        expect(SupportLinks.githubRepo.host == "github.com", "GitHub Repo URL host mismatch")
        expect(SupportLinks.githubRepo.path == "/ssa17/toolbox", "GitHub Repo URL path mismatch")
        expect(SupportLinks.githubIssues.scheme == "https", "GitHub Issues URL must use https")
        expect(SupportLinks.githubIssues.host == "github.com", "GitHub Issues URL host mismatch")
        expect(SupportLinks.githubIssues.path == "/ssa17/toolbox/issues", "GitHub Issues URL path mismatch")

        let suiteName = "com.toolbox.selfTest.support.\(UUID().uuidString)"
        guard let testDefaults = UserDefaults(suiteName: suiteName) else {
            failures.append("Failed to allocate isolated UserDefaults suite for SupportState")
            return
        }
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let state = SupportState(userDefaults: testDefaults)
        expect(state.highFiveCount == 0, "Fresh SupportState highFiveCount must start at 0")
        expect(state.highFiveStatusMessage == nil, "Fresh SupportState must have nil highFiveStatusMessage")
        expect(!state.isSupporterUnlocked, "Fresh SupportState must start with supporter badge locked")

        expect(state.sendHighFive() == 1, "First high-five must return 1")
        expect(state.highFiveStatusMessage != nil, "High-five status message must appear after tapping")
        state.toggleSupporterBadge()
        expect(state.isSupporterUnlocked, "toggleSupporterBadge must unlock supporter badge")

        let reloaded = SupportState(userDefaults: testDefaults)
        expect(reloaded.highFiveCount == 1, "SupportState must persist highFiveCount")
        expect(reloaded.isSupporterUnlocked, "SupportState must persist isSupporterUnlocked")

        // Verify default icon vs Supporter gold-inlay icon & curated colorway gating
        expect(
            ToolboxIconRenderer.effectivePreset(requested: .cobalt, isSupporter: false) == .toyoRed,
            "Non-supporter users must default to TOYO Red even if a Supporter colorway is stored"
        )
        expect(
            ToolboxIconRenderer.effectivePreset(requested: .cobalt, isSupporter: true) == .cobalt,
            "Supporters must unlock curated icon colorways"
        )
        expect(
            ToolboxIconRenderer.effectivePreset(requested: .cobalt, isSupporter: true, followsAppearance: true, isDarkAppearance: false) == .paperLight,
            "Auto Light/Dark mode must resolve to Paper in Light Mode"
        )
        expect(
            ToolboxIconRenderer.effectivePreset(requested: .cobalt, isSupporter: true, followsAppearance: true, isDarkAppearance: true) == .graphiteDark,
            "Auto Light/Dark mode must resolve to Graphite in Dark Mode"
        )
        expect(
            ToolboxIconRenderer.effectivePreset(requested: .cobalt, isSupporter: false, followsAppearance: true, isDarkAppearance: true) == .toyoRed,
            "Non-supporters must always receive TOYO Red even with followsAppearance enabled"
        )
        expect(
            AppIconPreset.allCases.count == 12,
            "Curated app icon picker must ship 12 balanced presets for the 6x2 grid"
        )
        expect(
            ToolboxIconRenderer.effectiveInlayStyle(requested: .gold, isSupporter: true) == .gold,
            "Supporters must unlock the gold inlay"
        )
        expect(
            ToolboxIconRenderer.effectiveInlayStyle(requested: .muted, isSupporter: true) == .muted,
            "Supporters must unlock the muted inlay"
        )
        expect(
            ToolboxIconRenderer.effectiveInlayStyle(requested: .red, isSupporter: true) == .red,
            "Supporters must be able to switch back to the red inlay"
        )
        expect(
            ToolboxIconRenderer.effectiveInlayStyle(requested: .gold, isSupporter: false) == .red,
            "Non-supporters must always receive the red inlay"
        )

        let mutedDefault = ToolboxIconRenderer.palette(for: .muted, isSupporter: true, inlayStyle: .muted)
        let mutedInlay = mutedDefault.inlayTop.usingColorSpace(.sRGB)!
        expect(
            mutedDefault.isOpenCenter,
            "Muted preset must use an open die-cut center matching the tile"
        )
        expect(
            ToolboxIconRenderer.palette(for: .slate, isSupporter: true, inlayStyle: .muted).isOpenCenter,
            "Slate preset must use an open die-cut center matching the tile"
        )
        expect(
            !ToolboxIconRenderer.palette(for: .toyoRed, isSupporter: false, inlayStyle: .red).isOpenCenter,
            "TOYO Red preset must keep its classic cream center well"
        )
        expect(
            abs(mutedInlay.redComponent - mutedInlay.blueComponent) < 0.08,
            "Muted inlay must be desaturated monochrome"
        )

        let graphitePalette = ToolboxIconRenderer.palette(for: .graphiteDark, isSupporter: true)
        let paperPalette = ToolboxIconRenderer.palette(for: .paperLight, isSupporter: true)
        let graphiteGearLum = (graphitePalette.gearTop.usingColorSpace(.sRGB)?.redComponent ?? 0)
        let paperGearLum = (paperPalette.gearTop.usingColorSpace(.sRGB)?.redComponent ?? 1)
        expect(graphiteGearLum > 0.85 && paperGearLum < 0.30,
               "Graphite Dark must use light cream gear while Paper Light uses dark obsidian gear (graphite=\(graphiteGearLum), paper=\(paperGearLum))")

        let standardIcon = ToolboxIconRenderer.renderAppIcon(preset: .toyoRed, isSupporter: false, pixelSize: 512)
        let supporterIcon = SupportState.makeSupporterDockIcon(from: standardIcon)
        expect(supporterIcon.size == NSSize(width: 512, height: 512), "Supporter Dock icon must render at 512x512")

        // Sample the recessed spanner shaft inlay at (213, 299) in 512x512 y-down coordinates
        if let stdTiff = standardIcon.tiffRepresentation, let stdRep = NSBitmapImageRep(data: stdTiff),
           let stdInlay = stdRep.colorAt(x: 213, y: 299)?.usingColorSpace(.sRGB),
           let supTiff = supporterIcon.tiffRepresentation, let supRep = NSBitmapImageRep(data: supTiff),
           let supInlay = supRep.colorAt(x: 213, y: 299)?.usingColorSpace(.sRGB) {
            expect(stdInlay.redComponent > 0.70 && stdInlay.greenComponent < 0.40,
                   "Default app icon inlay must be TOYO red (got r=\(stdInlay.redComponent), g=\(stdInlay.greenComponent), b=\(stdInlay.blueComponent))")
            expect(supInlay.redComponent > 0.75 && supInlay.greenComponent > 0.55 && supInlay.greenComponent > supInlay.blueComponent * 1.5,
                   "Supporter app icon inlay must become metallic gold (got r=\(supInlay.redComponent), g=\(supInlay.greenComponent), b=\(supInlay.blueComponent))")
        } else {
            failures.append("App icon renderer must produce valid bitmap representations")
        }
    }
    static func testPermissionsFlowAndPointerCursorSheetDealloc() {
        // 1. Direct Privacy & Security deep-link URLs
        expect(
            PermissionsManager.accessibilitySettingsURL.absoluteString == "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
            "Accessibility settings URL must target PrivacySecurity extension Privacy_Accessibility anchor"
        )
        expect(
            PermissionsManager.legacyAccessibilitySettingsURL.absoluteString == "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            "Legacy Accessibility fallback URL mismatch"
        )
        expect(
            PermissionsManager.screenRecordingSettingsURL.absoluteString == "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
            "Screen Recording settings URL must target PrivacySecurity extension Privacy_ScreenCapture anchor"
        )
        expect(
            PermissionsManager.inputMonitoringSettingsURL.absoluteString == "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ListenEvent",
            "Input Monitoring settings URL must target PrivacySecurity extension Privacy_ListenEvent anchor"
        )
        expect(
            PermissionsManager.legacyInputMonitoringSettingsURL.absoluteString == "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent",
            "Legacy Input Monitoring fallback URL mismatch"
        )

        // 1b. Accessibility is requested first; the separate Input Monitoring fallback only appears
        // when Hyper Key needs it on macOS versions where Accessibility does not satisfy it.
        expect(
            !PermissionsManager.needsSeparateInputMonitoringGrant(
                hyperKeyEnabled: true,
                accessibilityGranted: true,
                inputMonitoringGranted: true
            ),
            "Granted Accessibility must not surface a separate Input Monitoring permission card"
        )
        expect(
            !PermissionsManager.needsSeparateInputMonitoringGrant(
                hyperKeyEnabled: true,
                accessibilityGranted: false,
                inputMonitoringGranted: false
            ),
            "Accessibility must be requested before surfacing separate Input Monitoring"
        )
        expect(
            PermissionsManager.needsSeparateInputMonitoringGrant(
                hyperKeyEnabled: true,
                accessibilityGranted: true,
                inputMonitoringGranted: false
            ),
            "Missing Input Monitoring after Accessibility must surface the separate fallback"
        )
        expect(
            !PermissionsManager.needsSeparateInputMonitoringGrant(
                hyperKeyEnabled: false,
                accessibilityGranted: true,
                inputMonitoringGranted: false
            ),
            "Disabled Hyper Key must not surface Input Monitoring"
        )

        // 2. Return-to-app decision helper only triggers on false -> true transition while awaiting in live mode
        expect(
            PermissionsManager.shouldReturnToAppOnGrant(
                isAwaiting: true,
                wasGranted: false,
                nowGranted: true,
                isDiagnosticMode: false,
                simulatedOverride: nil
            ),
            "Must return to app when Accessibility flips false -> true while awaiting"
        )
        expect(
            !PermissionsManager.shouldReturnToAppOnGrant(
                isAwaiting: false,
                wasGranted: false,
                nowGranted: true,
                isDiagnosticMode: false,
                simulatedOverride: nil
            ),
            "Must NOT steal focus when not awaiting a permission grant"
        )
        expect(
            !PermissionsManager.shouldReturnToAppOnGrant(
                isAwaiting: true,
                wasGranted: true,
                nowGranted: true,
                isDiagnosticMode: false,
                simulatedOverride: nil
            ),
            "Must NOT return to app when permission was already granted"
        )
        expect(
            !PermissionsManager.shouldReturnToAppOnGrant(
                isAwaiting: true,
                wasGranted: false,
                nowGranted: true,
                isDiagnosticMode: true,
                simulatedOverride: nil
            ),
            "Diagnostic CLI runs must never activate the app window"
        )
        expect(
            !PermissionsManager.shouldReturnToAppOnGrant(
                isAwaiting: true,
                wasGranted: false,
                nowGranted: true,
                isDiagnosticMode: false,
                simulatedOverride: false
            ),
            "Simulated Accessibility override must not trigger return-to-app activation"
        )

        // 3. PointerCursorNSView must never crash (objc_initWeak on deallocating NSWindow)
        // when a sheet/window with isReleasedWhenClosed = true closes while hovered.
        let mouse = NSEvent.mouseLocation
        autoreleasepool {
            var sheetLikeWindow: NSWindow? = NSWindow(
                contentRect: NSRect(x: mouse.x - 100, y: mouse.y - 100, width: 200, height: 200),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            sheetLikeWindow?.isReleasedWhenClosed = false
            let pointerView = PointerCursorNSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
            sheetLikeWindow?.contentView = pointerView
            sheetLikeWindow?.orderFrontRegardless()
            pointerView.reapplyCursorIfHovered()
            sheetLikeWindow?.close()
            sheetLikeWindow = nil
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        PointerCursorNSView.syncVisibleWindowUnderMouseOrResetCursor()

        // 4. PermissionsManager live state guards
        let perms = PermissionsManager.shared
        let prevSim = perms.simulatedAccessibilityGranted
        let prevReturnHook = perms.onReturnToAppRequested
        defer {
            perms.setSimulatedAccessibilityGranted(prevSim)
            perms.onReturnToAppRequested = prevReturnHook
            perms.setAwaitingGrantForTesting(false)
            perms.markAttemptedGrantWithoutSuccessForTesting(false)
            perms.refresh()
        }

        if perms.actualAccessibilityGranted {
            perms.setSimulatedAccessibilityGranted(false)
            perms.promptAndOpenSettings()
            expect(!perms.isAwaitingAccessibilityGrant, "Must NOT enter awaiting/prompt flow when real Accessibility is already granted")
        }

        perms.stopAwaitingInputMonitoringGrantForTesting()
        perms.openInputMonitoringSettingsPanel()
        expect(!perms.isAwaitingInputMonitoringGrant, "Opening Input Monitoring settings directly must not enter the awaiting-grant state")

        perms.markAttemptedGrantWithoutSuccessForTesting(true)
        expect(perms.hasAttemptedGrantWithoutSuccess, "Attempted-grant diagnostic flag must update")
        perms.applyAccessibilityStateForTesting(wasGranted: false, nowGranted: true)
        expect(!perms.hasAttemptedGrantWithoutSuccess, "Granting Accessibility must clear stale-entry warning flag")
        expect(!perms.isAwaitingAccessibilityGrant, "Granting Accessibility must stop fast awaiting poll")
        // 5. Event tap re-arm guard must never re-enable on tapDisabledByUserInput or untrusted state
        expect(
            PermissionsManager.shouldRearmEventTap(for: .tapDisabledByTimeout, isTrusted: true),
            "Event tap should re-arm on timeout when Accessibility is trusted"
        )
        expect(
            !PermissionsManager.shouldRearmEventTap(for: .tapDisabledByTimeout, isTrusted: false),
            "Event tap must NOT re-arm on timeout when Accessibility is revoked"
        )
        expect(
            !PermissionsManager.shouldRearmEventTap(for: .tapDisabledByUserInput, isTrusted: true),
            "Event tap must NEVER re-arm on tapDisabledByUserInput"
        )
        expect(
            !PermissionsManager.shouldRearmEventTap(for: .tapDisabledByUserInput, isTrusted: false),
            "Event tap must NEVER re-arm on tapDisabledByUserInput when untrusted"
        )

        // 6. Uncached TCCAccessCheckAuditToken symbol & HIServices cache synchronization
        expect(
            PermissionsManager.tccCheckAccessibilityGranted() != nil,
            "TCCAccessCheckAuditToken must resolve from TCC.framework for kTCCServiceAccessibility"
        )
        expect(
            PermissionsManager.tccCheckAccessibilityGranted() == PermissionsManager.isProcessTrusted(),
            "isProcessTrusted() must match uncached TCCAccessCheckAuditToken for kTCCServiceAccessibility"
        )
        expect(
            PermissionsManager.isProcessTrustedFast() == PermissionsManager.isProcessTrusted(),
            "isProcessTrustedFast() must stay synchronized with isProcessTrusted()"
        )
    }
    static func renderOffscreenBitmap<V: View>(
        _ view: V,
        size: NSSize,
        appearanceName: NSAppearance.Name,
        settleSeconds: TimeInterval = 0.08
    ) -> NSBitmapImageRep? {
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = NSAppearance(named: appearanceName)
        hosting.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearanceName)
        window.contentView = hosting
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: settleSeconds))
        hosting.layoutSubtreeIfNeeded()

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            window.close()
            return nil
        }
        NSAppearance(named: appearanceName)?.performAsCurrentDrawingAppearance {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
        }
        window.close()
        return rep
    }
    static func testForcedDarkAppearanceAndProminentButtons() {
        // 1. Keep NSApp.appearance unset so NSStatusBarButton template icons adapt to light/dark menu bars.
        expect(
            NSApp.appearance == nil,
            "NSApp.appearance must stay nil so the menu bar template icon adapts to Light and Dark menu bars"
        )

        // 2. Every Toolbox window and popover panel must explicitly force Dark Aqua.
        expect(
            MainWindowController.shared.ensureWindow().appearance?.name == .darkAqua,
            "Main dashboard NSWindow must use .darkAqua appearance"
        )

        let menuBar = MenuBarController()
        menuBar.refreshHostedViewSizeForTesting()
        expect(
            menuBar.popoverPanelForTesting?.appearance?.name == .darkAqua,
            "Menu bar popover panel must use .darkAqua appearance"
        )
        menuBar.hidePopoverForTesting()
        menuBar.setVisible(false)

        expect(
            ModuleRegistry.shared.clipboard.ensurePanel().appearance?.name == .darkAqua,
            "Clipboard popover panel must use .darkAqua appearance"
        )
        expect(
            ModuleRegistry.shared.portKiller.ensurePanel().appearance?.name == .darkAqua,
            "Port Killer popover panel must use .darkAqua appearance"
        )
        expect(
            ToolboxUpdateWindowController().window.appearance?.name == .darkAqua,
            "Custom update dialog window must use .darkAqua appearance"
        )

        // 3. Every ToolboxProminentTone must meet strong WCAG contrast against pure white text/icons.
        func linearChannel(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        for tone in ToolboxProminentTone.allCases {
            let rgb = tone.sRGBComponents
            let lum = 0.2126 * linearChannel(rgb.r) + 0.7152 * linearChannel(rgb.g) + 0.0722 * linearChannel(rgb.b)
            let contrast = (1.0 + 0.05) / (lum + 0.05)
            expect(
                contrast >= 3.8,
                "ToolboxProminentTone.\(tone) must have >= 3.8:1 contrast against white (got \(String(format: "%.2f", contrast)):1)"
            )
        }

        // 4. Offscreen render of red Lock button under both Light Mode + inactive window AND Dark Mode + key window.
        func verifyRedButtonRender(
            appearanceName: NSAppearance.Name,
            activeState: ControlActiveState,
            label: String
        ) {
            let scheme: ColorScheme = (appearanceName == .darkAqua) ? .dark : .light
            let view = ZStack {
                Color(white: 0.45)
                Button {} label: {
                    Label("Lock (1m)", systemImage: "lock.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.toolboxProminent(.red))
                .controlSize(.small)
            }
            .environment(\.colorScheme, scheme)
            .preferredColorScheme(scheme)
            .environment(\.controlActiveState, activeState)

            let size = NSSize(width: 160, height: 56)
            guard let rep = renderOffscreenBitmap(
                view,
                size: size,
                appearanceName: appearanceName,
                settleSeconds: 0.08
            ) else {
                failures.append("Could not allocate bitmap rep for prominent button render check (\(label))")
                return
            }

            var redCount = 0
            var minX = rep.pixelsWide
            var maxX = -1
            var minY = rep.pixelsHigh
            var maxY = -1

            for y in 0..<rep.pixelsHigh {
                for x in 0..<rep.pixelsWide {
                    guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    if c.redComponent > 0.60 && c.greenComponent < 0.35 && c.blueComponent < 0.35 {
                        redCount += 1
                        minX = min(minX, x)
                        maxX = max(maxX, x)
                        minY = min(minY, y)
                        maxY = max(maxY, y)
                    }
                }
            }

            expect(
                redCount > 50,
                "Prominent red Lock button (\(label)) must render saturated red background fill (found \(redCount) red pixels)"
            )
            guard maxX - minX >= 4, maxY - minY >= 4 else { return }

            var whiteCount = 0
            var nearBlackCount = 0
            for y in (minY + 2)...(maxY - 2) {
                for x in (minX + 2)...(maxX - 2) {
                    guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    if c.redComponent > 0.85 && c.greenComponent > 0.85 && c.blueComponent > 0.85 {
                        whiteCount += 1
                    } else if c.redComponent < 0.25 && c.greenComponent < 0.25 && c.blueComponent < 0.25 {
                        nearBlackCount += 1
                    }
                }
            }

            expect(
                whiteCount > 10,
                "Prominent red Lock button (\(label)) must render crisp white label text & icon (found \(whiteCount) white pixels)"
            )
            expect(
                nearBlackCount == 0,
                "Prominent red Lock button (\(label)) must never render black/dark text on red fill (found \(nearBlackCount) near-black pixels)"
            )
        }

        verifyRedButtonRender(appearanceName: .aqua, activeState: .inactive, label: "Light Mode + inactive")
        verifyRedButtonRender(appearanceName: .darkAqua, activeState: .key, label: "Dark Mode + key")
    }
    static func testHUDToastSizingAndPositioning() {
        // This suite exercises the capsule pill and its placement math; the default style is Island now.
        let configManager = ConfigManager.shared
        let savedStyle = configManager.config.general.toastStyle
        defer { configManager.config.general.toastStyle = savedStyle }
        configManager.config.general.toastStyle = .glass

        let testScreen = NSRect(x: 0, y: 0, width: 1512, height: 950)

        // Geometry & timing defaults (explicit checks prevent silent regressions).
        expect(HUDToast.fixedHeight == 44, "HUDToast.fixedHeight must be 44pt (got \(HUDToast.fixedHeight))")
        expect(HUDToast.minWidth == 200, "HUDToast.minWidth must be 200pt (got \(HUDToast.minWidth))")
        expect(HUDToast.topInset == 80, "HUDToast.topInset must be 80pt (got \(HUDToast.topInset))")
        expect(HUDToast.defaultDuration == 2.0, "HUDToast.defaultDuration must be 2.0s (got \(HUDToast.defaultDuration))")

        // 1. Height must stay constant across different SF Symbols (non-tautological: measuredSize returns real fitting height).
        let toastSymbols: [(String, HUDToastTone)] = [
            ("checkmark.circle.fill", .success),
            ("doc.on.clipboard", .success),
            ("mic.slash.fill", .error),
            ("video.fill", .info),
            ("exclamationmark.triangle.fill", .warning),
            ("keyboard", .warning),
            ("bolt.fill", .warning),
            ("info.circle.fill", .info),
            ("arrow.clockwise", .info),
            ("xmark.octagon.fill", .error)
        ]
        let toastHeights = toastSymbols.map { HUDToast.measuredSize(title: "Sample Toast Title", symbol: $0.0, tone: $0.1).height }
        expect(
            toastHeights.allSatisfy { abs($0 - HUDToast.fixedHeight) < 0.5 },
            "HUDToast height must remain constant (\(HUDToast.fixedHeight)pt) across all icons (got: \(toastHeights))"
        )

        // 2. Short titles clamp to the pill's minimum width.
        let shortSize = HUDToast.measuredSize(title: "Hi", symbol: "checkmark.circle.fill", tone: .success)
        expect(
            abs(shortSize.width - HUDToast.minWidth) < 0.5,
            "Short HUDToast must clamp to minimum width (\(HUDToast.minWidth)pt) (got: \(shortSize.width))"
        )

        // 3. Long titles get their full natural width instead of clamping.
        let longSize = HUDToast.measuredSize(
            title: "Focus Zoom or switch scope to Everywhere to toggle camera",
            symbol: "video.slash",
            tone: .warning
        )
        expect(
            longSize.width > HUDToast.minWidth + 100,
            "Long HUDToast must measure full natural width instead of clamping (got: \(longSize.width))"
        )
        expect(
            longSize.width > shortSize.width,
            "HUDToast width must grow with title length (long \(longSize.width) <= short \(shortSize.width))"
        )

        // 4. Pure placement math: pixel-rounded, horizontally centered, multi-display safe, and clamped on narrow screens.
        let frame = HUDToast.defaultTopCenterFrame(forSize: longSize, inVisibleFrame: testScreen)
        expect(
            abs(frame.width - longSize.width) < 0.5 && abs(frame.height - longSize.height) < 0.5,
            "HUDToast placement frame must preserve the measured size (got: \(frame))"
        )
        expect(
            abs(frame.midX - testScreen.midX) <= 0.5,
            "HUDToast must be horizontally centered (got midX \(frame.midX), screen midX \(testScreen.midX))"
        )
        expect(
            frame.origin.x == floor(frame.origin.x) && frame.origin.y == floor(frame.origin.y),
            "HUDToast placement frame origin must be pixel-rounded (got: \(frame.origin))"
        )
        expect(
            abs(frame.maxY - (testScreen.maxY - HUDToast.topInset)) < 0.5,
            "HUDToast top edge must sit \(HUDToast.topInset)pt below the top of the visible frame (got maxY \(frame.maxY))"
        )

        let oddFrame = HUDToast.defaultTopCenterFrame(forSize: NSSize(width: 221, height: 44), inVisibleFrame: testScreen)
        expect(
            oddFrame.origin.x == floor(oddFrame.origin.x) && abs(oddFrame.midX - testScreen.midX) <= 0.5,
            "Odd-width HUDToast must stay pixel-aligned and centered (got: \(oddFrame))"
        )

        let secondaryScreen = NSRect(x: 1580, y: -200, width: 2560, height: 1415)
        let secFrame = HUDToast.defaultTopCenterFrame(forSize: longSize, inVisibleFrame: secondaryScreen)
        expect(
            abs(secFrame.midX - secondaryScreen.midX) <= 0.5 && abs(secFrame.maxY - (secondaryScreen.maxY - HUDToast.topInset)) < 0.5,
            "HUDToast placement must honor non-zero origin screens (got \(secFrame) for \(secondaryScreen))"
        )

        let narrowScreen = NSRect(x: 0, y: 0, width: 320, height: 600)
        let narrowFrame = HUDToast.defaultTopCenterFrame(forSize: NSSize(width: 520, height: 44), inVisibleFrame: narrowScreen)
        let expectedNarrowWidth = narrowScreen.width - HUDToast.screenHorizontalMargin * 2
        expect(
            abs(narrowFrame.width - expectedNarrowWidth) < 0.5
                && narrowFrame.minX >= HUDToast.screenHorizontalMargin
                && narrowFrame.maxX <= narrowScreen.width - HUDToast.screenHorizontalMargin,
            "HUDToast must clamp width within horizontal margins on narrow screens (got: \(narrowFrame))"
        )

        // 5. Live panel: show() presents, reuses the same panel, resizes, cancels stale timers, auto-dismisses, and dismiss() hides immediately.
        let toast = HUDToast.shared
        let firstTitle = "Self-test toast"
        toast.show(title: firstTitle, symbol: "checkmark.circle.fill", tone: .success, duration: 0.12)
        if let panel = toast.panelForTesting {
            expect(panel.isVisible, "HUDToast panel must be visible after show()")
            expect(panel.level == .statusBar, "HUDToast panel must float at .statusBar level (got: \(panel.level.rawValue))")
            expect(panel.ignoresMouseEvents, "HUDToast panel must ignore mouse events so it never steals clicks")
            expect(!panel.isOpaque, "HUDToast panel must be non-opaque for clean capsule edges")
            expect(panel.appearance?.name == .darkAqua, "HUDToast panel must force .darkAqua appearance")
            expect(panel.collectionBehavior.contains(.canJoinAllSpaces), "HUDToast panel must join all spaces")

            if let visible = HUDToast.liveVisibleFrame() {
                let expected = HUDToastLab.shared.effectivePlacement.frame(
                    forSize: HUDToast.measuredSize(title: firstTitle, symbol: "checkmark.circle.fill", tone: .success),
                    inVisibleFrame: visible
                )
                expect(
                    abs(panel.frame.midX - expected.midX) < 1
                        && abs(panel.frame.maxY - expected.maxY) < 1
                        && abs(panel.frame.width - expected.width) < 1,
                    "HUDToast panel frame must match top-center placement math (got \(panel.frame), expected \(expected))"
                )
            }

            let firstWidth = panel.frame.width
            let longTitle = "A much longer replacement toast for the self-test run"
            toast.show(title: longTitle, symbol: "info.circle.fill", tone: .info, duration: 0.35)
            expect(toast.panelForTesting === panel, "HUDToast must reuse the same panel instead of allocating a new one")
            expect(panel.isVisible, "Re-showing a new toast must keep the panel visible")
            expect(
                panel.frame.width > firstWidth + 80,
                "Re-showing a longer toast must widen panel frame (first \(firstWidth), new \(panel.frame.width))"
            )
            if let visible = HUDToast.liveVisibleFrame() {
                let expectedLong = HUDToastLab.shared.effectivePlacement.frame(
                    forSize: HUDToast.measuredSize(title: longTitle, symbol: "info.circle.fill", tone: .info),
                    inVisibleFrame: visible
                )
                expect(
                    abs(panel.frame.midX - expectedLong.midX) < 1
                        && abs(panel.frame.maxY - expectedLong.maxY) < 1
                        && abs(panel.frame.width - expectedLong.width) < 1,
                    "Replacement HUDToast panel frame must match new size & center (got \(panel.frame), expected \(expectedLong))"
                )
            }

            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.20))
            expect(panel.isVisible, "Re-showing a toast must cancel the previous auto-dismiss timer")

            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
            expect(!panel.isVisible, "HUDToast must auto-dismiss after replacement duration expires")

            toast.show(title: "Dismiss test", duration: 2.0)
            expect(panel.isVisible, "HUDToast panel must be visible before dismiss()")
            toast.dismiss()
            expect(!panel.isVisible, "HUDToast.dismiss() must immediately hide the floating panel")
        } else {
            failures.append("HUDToast.show() must create the floating panel")
        }

        // 6. Offscreen render: tinted icon, light title text, and clean capsule silhouette without stray side bars.
        let size = NSSize(width: 280, height: 88)
        guard let rep = renderOffscreenBitmap(
            ZStack {
                Color(red: 0.145, green: 0.149, blue: 0.165)
                HUDToast.makeToastView(title: "Copied to clipboard", symbol: "doc.on.clipboard", tone: .success)
            },
            size: size,
            appearanceName: .darkAqua,
            settleSeconds: 0.1
        ) else {
            failures.append("Could not allocate bitmap rep for HUDToast render check")
            return
        }

        var tintedIconPixels = 0
        var lightTextPixels = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if c.greenComponent > 0.55 && c.redComponent < 0.45 && c.blueComponent < 0.55 {
                    tintedIconPixels += 1
                }
                if c.redComponent > 0.8 && c.greenComponent > 0.8 && c.blueComponent > 0.8 {
                    lightTextPixels += 1
                }
            }
        }
        expect(tintedIconPixels > 20, "HUDToast must render its tinted SF Symbol (found \(tintedIconPixels) green pixels)")
        expect(lightTextPixels > 40, "HUDToast must render light title text (found \(lightTextPixels) light pixels)")

        if let bg = rep.colorAt(x: 2, y: 2)?.usingColorSpace(.sRGB) {
            let topY = rep.pixelsHigh / 2 - max(4, Int(round(10 * CGFloat(rep.pixelsHigh) / size.height)))
            var runs = 0
            var inRun = false
            for x in 0..<rep.pixelsWide {
                guard let c = rep.colorAt(x: x, y: topY)?.usingColorSpace(.sRGB) else { continue }
                let diff = abs(c.redComponent - bg.redComponent)
                    + abs(c.greenComponent - bg.greenComponent)
                    + abs(c.blueComponent - bg.blueComponent)
                if diff > 0.02 {
                    if !inRun {
                        runs += 1
                        inRun = true
                    }
                } else {
                    inRun = false
                }
            }
            expect(runs == 1, "HUDToast capsule edge must render as a single contiguous pill without stray side artifacts (found \(runs) runs)")
        } else {
            failures.append("Could not sample background pixel for HUDToast edge check")
        }
    }
    static func testAuditRegressionFixes() {
        // 1. Large >64 KB shell output must not deadlock pipe, and timeout must abort promptly.
        let bigRes = CustomCommandsModule.executeShellSync("head -c 131072 /dev/zero | tr '\\0' 'A'")
        expect(bigRes.exitCode == 0 && bigRes.output.count == 131072,
               "executeShellSync must handle >64 KB output without pipe deadlock (exit=\(bigRes.exitCode), len=\(bigRes.output.count))")

        let timeoutStart = CFAbsoluteTimeGetCurrent()
        let timeoutRes = CustomCommandsModule.executeShellSync("exec sleep 5", timeoutSeconds: 0.25)
        let timeoutElapsed = CFAbsoluteTimeGetCurrent() - timeoutStart
        expect(timeoutRes.exitCode != 0 && timeoutElapsed < 2.0,
               "executeShellSync must enforce timeout promptly (exit=\(timeoutRes.exitCode), elapsed=\(timeoutElapsed)s)")

        // 2. Home-path compaction must respect full path-component boundaries.
        expect(ConfigManager.compactHomePath("/Users/syed2/Desktop", home: "/Users/syed") == "/Users/syed2/Desktop",
               "Sibling home directory prefix must not be compacted to ~2")
        expect(ConfigManager.compactHomePath("/Users/syed", home: "/Users/syed") == "~",
               "Exact home path must compact to ~")
        expect(ConfigManager.compactHomePath("/Users/syed/Desktop", home: "/Users/syed") == "~/Desktop",
               "Home subdirectory must compact to ~/...")

        // 3. SnapGeometry.resolveZones must not drop cells on non-2x2 grids with stack presets.
        let div2x3 = DisplayDivision(columnWeights: [1, 1], rowWeights: [1, 1, 1])
        let usable = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let gaps = GapConfig(outerMarginPoints: 8, innerGapPoints: 8)
        for preset in [DisplayPresetKind.leftMainRightStack, DisplayPresetKind.leftStackRightMain] {
            let layout = DisplayLayoutConfig(
                display: DisplaySignature(),
                presetID: preset.rawValue,
                division: div2x3
            )
            let zones = SnapGeometry.resolveZones(
                layout: layout,
                usableAXRect: usable,
                primaryScreenHeight: 900,
                gaps: gaps
            )
            expect(zones.count == 6, "\(preset.rawValue) on a 2x3 division must return all 6 cells (got \(zones.count))")
        }

        // 4. PinnedScreenshotWindowController.forceClose() must be idempotent.
        if let ctx = CGContext(
            data: nil,
            width: 4,
            height: 4,
            bitsPerComponent: 8,
            bytesPerRow: 16,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImg = ctx.makeImage() {
            var closeCount = 0
            let controller = PinnedScreenshotWindowController(image: cgImg) { _ in
                closeCount += 1
            }
            controller.forceClose()
            controller.forceClose()
            expect(closeCount == 1, "PinnedScreenshotWindowController.forceClose() called twice must fire onClosed once (got \(closeCount))")
        }

        // 5. PortScanner.isSameProcess verifies live process identity and rejects mismatches/invalid PIDs.
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let selfName = ProcessInfo.processInfo.processName
        expect(
            PortScanner.isSameProcess(pid: selfPID, expectedProcessName: selfName, expectedExecutablePath: Bundle.main.executablePath),
            "PortScanner.isSameProcess must match current process"
        )
        expect(
            !PortScanner.isSameProcess(pid: selfPID, expectedProcessName: "__not_toolbox_process__", expectedExecutablePath: nil),
            "PortScanner.isSameProcess must reject mismatched process name"
        )
        expect(
            !PortScanner.isSameProcess(pid: -1, expectedProcessName: selfName, expectedExecutablePath: nil)
                && !PortScanner.isSameProcess(pid: 99999999, expectedProcessName: selfName, expectedExecutablePath: nil),
            "PortScanner.isSameProcess must reject invalid/non-existent PIDs"
        )
    }
}
