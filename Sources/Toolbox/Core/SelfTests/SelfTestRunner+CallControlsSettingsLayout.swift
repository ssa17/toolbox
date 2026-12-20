import Foundation
import SwiftUI

extension SelfTestRunner {
    /// Call Controls settings page: tab order and deep links, card summaries (Shortcuts, Call
    /// apps, headphones, Fine-tuning), scope captions, shortcut readiness lines, typing delay
    /// chips and clamping, the Reset Presets disabled state, app row helpers, and short copy.
    static func testCallControlsSettingsLayout() {
        let module = ModuleRegistry.shared.callControls
        expectEqual(module.id, "call_controls", "Call Controls settings layout suite must target the Call Controls module")

        // Tabs: General, Shortcuts, Call Apps, Audio.
        expectEqual(
            CallControlsSettingsTab.allCases,
            [.general, .shortcuts, .callApps, .audio],
            "Tabs must be General, Shortcuts, Call Apps, Audio"
        )
        expectEqual(
            CallControlsSettingsTab.allCases.map(\.title),
            ["General", "Shortcuts", "Call Apps", "Audio"],
            "Tab titles"
        )
        expectEqual(
            Set(CallControlsSettingsTab.allCases.map(\.symbolName)).count,
            CallControlsSettingsTab.allCases.count,
            "Each tab needs its own icon for the icon-only tab bar"
        )
        expectEqual(CallControlsSettingsTab.tab(focusing: .shortcuts), .shortcuts, "Shortcuts link must land on the Shortcuts tab")
        expectEqual(CallControlsSettingsTab.tab(focusing: .floatingPill), .general, "Floating pill link must land on General")
        expectEqual(
            ToolboxTabbedSettingsPage<CallControlsSettingsTab, EmptyView, EmptyView>.tab(for: .floatingPill),
            .general,
            "The tabbed page must follow the tab's own focus mapping"
        )

        testCallControlsShortcutSummaries()
        testCallControlsReadiness()
        testCallControlsCallAppSummaries()
        testCallControlsTypingDelay()
        testCallControlsPillAndAudioSummaries()
        testCallControlsSettingsCopy(module: module)
    }

    private static func testCallControlsShortcutSummaries() {
        let defaults = CallControlsConfig()
        let mute = CallControlsConfig.defaultMicShortcut.displayString
        expectEqual(CallControlsSettingsSummary.shortcutsCard(defaults), "Works everywhere", "Default Shortcuts card summary")

        var noCamera = CallControlsConfig()
        noCamera.videoShortcut = .none
        noCamera.overrideScope = .activeCallAppOnly
        expectEqual(
            CallControlsSettingsSummary.shortcutsCard(noCamera),
            "Works in the focused call app",
            "Shortcuts card follows the scope"
        )
        var noKeys = CallControlsConfig()
        noKeys.micShortcut = .none
        noKeys.videoShortcut = .none
        expectEqual(CallControlsSettingsSummary.shortcutsCard(noKeys), "No shortcuts set yet", "Shortcuts card with no keys")
        expectEqual(
            Set(CallOverrideScope.allCases.map(\.settingsWhere)).count,
            CallOverrideScope.allCases.count,
            "Each scope needs its own card footer"
        )

        // Scope: three short titles, each with its own caption and icon.
        expectEqual(
            CallOverrideScope.allCases.map(\.settingsTitle),
            ["Everywhere", "Open call apps", "Focused call app"],
            "Scope titles"
        )
        expectEqual(
            Set(CallOverrideScope.allCases.map(\.settingsCaption)).count,
            CallOverrideScope.allCases.count,
            "Each scope needs its own caption"
        )
        expectEqual(
            Set(CallOverrideScope.allCases.map(\.settingsSymbol)).count,
            CallOverrideScope.allCases.count,
            "Each scope needs its own icon"
        )

        // Mute and Mac-mic-only on the same keys warn; different keys don't.
        expectEqual(CallControlsSettingsSummary.osMuteClash(defaults), nil, "No clash when Mac mic only is empty")
        var clash = CallControlsConfig()
        clash.osMuteShortcut = clash.micShortcut
        expect(CallControlsSettingsSummary.osMuteClash(clash)?.contains(mute) == true, "Clash must name the shared keys")
        var emptyBoth = CallControlsConfig()
        emptyBoth.micShortcut = .none
        expectEqual(CallControlsSettingsSummary.osMuteClash(emptyBoth), nil, "Two empty shortcuts don't clash")
    }

    private static func testCallControlsReadiness() {
        typealias Summary = CallControlsSettingsSummary
        expectEqual(Summary.readinessText(.notSet), "Not set. Record keys to use it.", "Readiness: not set")
        expectEqual(Summary.readinessText(.featureOff), "Turn on Call Controls to use it.", "Readiness: feature off")
        expectEqual(Summary.readinessText(.needsAccessibility), "Waiting for Accessibility.", "Readiness: permission")
        expectEqual(
            Summary.readinessText(.everywhere(alsoApp: nil, waitsForCall: false)),
            "Works in any app. Mutes the Mac mic.",
            "Readiness: everywhere, no call app"
        )
        expectEqual(
            Summary.readinessText(.everywhere(alsoApp: "Zoom", waitsForCall: false)),
            "Works in any app. Also mutes Zoom.",
            "Readiness: everywhere with a call app"
        )
        expectEqual(
            Summary.readinessText(.everywhere(alsoApp: "Teams", waitsForCall: true)),
            "Works in any app. Teams joins once a call starts.",
            "Readiness: everywhere, app waits for a call"
        )
        expectEqual(
            Summary.readinessText(.ready(app: "Zoom", sends: "⌘ ⇧ A")),
            "Ready. Sends ⌘ ⇧ A to Zoom.",
            "Readiness: ready"
        )
        expectEqual(
            Summary.readinessText(.waiting(apps: ["Teams", "Zoom", "Meet"])),
            "Works in Teams, Zoom, Meet.",
            "Readiness: waiting lists the apps"
        )
        expect(!Summary.readinessText(.waiting(apps: [])).isEmpty, "Readiness: waiting with no apps still says something")
        expectEqual(Summary.readinessText(.unsupported(app: "FaceTime")), "FaceTime has no camera shortcut.", "Readiness: unsupported")
        expect(CallShortcutReadiness.ready(app: "Zoom", sends: "x").isActive, "Ready counts as active")
        expect(!CallShortcutReadiness.notSet.isActive, "Not set is not active")

        // The camera line lists the enabled apps that have a camera key.
        let videoApps = Summary.enabledAppNames(CallAppShortcutMapping.defaults) { !$0.videoShortcut.isEmpty }
        expectEqual(videoApps, ["Teams", "Zoom", "Meet"], "Default camera-capable apps")
    }

    private static func testCallControlsCallAppSummaries() {
        typealias Summary = CallControlsSettingsSummary
        let defaults = CallAppShortcutMapping.defaults
        expectEqual(Summary.callAppsCard(defaults), "6 on · Teams, Zoom, Slack, Meet +2", "Default Call apps card summary")

        var twoOn = defaults
        for index in twoOn.indices where index >= 2 {
            twoOn[index].enabled = false
        }
        expectEqual(Summary.callAppsCard(twoOn), "2 on · Teams, Zoom", "Call apps summary counts only apps that are on")

        var allOff = defaults
        for index in allOff.indices {
            allOff[index].enabled = false
        }
        expectEqual(Summary.callAppsCard(allOff), "All 6 apps off", "All apps off")
        expectEqual(Summary.callAppsCard([]), "No call apps", "Empty list")

        // Reset Presets is disabled until the list changes.
        expect(Summary.presetsAreUnchanged(defaults), "Default list must disable Reset Presets")
        var edited = defaults
        edited[0].enabled = false
        expect(!Summary.presetsAreUnchanged(edited), "A switched-off preset must enable Reset Presets")
        var rekeyed = defaults
        rekeyed[1].micShortcut = ShortcutSpec(key: "m", modifiers: [.command])
        expect(!Summary.presetsAreUnchanged(rekeyed), "Changed app keys must enable Reset Presets")
        var added = defaults
        added.append(CallAppShortcutMapping(appName: "Webex", bundleIdentifier: "com.cisco.webexmeetingsapp"))
        expect(!Summary.presetsAreUnchanged(added), "An added app must enable Reset Presets")

        // App rows: names, tags, built-in, and the window title gate.
        guard let meet = defaults.first(where: { $0.id == "google_meet" }),
              let slack = defaults.first(where: { $0.id == "slack" }) else {
            expect(false, "Default presets must include Google Meet and Slack")
            return
        }
        expectEqual(Summary.displayName(meet), "Google Meet", "Browser suffix is dropped from the name")
        expectEqual(Summary.capability(meet), "Web · Mic and camera", "Meet tag")
        expectEqual(Summary.capability(slack), "Mic only", "Slack tag")
        expectEqual(Summary.titleGate(meet), "Title has \u{201C}Meet\u{201D}", "Meet title gate tag")
        expectEqual(Summary.titleGate(slack), nil, "No title gate for Slack")
        expect(Summary.isBuiltIn(slack), "Slack is a built-in preset")
        let webex = CallAppShortcutMapping(appName: "Webex", bundleIdentifier: "com.cisco.webexmeetingsapp")
        expect(!Summary.isBuiltIn(webex), "An added app is not built in")
        expectEqual(Summary.capability(webex), "No keys yet", "An app with no keys says so")

        var gated = webex
        Summary.setTitleGate("Meeting", in: &gated)
        expectEqual(gated.requiredWindowTitleSubstring, "Meeting", "Title gate is saved")
        Summary.setTitleGate("", in: &gated)
        expectEqual(gated.requiredWindowTitleSubstring, nil, "Blank title gate clears it")
        Summary.setTitleGate("   ", in: &gated)
        expectEqual(Summary.titleGate(gated), nil, "A blank-looking gate shows no tag")
    }

    private static func testCallControlsTypingDelay() {
        expectEqual(
            CallControlsTypingDelay.presetsMs.map(CallControlsTypingDelay.label(ms:)),
            ["0.25 s", "0.45 s", "0.7 s", "1 s"],
            "Typing delay chip labels"
        )
        expectEqual(CallControlsTypingDelay.label(ms: 1500), "1.5 s", "Custom delay label")
        for ms in CallControlsTypingDelay.presetsMs {
            expect(CallControlsTypingDelay.range.contains(ms), "Delay preset \(ms) must be inside the config range")
        }
        expect(
            CallControlsTypingDelay.presetsMs.contains(CallControlsConfig().typingUnmuteDelayMs),
            "The default delay must be one of the chips"
        )
        expectEqual(CallControlsTypingDelay.range, 150...2000, "Custom delay range must match the config's clamp")
        let options = CallControlsTypingDelay.presetsMs.map { ToolboxChipOption("\($0)", value: $0) }
        expect(ToolboxChipPicker<Int>.isCustomValue(600, options: options), "600 ms must open with Custom selected")
        expect(!ToolboxChipPicker<Int>.isCustomValue(450, options: options), "450 ms must select its chip")

        var low = CallControlsConfig()
        CallControlsTypingDelay.set(10, in: &low)
        expectEqual(low.typingUnmuteDelayMs, 150, "Delay below the range clamps to 150 ms")
        var high = CallControlsConfig()
        CallControlsTypingDelay.set(9000, in: &high)
        expectEqual(high.typingUnmuteDelayMs, 2000, "Delay above the range clamps to 2000 ms")
        var inside = CallControlsConfig()
        CallControlsTypingDelay.set(800, in: &inside)
        expectEqual(inside.typingUnmuteDelayMs, 800, "Delay inside the range is kept")

        var typing = CallControlsConfig()
        expectEqual(CallControlsSettingsSummary.typingStatus(typing), "Off. Would unmute 0.45 s after typing.", "Typing off status")
        typing.autoMuteWhileTyping = true
        expectEqual(CallControlsSettingsSummary.typingStatus(typing), "0.45 s after your last key.", "Typing on status")
    }

    private static func testCallControlsPillAndAudioSummaries() {
        typealias Summary = CallControlsSettingsSummary
        var pill = CallControlsConfig()
        expectEqual(Summary.pillVisibility(pill, isCallActive: false), "Hidden until a call starts.", "Pill hidden between calls")
        expectEqual(Summary.pillVisibility(pill, isCallActive: true), "A call is on, so the pill shows.", "Pill shows during a call")
        pill.showFloatingPillOnlyDuringCalls = false
        expectEqual(Summary.pillVisibility(pill, isCallActive: false), "Always on screen.", "Pill always shown")
        pill.showFloatingMicIndicator = false
        expectEqual(Summary.pillVisibility(pill, isCallActive: true), "Pill is off.", "Pill off")

        let defaults = CallControlsConfig()
        expectEqual(
            Summary.fineTuning(defaults, hasCustomPillPosition: false),
            "Camera in pill · Default position · Toasts on",
            "Default Fine-tuning summary"
        )
        var tuned = CallControlsConfig()
        tuned.showVideoInFloatingIndicator = false
        tuned.showToasts = false
        expectEqual(
            Summary.fineTuning(tuned, hasCustomPillPosition: true),
            "No camera in pill · Moved pill · Toasts off",
            "Fine-tuning summary follows edits"
        )
        expect(Summary.cameraInPillSubtitle(CallAppShortcutMapping.defaults).contains("Teams, Zoom, Meet"), "Camera-in-pill subtitle names the apps")

        expectEqual(
            Summary.headphonesCard(defaults, fallbackName: nil),
            "Off · A headset mic lowers sound quality",
            "Headphones card when off"
        )
        var stereo = CallControlsConfig()
        stereo.preventBluetoothMicSwitch = true
        expectEqual(Summary.headphonesCard(stereo, fallbackName: nil), "On · Mic: Auto", "Headphones card with Auto")
        expectEqual(
            Summary.headphonesCard(stereo, fallbackName: "MacBook Pro Microphone"),
            "On · Mic: MacBook Pro Microphone",
            "Headphones card names the mic"
        )
        expectEqual(Summary.fallbackTitle(uid: nil, available: [], disconnectedUID: nil), "Auto", "Fallback: Auto")
        expectEqual(
            Summary.fallbackTitle(uid: "gone", available: [], disconnectedUID: "gone"),
            Summary.disconnectedFallbackTitle,
            "Fallback: unplugged mic"
        )
        expectEqual(Summary.pinnedApps(["Teams"]), "Teams", "One pinned app")
        expectEqual(Summary.pinnedApps(["Teams", "Zoom", "Slack"]), "Teams, Zoom and Slack", "Several pinned apps")
        expectEqual(Summary.pinnedWarningTitle(["Teams", "Zoom"]), "Teams and Zoom are using the headset mic", "Pinned title, plural")

        expectEqual(Summary.micStatus(isMuted: false, isTypingMuted: false, hasInput: true), "Mic live", "Mic live")
        expectEqual(Summary.micStatus(isMuted: true, isTypingMuted: false, hasInput: true), "Mic muted", "Mic muted")
        expectEqual(Summary.micStatus(isMuted: true, isTypingMuted: true, hasInput: true), "Muted while typing", "Typing mute")
        expectEqual(Summary.micStatus(isMuted: false, isTypingMuted: false, hasInput: false), "No mic", "No mic")
        expectEqual(Summary.cameraStatus(hasCamera: true, isActive: true), "Camera on", "Camera on")
        expectEqual(Summary.cameraStatus(hasCamera: false, isActive: false), "No camera", "No camera")
        expectEqual(Summary.lastAction("Zoom mute"), "Last: Zoom mute", "Last relayed action")
        expectEqual(Summary.lastAction(nil), nil, "No last action")
    }

    private static func testCallControlsSettingsCopy(module: CallControlsModule) {
        let emDash = "\u{2014}"
        let allCopy = CallControlsSettingsCopy.titles + CallControlsSettingsCopy.subtitles + CallControlsSettingsCopy.notes + [
            CallControlsSettingsSummary.shortcutsCard(CallControlsConfig()),
            CallControlsSettingsSummary.callAppsCard(CallAppShortcutMapping.defaults),
            CallControlsSettingsSummary.fineTuning(CallControlsConfig(), hasCustomPillPosition: false)
        ]
        for text in allCopy {
            expect(!text.contains(emDash), "Em dash in Call Controls settings copy: \(text)")
        }
        for subtitle in CallControlsSettingsCopy.subtitles {
            expect(subtitle.split(separator: " ").count <= 12, "Call Controls subtitle too long: \(subtitle)")
        }
        // Sentence case: no capitalized word after the first, except "Mac".
        let allowedCapitals: Set<String> = ["Mac", "Mac's"]
        for title in CallControlsSettingsCopy.titles {
            for word in title.split(separator: " ").dropFirst() {
                guard let first = word.first, first.isUppercase else { continue }
                expect(allowedCapitals.contains(String(word)), "Title not in sentence case: \(title)")
            }
        }
        expect(module.tagline.split(separator: " ").count <= 10, "Call Controls tagline must fit on one line: \(module.tagline)")
        expect(module.aboutSummary.contains("audio device switching"), "About must keep the audio switching the tagline dropped")
        expect(module.aboutSummary.contains("mute while typing"), "About must keep mute while typing")
        expect(module.aboutSummary.contains("stereo"), "About must keep headphones in stereo")
    }
}
