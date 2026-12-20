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

    static func testKeyCapRecorderConflictRejectionAndTokens() {
        let recorder = ShortcutRecorderCoordinator.shared
        recorder.stopRecording()

        let conflictMessage = "Already used by Clipboard History"
        let conflictSpec = ShortcutSpec(key: "v", modifiers: [.control, .option, .command])
        let validSpec = ShortcutSpec(key: "j", modifiers: [.command, .shift])

        var captured: [ShortcutSpec] = []
        let makeKeyEvent = makeRecorderKeyEvent
        let validate: (ShortcutSpec) -> ShortcutCaptureVerdict = { spec in
            spec == conflictSpec ? .blocked(message: conflictMessage) : .accept
        }

        // 1. A refused combo keeps recording active and records the full token list.
        recorder.beginRecording(
            id: "selftest.conflict-reject",
            anchorButtonFrameInWindow: { nil },
            validateCapture: validate,
            onCapture: { captured.append($0) }
        )

        if let holdAllMods = makeKeyEvent(.flagsChanged, UInt16(kVK_Command), [.control, .option, .command], false) {
            expect(!recorder.handleKeyEvent(holdAllMods), "flagsChanged should pass through")
        }

        let baselineRejections = recorder.rejectionCount
        guard let conflictEvent = makeKeyEvent(.keyDown, UInt16(kVK_ANSI_V), [.control, .option, .command], false) else {
            fail("Could not synthesize conflicting keyDown event")
            return
        }
        expect(recorder.handleKeyEvent(conflictEvent), "Conflicting keyDown must be swallowed")
        expectEqual(recorder.activeRecorderID, "selftest.conflict-reject", "Conflict must keep recording active")
        expect(captured.isEmpty, "Conflict must not call onCapture")
        expectEqual(recorder.rejectedTokens, ["⌃", "⌥", "⌘", "V"], "Conflict must record full rejected tokens")
        expectEqual(recorder.rejectionKind, .conflict, "Rejection kind must be .conflict")
        expectEqual(recorder.bareKeyHint, conflictMessage, "Conflict message must surface in bareKeyHint")
        expectEqual(recorder.rejectionCount, baselineRejections + 1, "Conflict must bump rejectionCount")

        // 1b. Holding down a conflicting key (auto-repeat) must not spam rejectionCount.
        if let repeatConflictEvent = makeKeyEvent(.keyDown, UInt16(kVK_ANSI_V), [.control, .option, .command], true) {
            expect(recorder.handleKeyEvent(repeatConflictEvent), "Repeated conflicting keyDown must be swallowed")
            expectEqual(recorder.rejectionCount, baselineRejections + 1, "Auto-repeat must not bump rejectionCount")
        } else {
            fail("Could not synthesize repeated conflicting keyDown event")
        }

        // 1c. Lifting modifiers step-by-step after a conflict must keep the message visible.
        if let releaseCtrl = makeKeyEvent(.flagsChanged, UInt16(kVK_Control), [.option, .command], false),
           let releaseAll = makeKeyEvent(.flagsChanged, UInt16(kVK_Command), [], false) {
            expect(!recorder.handleKeyEvent(releaseCtrl), "flagsChanged should pass through")
            expectEqual(recorder.rejectedTokens, ["⌃", "⌥", "⌘", "V"], "Releasing a modifier must preserve rejectedTokens")
            expectEqual(recorder.rejectionKind, .conflict, "Releasing a modifier must preserve rejectionKind")
            expectEqual(recorder.bareKeyHint, conflictMessage, "Releasing a modifier must preserve conflict message")

            expect(!recorder.handleKeyEvent(releaseAll), "flagsChanged should pass through")
            expectEqual(recorder.rejectedTokens, ["⌃", "⌥", "⌘", "V"], "Releasing all modifiers must preserve rejectedTokens")
            expectEqual(recorder.rejectionKind, .conflict, "Releasing all modifiers must preserve rejectionKind")
            expectEqual(recorder.bareKeyHint, conflictMessage, "Releasing all modifiers must preserve conflict message")
        } else {
            fail("Could not synthesize modifier release events")
        }

        // 2. Pressing a new modifier clears the stale rejection.
        guard let modEvent = makeKeyEvent(.flagsChanged, UInt16(kVK_Command), [.command], false) else {
            fail("Could not synthesize flagsChanged event")
            return
        }
        expect(!recorder.handleKeyEvent(modEvent), "flagsChanged should pass through")
        expect(recorder.rejectedTokens.isEmpty, "New modifier hold must clear rejectedTokens")
        expect(recorder.bareKeyHint == nil, "New modifier hold must clear bareKeyHint")
        expect(recorder.rejectionKind == nil, "New modifier hold must clear rejectionKind")

        // 3. Valid non-conflicting combo commits and stops recording.
        guard let validEvent = makeKeyEvent(.keyDown, UInt16(kVK_ANSI_J), [.command, .shift], false) else {
            fail("Could not synthesize valid keyDown event")
            return
        }
        expect(recorder.handleKeyEvent(validEvent), "Valid keyDown must be swallowed")
        expect(recorder.activeRecorderID == nil, "Valid capture must stop recording")
        expectEqual(captured, [validSpec], "Valid capture must invoke onCapture once")

        // 4. Esc cancels after a conflict rejection without calling onCapture.
        captured.removeAll()
        recorder.beginRecording(
            id: "selftest.conflict-esc",
            anchorButtonFrameInWindow: { nil },
            validateCapture: validate,
            onCapture: { captured.append($0) }
        )
        expect(recorder.handleKeyEvent(conflictEvent), "Conflicting keyDown must be swallowed")
        guard let escEvent = makeKeyEvent(.keyDown, UInt16(kVK_Escape), [], false) else {
            fail("Could not synthesize Escape keyDown event")
            return
        }
        expect(recorder.handleKeyEvent(escEvent), "Escape must be swallowed")
        expect(recorder.activeRecorderID == nil, "Escape must stop recording")
        expect(captured.isEmpty, "Escape after conflict must not call onCapture")

        // 5. Delete clears after a conflict rejection.
        captured.removeAll()
        recorder.beginRecording(
            id: "selftest.conflict-delete",
            anchorButtonFrameInWindow: { nil },
            validateCapture: validate,
            onCapture: { captured.append($0) }
        )
        expect(recorder.handleKeyEvent(conflictEvent), "Conflicting keyDown must be swallowed")
        guard let deleteEvent = makeKeyEvent(.keyDown, UInt16(kVK_Delete), [], false) else {
            fail("Could not synthesize Delete keyDown event")
            return
        }
        expect(recorder.handleKeyEvent(deleteEvent), "Delete must be swallowed")
        expect(recorder.activeRecorderID == nil, "Delete must stop recording")
        expectEqual(captured, [.none], "Delete after conflict must clear via onCapture(.none)")

        // 6. KeyCapRow(text:) splits space-delimited tokens identically to ShortcutPill(text:).
        let textRow = KeyCapRow(text: "⌃ ⌥ ⌘ K")
        expectEqual(textRow.tokens, ["⌃", "⌥", "⌘", "K"], "KeyCapRow(text:) must split tokens on spaces")
    }

    /// ⌃⌥⌘⌫ is consumed by macOS (Universal Control) below CGEvent taps, Carbon hotkeys,
    /// and keyboard state queries. The recorder matches it against its reserved list and
    /// watches raw HID input while recording.
    static func testRecorderDetectsMacOSReservedShortcut() {
        typealias C = ShortcutRecorderCoordinator
        let combo = ShortcutSpec(key: "delete", modifiers: [.command, .control, .option])

        expectEqual(C.macOSReservedShortcuts.count, 1, "Reserved shortcut list should have one entry")
        expectEqual(C.reservedShortcut(for: combo)?.owner, "Universal Control", "⌃⌥⌘⌫ must report Universal Control")
        expectEqual(C.reservedShortcut(for: combo)?.shortcut.displayString, "⌃ ⌥ ⌘ ⌫", "Reserved combo must display as ⌃ ⌥ ⌘ ⌫")
        expect(C.reservedShortcut(for: ShortcutSpec(key: "delete", modifiers: [.control, .option])) == nil,
               "⌃⌥⌫ is not reserved")
        expect(C.reservedShortcut(for: ShortcutSpec(key: "delete", modifiers: [.control, .option, .command, .shift])) == nil,
               "⇧⌃⌥⌘⌫ is not reserved")
        expect(C.reservedShortcut(for: ShortcutSpec(key: "l", modifiers: [.control, .option, .command])) == nil,
               "⌃⌥⌘L is not reserved")

        expect(C.reservedShortcutMessage(owner: "Universal Control", hyperKeyEnabled: true).contains("Caps Lock"),
               "With Hyper Key on, the message must point to Caps Lock")
        expect(!C.reservedShortcutMessage(owner: "Universal Control", hyperKeyEnabled: false).contains("Caps Lock"),
               "With Hyper Key off, the message must not mention Caps Lock")
    }

    static func makeRecorderKeyEvent(
        _ type: NSEvent.EventType,
        _ keyCode: UInt16,
        _ flags: NSEvent.ModifierFlags,
        _ isARepeat: Bool
    ) -> NSEvent? {
        NSEvent.keyEvent(
            with: type,
            location: .zero,
            modifierFlags: flags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: isARepeat,
            keyCode: keyCode
        )
    }

    /// A taken combo asks first; pressing the same combo again saves it.
    static func testRecorderSecondPressConfirmsTakenCombo() {
        let recorder = ShortcutRecorderCoordinator.shared
        recorder.stopRecording()

        let taken = ShortcutSpec(key: "v", modifiers: [.control, .option, .command])
        let otherTaken = ShortcutSpec(key: "k", modifiers: [.control, .option, .command])
        let verdicts: [ShortcutSpec: ShortcutCaptureVerdict] = [
            taken: .confirm(owner: "Clipboard History", movesBinding: true),
            otherTaken: .confirm(owner: "macOS (Spotlight Search)", movesBinding: false)
        ]
        let hyperMods: NSEvent.ModifierFlags = [.control, .option, .command]
        var captured: [ShortcutSpec] = []

        func begin(_ id: String) {
            captured.removeAll()
            recorder.beginRecording(
                id: id,
                anchorButtonFrameInWindow: { nil },
                validateCapture: { verdicts[$0] ?? .accept },
                onCapture: { captured.append($0) }
            )
        }
        func press(_ keyCode: Int, _ flags: NSEvent.ModifierFlags, isARepeat: Bool = false) {
            guard let event = makeRecorderKeyEvent(.keyDown, UInt16(keyCode), flags, isARepeat) else {
                fail("Could not synthesize keyDown \(keyCode)")
                return
            }
            expect(recorder.handleKeyEvent(event), "keyDown \(keyCode) must be swallowed while recording")
        }
        func hold(_ flags: NSEvent.ModifierFlags) {
            guard let event = makeRecorderKeyEvent(.flagsChanged, UInt16(kVK_Command), flags, false) else {
                fail("Could not synthesize flagsChanged")
                return
            }
            expect(!recorder.handleKeyEvent(event), "flagsChanged must pass through")
        }

        // 1. First press asks, holding the key or re-holding its modifiers keeps asking, the second press saves.
        begin("selftest.confirm-same")
        let baselineRejections = recorder.rejectionCount
        press(kVK_ANSI_V, hyperMods)
        expectEqual(recorder.activeRecorderID, "selftest.confirm-same", "First press of a taken combo must keep recording")
        expect(captured.isEmpty, "First press of a taken combo must not save")
        expectEqual(recorder.rejectionKind, .needsConfirmation, "First press must ask for confirmation")
        expectEqual(recorder.bareKeyHint, "Used by Clipboard History. Press again to move it here", "Prompt must name the owner")
        expectEqual(recorder.rejectedTokens, ["⌃", "⌥", "⌘", "V"], "Prompt must show the taken combo")
        expectEqual(recorder.pendingConfirmation, taken, "Taken combo must wait for its second press")
        expectEqual(recorder.rejectionCount, baselineRejections + 1, "First press must shake")

        press(kVK_ANSI_V, hyperMods, isARepeat: true)
        expect(captured.isEmpty, "Holding the key (auto-repeat) must not confirm")
        expectEqual(recorder.pendingConfirmation, taken, "Auto-repeat must keep the pending combo")

        hold([])
        hold([.control])
        hold(hyperMods)
        expectEqual(recorder.pendingConfirmation, taken, "Re-holding the combo's modifiers must keep the prompt")
        expectEqual(recorder.rejectionKind, .needsConfirmation, "Re-holding the combo's modifiers must keep the prompt kind")

        press(kVK_ANSI_V, hyperMods)
        expectEqual(captured, [taken], "Second press of the same combo must save it")
        expect(recorder.activeRecorderID == nil, "Confirming must stop recording")
        expect(recorder.pendingConfirmation == nil, "Stopping must clear the pending combo")

        // 2. A modifier outside the combo drops the prompt, so the next press asks again.
        begin("selftest.confirm-reset")
        press(kVK_ANSI_V, hyperMods)
        hold([.control, .option, .shift, .command])
        expect(recorder.pendingConfirmation == nil, "A new modifier outside the combo must drop the prompt")
        expect(recorder.bareKeyHint == nil, "A new modifier outside the combo must clear the message")
        press(kVK_ANSI_V, hyperMods)
        expect(captured.isEmpty, "After the prompt was dropped, the next press must ask again")
        expectEqual(recorder.pendingConfirmation, taken, "The re-asked combo must wait again")
        press(kVK_Escape, [])
        expect(captured.isEmpty, "Esc during a prompt must not save")
        expect(recorder.activeRecorderID == nil, "Esc during a prompt must stop recording")

        // 3. A different taken combo replaces the pending one.
        begin("selftest.confirm-switch")
        press(kVK_ANSI_V, hyperMods)
        press(kVK_ANSI_K, hyperMods)
        expectEqual(recorder.pendingConfirmation, otherTaken, "A different taken combo must replace the pending one")
        expectEqual(
            recorder.bareKeyHint,
            "Used by macOS (Spotlight Search). Press again to use it anyway",
            "A macOS conflict must offer to use it anyway"
        )
        press(kVK_ANSI_V, hyperMods)
        expect(captured.isEmpty, "Going back to the first combo must ask again")
        press(kVK_ANSI_V, hyperMods)
        expectEqual(captured, [taken], "Then its second press must save it")

        // 4. A free combo still saves on the first press.
        begin("selftest.confirm-free")
        press(kVK_ANSI_J, hyperMods)
        expectEqual(captured, [ShortcutSpec(key: "j", modifiers: [.control, .option, .command])], "A free combo must save at once")
    }

    /// The gate's decisions against a real config, and moving a binding.
    static func testShortcutConflictGateVerdicts() {
        let manager = HotKeyManager.shared
        let freeSpec = ShortcutSpec(key: "f19", modifiers: [.control, .option, .shift])
        let takenSpec = ShortcutSpec(key: "f17", modifiers: [.control, .option, .shift])
        let optTab = ShortcutSpec(key: "tab", modifiers: [.option])

        var cfg = ToolboxConfig()
        cfg.clipboard.enabled = true
        cfg.clipboard.shortcut = takenSpec
        cfg.windowSwitcher.enabled = true
        cfg.windowSwitcher.triggerModifier = .option
        cfg.windowSwitcher.triggerKey = "tab"

        func verdict(_ spec: ShortcutSpec, _ sourceID: String?, _ config: ToolboxConfig) -> ShortcutCaptureVerdict {
            ShortcutConflictGate.verdict(for: spec, sourceID: sourceID, config: config, hotKeyManager: manager)
        }

        expectEqual(verdict(freeSpec, "keep_awake", cfg), .accept, "A free combo must be accepted")
        expectEqual(
            verdict(takenSpec, "keep_awake", cfg),
            .confirm(owner: "Clipboard History", movesBinding: true),
            "Another Toolbox shortcut's combo must ask to move it"
        )
        expectEqual(
            verdict(takenSpec, nil, cfg),
            .confirm(owner: "Clipboard History", movesBinding: false),
            "An unsaved binding (no sourceID) has nowhere to move it"
        )
        expectEqual(verdict(takenSpec, "clipboard", cfg), .accept, "A shortcut must not conflict with itself")

        if case .blocked(let message) = verdict(optTab, "keep_awake", cfg) {
            expect(message.contains("Window Switcher"), "The Window Switcher trigger must name Window Switcher (got \(message))")
        } else {
            fail("The Window Switcher trigger must be refused outright")
        }
        var clipboardOnTrigger = cfg
        clipboardOnTrigger.clipboard.shortcut = optTab
        let sharedTrigger = verdict(optTab, "keep_awake", clipboardOnTrigger)
        expect(
            !sharedTrigger.needsConfirmation && sharedTrigger.prompt(for: .keyPress)?.contains("Window Switcher") == true,
            "A feature-owned combo must stay refused even when another shortcut also uses it (got \(sharedTrigger))"
        )

        let hideApp = verdict(ShortcutSpec(key: "h", modifiers: [.command]), "keep_awake", cfg)
        if case .confirm(_, let movesBinding) = hideApp {
            expect(!movesBinding, "A macOS or menu conflict must not move anything")
            expect(hideApp.prompt(for: .keyPress)?.hasSuffix("Press again to use it anyway") == true, "macOS conflict prompt wording")
        } else {
            fail("⌘H must ask for confirmation (got \(hideApp))")
        }

        // Registration errors belong to the current binding: a new combo must not be refused for them.
        let regErrorKey = "selftest.gate-registration-error"
        manager.register(name: regErrorKey, shortcut: ShortcutSpec(key: "notakey", modifiers: [.command]), handler: {})
        expect(manager.registrationErrors[regErrorKey] != nil, "Test setup: expected a registration error")
        expectEqual(verdict(freeSpec, regErrorKey, cfg), .accept, "A registration error must not refuse a new combo")
        manager.unregister(name: regErrorKey)

        var moved = cfg
        expect(
            ShortcutConflictGate.clearMovedBindings(for: takenSpec, sourceID: "keep_awake", in: &moved),
            "A confirmed move must report a change"
        )
        expect(moved.clipboard.shortcut.isEmpty, "A confirmed move must clear the other shortcut")

        var unsaved = cfg
        expect(
            !ShortcutConflictGate.clearMovedBindings(for: takenSpec, sourceID: nil, in: &unsaved),
            "An unsaved binding must not clear anything"
        )
        expectEqual(unsaved.clipboard.shortcut, takenSpec, "An unsaved binding must leave the other shortcut alone")

        var untouched = cfg
        expect(
            !ShortcutConflictGate.clearMovedBindings(for: freeSpec, sourceID: "keep_awake", in: &untouched),
            "A free combo must not report a change"
        )
    }

    /// Pick grid keys, chord cards, the chord switch and Reset: the first click on a taken combo asks.
    static func testShortcutClickConfirmationNeedsSecondClick() {
        let confirmation = ShortcutClickConfirmation()
        let taken = ShortcutSpec(key: "v", modifiers: [.control, .option, .command])
        let other = ShortcutSpec(key: "k", modifiers: [.control, .option, .command])
        let takenVerdict = ShortcutCaptureVerdict.confirm(owner: "Clipboard History", movesBinding: true)
        let otherVerdict = ShortcutCaptureVerdict.confirm(owner: "Screen OCR", movesBinding: true)
        let refused = ShortcutCaptureVerdict.blocked(message: "Used by Window Switcher to open the switcher.")

        expect(!confirmation.attempt(taken, verdict: takenVerdict), "First click on a taken combo must not save")
        expectEqual(confirmation.pending, taken, "First click must remember the combo")
        expectEqual(confirmation.message, "Used by Clipboard History. Click again to move it here", "Click prompt wording")

        expect(!confirmation.attempt(other, verdict: otherVerdict), "A different taken combo must ask again")
        expectEqual(confirmation.pending, other, "The newer combo must replace the pending one")
        expect(!confirmation.attempt(taken, verdict: takenVerdict), "Going back to the first combo must ask again")
        expect(confirmation.attempt(taken, verdict: takenVerdict), "Second click on the same combo must save")
        expect(confirmation.pending == nil && confirmation.message == nil, "Saving must clear the prompt")

        let refusals = confirmation.refusalCount
        expect(!confirmation.attempt(taken, verdict: refused), "A refused combo must not save")
        expect(confirmation.pending == nil, "A refused combo must not wait for a second click")
        expect(!confirmation.attempt(taken, verdict: refused), "A refused combo must stay refused on the second click")
        expectEqual(confirmation.refusalCount, refusals + 2, "Each refused click must shake")

        expect(confirmation.attempt(other, verdict: .accept), "A free combo must save on the first click")
        expect(confirmation.message == nil, "A free combo must clear the prompt")
    }

    /// Nothing outside an unsaved item changes before it is saved: a new Custom Command (no
    /// sourceID) or a Window Snapper profile draft never clears another shortcut or offers Assign Here.
    static func testUnsavedShortcutsNeverClearOthers() {
        let manager = HotKeyManager.shared
        let takenSpec = ShortcutSpec(key: "f17", modifiers: [.control, .option, .shift])
        var cfg = ToolboxConfig()
        cfg.clipboard.enabled = true
        cfg.clipboard.shortcut = takenSpec
        let profileID = "window_snapper.profile.selftest-draft"

        expect(ShortcutConflictGate.canMoveBinding(sourceID: "keep_awake", editsDraft: false), "A live binding may move a combo")
        expect(!ShortcutConflictGate.canMoveBinding(sourceID: nil, editsDraft: false), "A new item with no sourceID must not move a combo")
        expect(!ShortcutConflictGate.canMoveBinding(sourceID: profileID, editsDraft: true), "A draft must not move a combo")

        expectEqual(
            ShortcutConflictGate.verdict(
                for: takenSpec,
                sourceID: profileID,
                editsDraft: true,
                config: cfg,
                hotKeyManager: manager
            ),
            .confirm(owner: "Clipboard History", movesBinding: false),
            "A draft must offer to use a taken combo, not move it"
        )

        var draftCfg = cfg
        expect(
            !ShortcutConflictGate.clearMovedBindings(for: takenSpec, sourceID: profileID, editsDraft: true, in: &draftCfg),
            "Confirming in a draft must not clear anything"
        )
        expectEqual(draftCfg.clipboard.shortcut, takenSpec, "Confirming in a draft must leave the other shortcut alone")

        let inApp = ShortcutConflictResolver.Issue.inApp("Conflicts with Clipboard History (⌃ ⌥ ⇧ F17).")
        func offers(_ sourceID: String?, draft: Bool, allows: Bool = true) -> Bool {
            ShortcutConflictStatusView.offersAssignHere(
                for: inApp,
                allowsAssignHere: allows,
                sourceID: sourceID,
                editsDraft: draft
            )
        }
        expect(offers("keep_awake", draft: false), "A live binding must offer Assign Here")
        expect(!offers(nil, draft: false), "The Add Command draft (no sourceID) must not offer Assign Here")
        expect(!offers(profileID, draft: true), "A profile draft must not offer Assign Here")
        expect(!offers("keep_awake", draft: false, allows: false), "allowsAssignHere: false must hide Assign Here")
        expect(
            !ShortcutConflictStatusView.offersAssignHere(
                for: .systemOrMenu("Reserved by macOS (Hide Active Application)."),
                allowsAssignHere: true,
                sourceID: "keep_awake",
                editsDraft: false
            ),
            "A macOS conflict has no Toolbox shortcut to take it from"
        )
    }
}
