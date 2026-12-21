import Foundation

extension SelfTestRunner {
    static func testCallControlsTeamsAndMicSync() {
        // New Microsoft Teams needs AXEnhancedUserInterface for its WebView2 Accessibility tree.
        expect(
            CallShortcutRemapper.shouldEnableEnhancedWebAccessibility(bundleIdentifier: "com.microsoft.teams2"),
            "New Teams bundle ID must enable enhanced WebView accessibility"
        )
        expect(
            CallShortcutRemapper.shouldEnableEnhancedWebAccessibility(bundleIdentifier: " COM.MICROSOFT.TEAMS2 "),
            "New Teams bundle check must be case-insensitive and trim whitespace"
        )
        expect(
            !CallShortcutRemapper.shouldEnableEnhancedWebAccessibility(bundleIdentifier: "com.apple.Safari"),
            "Unrelated apps must not enable enhanced WebView accessibility"
        )
        expect(
            !CallShortcutRemapper.shouldEnableEnhancedWebAccessibility(bundleIdentifier: nil),
            "Missing bundle ID must not enable enhanced WebView accessibility"
        )

        // Teams mic button identifiers.
        expect(
            CallShortcutRemapper.isCallMicControlIdentifier("microphone-button"),
            "microphone-button DOM identifier must be recognized as the mic control"
        )
        expect(
            CallShortcutRemapper.isCallMicControlIdentifier("mic-button"),
            "mic-button DOM identifier must be recognized as the mic control"
        )
        expect(
            CallShortcutRemapper.isCallMicControlIdentifier(" MIC-BUTTON "),
            "Mic identifier recognition must trim and ignore case"
        )
        expect(
            !CallShortcutRemapper.isCallMicControlIdentifier("camera-button"),
            "camera-button must not be treated as the mic control"
        )
        expect(
            !CallShortcutRemapper.isCallMicControlIdentifier("microphone"),
            "A bare microphone token must not match a mic control identifier"
        )

        // Fallback classification from a control's accessibility value.
        expect(CallShortcutRemapper.classifyCallMuteControlValue(true) == true, "Bool true AX value means muted")
        expect(CallShortcutRemapper.classifyCallMuteControlValue(false) == false, "Bool false AX value means live")
        expect(CallShortcutRemapper.classifyCallMuteControlValue(1) == true, "Non-zero Int AX value means muted")
        expect(CallShortcutRemapper.classifyCallMuteControlValue(0) == false, "Zero Int AX value means live")
        expect(
            CallShortcutRemapper.classifyCallMuteControlValue("Unmute mic") == true,
            "String AX value must use the mute label classifier (muted)"
        )
        expect(
            CallShortcutRemapper.classifyCallMuteControlValue("Mute mic") == false,
            "String AX value must use the mute label classifier (live)"
        )
        expect(CallShortcutRemapper.classifyCallMuteControlValue(nil) == nil, "nil AX value means unknown")
        expect(
            CallShortcutRemapper.classifyCallMuteControlValue("Camera settings") == nil,
            "Unrelated AX value must not classify as mic state"
        )

        // Explicit pill/menu tap honors the visible muted state and avoids blind app toggles.
        expect(
            CallControlsModule.planSmartMicToggle(
                hasCallAppTarget: true,
                knownCallAppMuted: false,
                effectiveMuted: true,
                hardwareInputMuted: true,
                isTypingMuted: false,
                defaultInputAvailable: true
            ) == CallControlsModule.SmartMicTogglePlan(
                nextMuted: false,
                shouldRelayToCallApp: false,
                hardwareMuteTarget: false,
                hardwareFallbackOwned: false,
                clearTypingMute: false
            ),
            "Owned hardware fallback + live app: one pill tap clears hardware and never relays a mute"
        )
        expect(
            CallControlsModule.planSmartMicToggle(
                hasCallAppTarget: true,
                knownCallAppMuted: false,
                effectiveMuted: true,
                hardwareInputMuted: true,
                isTypingMuted: false,
                defaultInputAvailable: true
            ) == CallControlsModule.SmartMicTogglePlan(
                nextMuted: false,
                shouldRelayToCallApp: false,
                hardwareMuteTarget: false,
                hardwareFallbackOwned: false,
                clearTypingMute: false
            ),
            "Deliberate hardware mute + live app: pill tap unmutes hardware without relaying"
        )
        expect(
            CallControlsModule.planSmartMicToggle(
                hasCallAppTarget: true,
                knownCallAppMuted: true,
                effectiveMuted: true,
                hardwareInputMuted: false,
                isTypingMuted: false,
                defaultInputAvailable: true
            ) == CallControlsModule.SmartMicTogglePlan(
                nextMuted: false,
                shouldRelayToCallApp: true,
                hardwareMuteTarget: nil,
                hardwareFallbackOwned: false,
                clearTypingMute: false
            ),
            "App muted + hardware live: tap relays unmute"
        )
        expect(
            CallControlsModule.planSmartMicToggle(
                hasCallAppTarget: true,
                knownCallAppMuted: true,
                effectiveMuted: true,
                hardwareInputMuted: true,
                isTypingMuted: false,
                defaultInputAvailable: true
            ) == CallControlsModule.SmartMicTogglePlan(
                nextMuted: false,
                shouldRelayToCallApp: true,
                hardwareMuteTarget: false,
                hardwareFallbackOwned: false,
                clearTypingMute: false
            ),
            "App muted + hardware muted: tap clears hardware and relays unmute"
        )
        expect(
            CallControlsModule.planSmartMicToggle(
                hasCallAppTarget: true,
                knownCallAppMuted: false,
                effectiveMuted: false,
                hardwareInputMuted: false,
                isTypingMuted: false,
                defaultInputAvailable: true
            ) == CallControlsModule.SmartMicTogglePlan(
                nextMuted: true,
                shouldRelayToCallApp: true,
                hardwareMuteTarget: nil,
                hardwareFallbackOwned: false,
                clearTypingMute: false
            ),
            "App live + hardware live: tap relays mute"
        )
        expect(
            CallControlsModule.planSmartMicToggle(
                hasCallAppTarget: true,
                knownCallAppMuted: nil,
                effectiveMuted: true,
                hardwareInputMuted: true,
                isTypingMuted: false,
                defaultInputAvailable: true
            ) == CallControlsModule.SmartMicTogglePlan(
                nextMuted: false,
                shouldRelayToCallApp: false,
                hardwareMuteTarget: false,
                hardwareFallbackOwned: false,
                clearTypingMute: false
            ),
            "Unknown app state with hardware-only mute must clear hardware without a blind toggle"
        )
        expect(
            CallControlsModule.planSmartMicToggle(
                hasCallAppTarget: true,
                knownCallAppMuted: nil,
                effectiveMuted: false,
                hardwareInputMuted: false,
                isTypingMuted: false,
                defaultInputAvailable: true
            ) == CallControlsModule.SmartMicTogglePlan(
                nextMuted: true,
                shouldRelayToCallApp: true,
                hardwareMuteTarget: nil,
                hardwareFallbackOwned: false,
                clearTypingMute: false
            ),
            "Unknown app state with live hardware must toggle toward muted"
        )
        expect(
            CallControlsModule.planSmartMicToggle(
                hasCallAppTarget: true,
                knownCallAppMuted: false,
                effectiveMuted: true,
                hardwareInputMuted: false,
                isTypingMuted: true,
                defaultInputAvailable: true
            ) == CallControlsModule.SmartMicTogglePlan(
                nextMuted: false,
                shouldRelayToCallApp: false,
                hardwareMuteTarget: nil,
                hardwareFallbackOwned: false,
                clearTypingMute: true
            ),
            "Live app + typing mute: tap clears typing mute without relaying"
        )

        // No call app: hardware fallback toggle tracks Toolbox ownership.
        expect(
            CallControlsModule.planSmartMicToggle(
                hasCallAppTarget: false,
                knownCallAppMuted: nil,
                effectiveMuted: false,
                hardwareInputMuted: false,
                isTypingMuted: false,
                defaultInputAvailable: true
            ) == CallControlsModule.SmartMicTogglePlan(
                nextMuted: true,
                shouldRelayToCallApp: false,
                hardwareMuteTarget: true,
                hardwareFallbackOwned: true,
                clearTypingMute: false
            ),
            "Hardware fallback mute without a call app must be owned by Toolbox"
        )
        expect(
            CallControlsModule.planSmartMicToggle(
                hasCallAppTarget: false,
                knownCallAppMuted: nil,
                effectiveMuted: true,
                hardwareInputMuted: true,
                isTypingMuted: false,
                defaultInputAvailable: true
            ) == CallControlsModule.SmartMicTogglePlan(
                nextMuted: false,
                shouldRelayToCallApp: false,
                hardwareMuteTarget: false,
                hardwareFallbackOwned: false,
                clearTypingMute: false
            ),
            "Hardware fallback unmute must clear hardware without relay or ownership"
        )
        expect(
            CallControlsModule.planSmartMicToggle(
                hasCallAppTarget: false,
                knownCallAppMuted: nil,
                effectiveMuted: false,
                hardwareInputMuted: false,
                isTypingMuted: false,
                defaultInputAvailable: false
            ) == CallControlsModule.SmartMicTogglePlan(
                nextMuted: true,
                shouldRelayToCallApp: false,
                hardwareMuteTarget: nil,
                hardwareFallbackOwned: false,
                clearTypingMute: false
            ),
            "Fallback without an input device must not claim hardware mute ownership"
        )

        // Owned fallback clearing applies only to live call apps; deliberate hardware mutes stay.
        expect(
            CallControlsModule.shouldClearOwnedHardwareMute(
                observedCallAppMuted: false,
                hardwareInputMuted: true,
                ownedByToolbox: true
            ),
            "Owned hardware fallback must clear when a call app reports live"
        )
        expect(
            !CallControlsModule.shouldClearOwnedHardwareMute(
                observedCallAppMuted: false,
                hardwareInputMuted: true,
                ownedByToolbox: false
            ),
            "Deliberate user/OS hardware mute must stay untouched when a call app reports live"
        )
        expect(
            !CallControlsModule.shouldClearOwnedHardwareMute(
                observedCallAppMuted: true,
                hardwareInputMuted: true,
                ownedByToolbox: true
            ),
            "Muted call app must not clear owned hardware mute"
        )
        expect(
            !CallControlsModule.shouldClearOwnedHardwareMute(
                observedCallAppMuted: nil,
                hardwareInputMuted: true,
                ownedByToolbox: true
            ),
            "Unknown call app state must not clear owned hardware mute"
        )
        expect(
            !CallControlsModule.shouldClearOwnedHardwareMute(
                observedCallAppMuted: false,
                hardwareInputMuted: false,
                ownedByToolbox: true
            ),
            "Live hardware must not trigger an owned fallback clear"
        )
        expect(
            CallControlsModule.fallbackHardwareMuteIsToolboxOwned(
                nextMuted: true,
                isCallOrMediaActive: true
            ),
            "A fallback mute during active call/media activity is Toolbox-owned"
        )
        expect(
            !CallControlsModule.fallbackHardwareMuteIsToolboxOwned(
                nextMuted: true,
                isCallOrMediaActive: false
            ),
            "A deliberate pre-call mute must stay user-owned"
        )
        expect(
            !CallControlsModule.fallbackHardwareMuteIsToolboxOwned(
                nextMuted: false,
                isCallOrMediaActive: true
            ),
            "Unmuting time is never marked as a Toolbox-owned mute"
        )
    }

    static func testCallControlsVideoStateSync() {
        expect(
            CallControlsModule.videoRelaySettleWindow == 1.2,
            "Video relay settle window must be 1.2s"
        )

        // Rapid presses within the settle window ignore stale pre-relay AX and alternate cached state.
        expect(
            !CallControlsModule.planRelayedVideoState(
                preRelayAppVideoOn: true,
                cachedAppVideoOn: true,
                lastVideoRelayUptime: 10.0,
                now: 10.2,
                hardwareCameraActive: true
            ),
            "First rapid press within settle window must flip cached camera-on to off despite stale pre-relay on"
        )
        expect(
            CallControlsModule.planRelayedVideoState(
                preRelayAppVideoOn: true,
                cachedAppVideoOn: false,
                lastVideoRelayUptime: 10.2,
                now: 10.4,
                hardwareCameraActive: true
            ),
            "Second rapid press within settle window must flip cached camera-off back on despite stale pre-relay on"
        )
        expect(
            !CallControlsModule.planRelayedVideoState(
                preRelayAppVideoOn: false,
                cachedAppVideoOn: true,
                lastVideoRelayUptime: 10.4,
                now: 10.6,
                hardwareCameraActive: false
            ),
            "Third rapid press within settle window must alternate back off"
        )

        // Once the settle window expires, pre-relay AX state wins.
        expect(
            CallControlsModule.planRelayedVideoState(
                preRelayAppVideoOn: false,
                cachedAppVideoOn: true,
                lastVideoRelayUptime: 10.0,
                now: 11.3,
                hardwareCameraActive: true
            ),
            "After the settle window pre-relay camera-off must win and plan camera on"
        )
        expect(
            CallControlsModule.planRelayedVideoState(
                preRelayAppVideoOn: true,
                cachedAppVideoOn: false,
                lastVideoRelayUptime: 10.0,
                now: 12.0,
                hardwareCameraActive: false
            ) == false,
            "After the settle window pre-relay camera-on must win and plan camera off"
        )

        // Unknown pre-relay state falls back to cached state, then hardware camera status.
        expect(
            CallControlsModule.planRelayedVideoState(
                preRelayAppVideoOn: nil,
                cachedAppVideoOn: false,
                lastVideoRelayUptime: 10.0,
                now: 12.0,
                hardwareCameraActive: true
            ),
            "Unknown pre-relay with cached off must flip cached state on"
        )
        expect(
            CallControlsModule.planRelayedVideoState(
                preRelayAppVideoOn: nil,
                cachedAppVideoOn: true,
                lastVideoRelayUptime: 10.0,
                now: 12.0,
                hardwareCameraActive: false
            ) == false,
            "Unknown pre-relay with cached on must flip cached state off"
        )
        expect(
            CallControlsModule.planRelayedVideoState(
                preRelayAppVideoOn: nil,
                cachedAppVideoOn: nil,
                lastVideoRelayUptime: 0,
                now: 10.0,
                hardwareCameraActive: true
            ) == false,
            "Unknown pre-relay and cache with hardware camera on must plan camera off"
        )
        expect(
            CallControlsModule.planRelayedVideoState(
                preRelayAppVideoOn: nil,
                cachedAppVideoOn: nil,
                lastVideoRelayUptime: 0,
                now: 10.0,
                hardwareCameraActive: false
            ),
            "Unknown pre-relay and cache with hardware camera off must plan camera on"
        )
        expect(
            !CallControlsModule.planRelayedVideoState(
                preRelayAppVideoOn: nil,
                cachedAppVideoOn: true,
                lastVideoRelayUptime: 10.0,
                now: 11.3,
                hardwareCameraActive: true
            ),
            "Old cached state outside the settle window must still flip when pre-relay is unknown"
        )

        // Sentinel zero and the exact settle-window boundary must not be treated as active.
        expect(
            !CallControlsModule.isWithinVideoRelaySettleWindow(
                lastVideoRelayUptime: 0,
                now: 0.5
            ),
            "Zero timestamp sentinel must not trigger the settle window"
        )
        expect(
            CallControlsModule.planRelayedVideoState(
                preRelayAppVideoOn: false,
                cachedAppVideoOn: true,
                lastVideoRelayUptime: 0,
                now: 0.5,
                hardwareCameraActive: true
            ),
            "With the zero sentinel ignored, pre-relay state must win even early in process uptime"
        )
        expect(
            CallControlsModule.isWithinVideoRelaySettleWindow(
                lastVideoRelayUptime: 10.0,
                now: 10.0 + CallControlsModule.videoRelaySettleWindow + 0.001
            ) == false,
            "Just past the settle-window boundary must be outside the window"
        )
        expect(
            CallControlsModule.planRelayedVideoState(
                preRelayAppVideoOn: false,
                cachedAppVideoOn: true,
                lastVideoRelayUptime: 10.0,
                now: 10.0 + CallControlsModule.videoRelaySettleWindow + 0.001,
                hardwareCameraActive: true
            ),
            "Just past the settle-window boundary pre-relay state must win"
        )
    }
}
