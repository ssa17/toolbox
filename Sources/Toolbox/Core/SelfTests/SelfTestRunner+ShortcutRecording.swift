import AppKit
import Carbon
import CoreGraphics
import Foundation

extension SelfTestRunner {
    /// Recording a taken combo must reach the recorder (nothing else fires) and name its owner.
    static func testShortcutRecordingCapturesTakenCombosAndNamesOwner() {
        let manager = HotKeyManager.shared
        let recorder = ShortcutRecorderCoordinator.shared
        recorder.stopRecording()

        // 1. Recording pauses macOS / other-app global shortcuts and restores them afterwards.
        expect(!manager.isSystemHotKeyModePausedForRecording, "System hotkeys must not start paused")
        recorder.beginRecording(id: "selftest.recording-gate", anchorButtonFrameInWindow: { nil }, onCapture: { _ in })
        expect(manager.isSuspendedForRecording, "Recording must suspend Toolbox hotkeys")
        expect(manager.isSystemHotKeyModePausedForRecording, "Recording must pause macOS and other apps' global shortcuts")
        recorder.stopRecording(ifID: "selftest.recording-gate")
        expect(!manager.isSuspendedForRecording, "Stopping recording must re-arm Toolbox hotkeys")
        expect(!manager.isSystemHotKeyModePausedForRecording, "Stopping recording must restore macOS and other apps' global shortcuts")

        // 2. Window Switcher hands its trigger combo to the recorder instead of opening the HUD.
        var idleState = WindowSwitcherTapState()
        let recordingDecision = WindowSwitcherEventTap.decideKeyDown(
            keyCode: UInt16(kVK_Tab),
            flags: .maskAlternate,
            characters: nil,
            isAutoRepeat: false,
            userData: 0,
            isRecordingShortcut: true,
            state: &idleState
        )
        expectEqual(recordingDecision, .passThrough, "⌥ Tab must pass through to the recorder while recording")
        expect(!idleState.isHUDOpen, "Recording ⌥ Tab must not open the Window Switcher HUD")

        var normalState = WindowSwitcherTapState()
        let normalDecision = WindowSwitcherEventTap.decideKeyDown(
            keyCode: UInt16(kVK_Tab),
            flags: .maskAlternate,
            characters: nil,
            isAutoRepeat: false,
            userData: 0,
            isRecordingShortcut: false,
            state: &normalState
        )
        expectEqual(normalDecision, .openAndCycle(reverse: false), "⌥ Tab must still open the HUD when not recording")

        // 3. Call Controls lets the recorder see its combo instead of toggling the mic.
        let remapper = CallShortcutRemapper()
        let hyperSpace = ShortcutSpec(key: "space", modifiers: [.control, .option, .command])
        remapper.updateSimulatedContext(SimulatedCallContext(
            frontmostBundleID: nil,
            frontmostPID: nil,
            frontmostWindowTitle: nil,
            runningApps: [],
            simulateAccessibilityGranted: true,
            osMuteShortcut: hyperSpace
        ))
        if let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Space), keyDown: true) {
            keyDown.flags = [.maskControl, .maskAlternate, .maskCommand]
            expect(remapper.handle(type: .keyDown, event: keyDown) == nil, "Call Controls must swallow its mute combo normally")
            manager.setSuspendedForRecording(true)
            expect(remapper.handle(type: .keyDown, event: keyDown) != nil, "Call Controls must pass its mute combo through while recording")
            manager.setSuspendedForRecording(false)
        } else {
            fail("Could not synthesize a ⌃⌥⌘ Space keyDown event")
        }
        remapper.updateSimulatedContext(nil)

        // 4. A combo the Window Switcher owns names Window Switcher, without a misleading "Assign Here".
        var cfg = ToolboxConfig()
        cfg.windowSwitcher.enabled = true
        cfg.windowSwitcher.triggerModifier = .option
        cfg.windowSwitcher.triggerKey = "tab"
        cfg.clipboard.enabled = true
        let optTab = ShortcutSpec(key: "tab", modifiers: [.option])
        let optShiftTab = ShortcutSpec(key: "tab", modifiers: [.option, .shift])
        expect(
            ShortcutCatalog.reservedFeatureConflictDescription(for: optTab, in: cfg)?.contains("Window Switcher") == true,
            "⌥ Tab must be reported as owned by Window Switcher"
        )
        expect(
            ShortcutCatalog.reservedFeatureConflictDescription(for: optShiftTab, in: cfg)?.contains("Window Switcher") == true,
            "⌥ ⇧ Tab must be reported as owned by Window Switcher"
        )
        expect(
            ShortcutCatalog.reservedFeatureConflictDescription(for: ShortcutSpec(key: "a", modifiers: [.option]), in: cfg) == nil,
            "Unrelated combos must not be attributed to Window Switcher"
        )
        var switcherOff = cfg
        switcherOff.windowSwitcher.enabled = false
        expect(
            ShortcutCatalog.reservedFeatureConflictDescription(for: optTab, in: switcherOff) == nil,
            "A disabled Window Switcher must not claim its trigger"
        )

        let issue = ShortcutConflictResolver.resolve(
            shortcut: optTab,
            sourceID: "clipboard",
            registrationKey: nil,
            config: cfg,
            hotKeyManager: manager
        )
        if case .reservedByFeature(let message) = issue {
            expect(message.contains("Window Switcher"), "Recorder conflict must name Window Switcher (got \(message))")
        } else {
            fail("Recording ⌥ Tab must resolve to .reservedByFeature (got \(String(describing: issue)))")
        }
        expect(issue?.isInApp == false, "Window Switcher trigger conflicts must not offer Assign Here")

        var clipboardOnTrigger = cfg
        clipboardOnTrigger.clipboard.shortcut = optTab
        expect(
            ShortcutCatalog.activeConflictDescriptorIDs(in: clipboardOnTrigger, hotKeyManager: manager).contains("clipboard"),
            "A shortcut on the Window Switcher trigger must be flagged in the Conflicts filter"
        )

        // 5. macOS shortcut names come from their System Settings entry and match the well-known labels.
        expectEqual(HotKeyManager.symbolicHotKeyNames[64], "Spotlight Search", "Symbolic hotkey 64 name")
        expectEqual(HotKeyManager.symbolicHotKeyNames[118], "Switch to Desktop 1", "Symbolic hotkey 118 name")
        expectEqual(HotKeyManager.symbolicHotKeyNames[126], "Switch to Desktop 9", "Symbolic hotkey 126 name")
        let pairs: [(Int, ShortcutSpec)] = [
            (28, ShortcutSpec(key: "3", modifiers: [.command, .shift])),
            (30, ShortcutSpec(key: "4", modifiers: [.command, .shift])),
            (184, ShortcutSpec(key: "5", modifiers: [.command, .shift])),
            (32, ShortcutSpec(key: "up", modifiers: [.control])),
            (64, ShortcutSpec(key: "space", modifiers: [.command]))
        ]
        for (id, spec) in pairs {
            expectEqual(
                HotKeyManager.symbolicHotKeyNames[id],
                HotKeyManager.wellKnownSystemShortcuts[spec],
                "Symbolic hotkey \(id) must match the well-known label for \(spec.displayString)"
            )
        }
    }
}
