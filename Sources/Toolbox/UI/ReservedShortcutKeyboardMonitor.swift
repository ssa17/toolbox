import AppKit
import Carbon
import Foundation
import IOKit.hid

/// Watches raw keyboard HID input reports while a shortcut recorder is listening.
/// macOS/Universal Control consumes reserved combos such as ⌃⌥⌘⌫ before they reach
/// CGEvent taps, Carbon hotkeys, or keyboard state queries, so the recorder needs the
/// device-level key value to notice the press.
@MainActor
final class ReservedShortcutKeyboardMonitor {
    static let shared = ReservedShortcutKeyboardMonitor()

    private var manager: IOHIDManager?
    private var onBackspaceDown: (@MainActor () -> Void)?
    private var downElements: Set<UInt> = []

    func start(onBackspaceDown: @escaping @MainActor () -> Void) {
        stop()
        // Opening a keyboard IOHIDManager without Input Monitoring can make macOS show its
        // "receive keystrokes" prompt. Only Hyper Key asks for that grant, so without it the
        // recorder simply skips this check instead of prompting mid-recording.
        guard PermissionsManager.checkInputMonitoringGranted() else { return }
        self.onBackspaceDown = onBackspaceDown

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(
            manager,
            { context, result, _, value in
                guard result == kIOReturnSuccess, let context else { return }
                let element = IOHIDValueGetElement(value)
                guard IOHIDElementGetUsagePage(element) == UInt32(kHIDPage_KeyboardOrKeypad),
                      IOHIDElementGetUsage(element) == UInt32(kHIDUsage_KeyboardDeleteOrBackspace) else {
                    return
                }
                let isDown = IOHIDValueGetIntegerValue(value) != 0
                let elementPointer = UInt(bitPattern: Unmanaged.passUnretained(element).toOpaque())
                let monitor = Unmanaged<ReservedShortcutKeyboardMonitor>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated {
                    monitor.handleBackspace(elementPointer: elementPointer, isDown: isDown)
                }
            },
            context
        )
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let status = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard status == kIOReturnSuccess else {
            NSLog("Toolbox: Reserved shortcut keyboard monitor could not open (IOReturn \(status))")
            IOHIDManagerRegisterInputValueCallback(manager, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            self.onBackspaceDown = nil
            return
        }
        self.manager = manager
    }

    func stop() {
        guard let manager else { return }
        IOHIDManagerRegisterInputValueCallback(manager, nil, nil)
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = nil
        onBackspaceDown = nil
        downElements.removeAll()
    }

    private func handleBackspace(elementPointer: UInt, isDown: Bool) {
        if isDown {
            let isNewPress = downElements.insert(elementPointer).inserted
            guard isNewPress else { return }
            onBackspaceDown?()
        } else {
            downElements.remove(elementPointer)
        }
    }
}
