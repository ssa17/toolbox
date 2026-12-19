import AppKit
import Carbon
import Foundation
import os

/// Read-only snapshot of an active registration inside `HotKeyManager`.
struct RegisteredHotKeySnapshot: Identifiable, Sendable {
    let id: UInt32
    let name: String
    let shortcut: ShortcutSpec
    let isArmed: Bool
}

/// Thread-safe snapshot of a registered hotkey used by background event taps for direct dispatch.
struct ActiveHotKeyBinding: Equatable, Sendable {
    let name: String
    let shortcut: ShortcutSpec
    let keyCode: UInt32
    let modifiers: [KeyModifier]
    let isArmed: Bool
}

/// Centralized Carbon global hotkey manager supporting multiple named bindings across modules.
@MainActor
final class HotKeyManager: ObservableObject {
    static let shared = HotKeyManager()

    private struct Registration {
        let name: String
        let shortcut: ShortcutSpec
        var hotKeyRef: EventHotKeyRef?
        /// Keypad counterpart of a digit shortcut, armed alongside `hotKeyRef` so the numpad
        /// triggers the same binding. Nil for non-digit shortcuts.
        var altHotKeyRef: EventHotKeyRef? = nil
        let handler: @MainActor () -> Void
    }

    @Published private(set) var registrationErrors: [String: String] = [:]
    @Published private(set) var isSuspendedForRecording: Bool = false

    nonisolated private static let sharedActiveBindingsLock = OSAllocatedUnfairLock<[ActiveHotKeyBinding]>(initialState: [])
    nonisolated private static let sharedRecordingSuspendedLock = OSAllocatedUnfairLock<Bool>(initialState: false)

    private struct SymbolicHotKeyPair: Hashable {
        let keyCode: UInt32
        let modifiers: UInt
    }

    private struct SymbolicCarbonPair: Hashable {
        let keyCode: UInt32
        let modifiers: UInt32
    }

    private var nextID: UInt32 = 1
    private var registrationsByName: [String: UInt32] = [:]
    private var registrationsByID: [UInt32: Registration] = [:]
    private var eventHandlerRef: EventHandlerRef?
    /// Enabled entries from `com.apple.symbolichotkeys`, keyed by combo, valued by symbolic hotkey ID.
    private var cachedUserSymbolicHotKeys: [SymbolicHotKeyPair: Int] = [:]
    private var cachedUserSymbolicHotKeysAt: Date = .distantPast
    private var cachedSystemSymbolicHotKeys: Set<SymbolicCarbonPair> = []
    private var cachedSystemSymbolicHotKeysAt: Date = .distantPast
    private var activeObserver: NSObjectProtocol?
    private var systemHotKeyModeToken: UnsafeMutableRawPointer?

    private static let symbolicCacheTTL: TimeInterval = 2.0

    private init() {
        installHandlerIfNeeded()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.invalidateSymbolicHotKeyCache()
            }
        }
    }

    func invalidateSymbolicHotKeyCache() {
        cachedUserSymbolicHotKeysAt = .distantPast
        cachedSystemSymbolicHotKeysAt = .distantPast
    }

    @discardableResult
    func register(name: String, shortcut: ShortcutSpec, handler: @escaping @MainActor () -> Void) -> Bool {
        unregister(name: name)

        if shortcut.isEmpty {
            return true
        }

        guard let keyCode = shortcut.carbonKeyCode else {
            let msg = "Unknown key '\(shortcut.key)'"
            registrationErrors[name] = msg
            NSLog("Toolbox: \(msg) for shortcut '\(name)'")
            return false
        }

        installHandlerIfNeeded()

        let id = nextID
        nextID &+= 1
        if nextID == 0 { nextID = 1 }

        if isSuspendedForRecording {
            registrationErrors.removeValue(forKey: name)
            registrationsByName[name] = id
            registrationsByID[id] = Registration(
                name: name,
                shortcut: shortcut,
                hotKeyRef: nil,
                handler: handler
            )
            syncActiveBindingsSnapshot()
            return true
        }

        guard let ref = armHotKey(id: id, name: name, shortcut: shortcut, keyCode: keyCode) else {
            return false
        }

        // Arm the keypad counterpart of a digit shortcut so the numpad triggers it too,
        // whether the press arrives via Carbon or via the HyperKey tap.
        var altRef: EventHotKeyRef?
        if let altCode = ShortcutSpec.alternateDigitKeyCode(for: keyCode), altCode != keyCode {
            altRef = armAlternateHotKey(id: id, shortcut: shortcut, keyCode: altCode)
        }

        registrationsByName[name] = id
        registrationsByID[id] = Registration(
            name: name,
            shortcut: shortcut,
            hotKeyRef: ref,
            altHotKeyRef: altRef,
            handler: handler
        )
        syncActiveBindingsSnapshot()
        return true
    }

    func unregister(name: String) {
        registrationErrors.removeValue(forKey: name)
        guard let id = registrationsByName.removeValue(forKey: name),
              let reg = registrationsByID.removeValue(forKey: id) else {
            return
        }
        if let ref = reg.hotKeyRef {
            UnregisterEventHotKey(ref)
        }
        if let alt = reg.altHotKeyRef {
            UnregisterEventHotKey(alt)
        }
        syncActiveBindingsSnapshot()
    }

    /// Temporarily disarms active Carbon hotkeys while a shortcut recorder is listening,
    /// then re-arms them when recording finishes so existing bindings can be re-recorded.
    /// Also pauses macOS and other apps' global shortcuts for the same window, so pressing a
    /// taken combo reaches the recorder (which then names its owner) instead of firing it.
    func setSuspendedForRecording(_ suspended: Bool) {
        guard suspended != isSuspendedForRecording else { return }
        isSuspendedForRecording = suspended
        Self.sharedRecordingSuspendedLock.withLock { $0 = suspended }

        if suspended {
            // Requires Accessibility (otherwise a harmless no-op), keeps VoiceOver/Zoom toggles
            // working, and macOS reverts it automatically if Toolbox stops being frontmost.
            systemHotKeyModeToken = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabledExceptUniversalAccess))
            for id in Array(registrationsByID.keys) {
                if let ref = registrationsByID[id]?.hotKeyRef {
                    UnregisterEventHotKey(ref)
                    registrationsByID[id]?.hotKeyRef = nil
                }
                if let alt = registrationsByID[id]?.altHotKeyRef {
                    UnregisterEventHotKey(alt)
                    registrationsByID[id]?.altHotKeyRef = nil
                }
            }
        } else {
            if let token = systemHotKeyModeToken {
                PopSymbolicHotKeyMode(token)
                systemHotKeyModeToken = nil
            }
            // Conflict checks that ran mid-recording must not leave a paused-mode snapshot cached.
            invalidateSymbolicHotKeyCache()
            installHandlerIfNeeded()
            for id in Array(registrationsByID.keys) {
                guard var reg = registrationsByID[id], reg.hotKeyRef == nil else { continue }
                guard let keyCode = reg.shortcut.carbonKeyCode else { continue }
                if let ref = armHotKey(id: id, name: reg.name, shortcut: reg.shortcut, keyCode: keyCode) {
                    reg.hotKeyRef = ref
                }
                if reg.altHotKeyRef == nil,
                   let altCode = ShortcutSpec.alternateDigitKeyCode(for: keyCode), altCode != keyCode {
                    reg.altHotKeyRef = armAlternateHotKey(id: id, shortcut: reg.shortcut, keyCode: altCode)
                }
                registrationsByID[id] = reg
            }
        }
        syncActiveBindingsSnapshot()
    }

    /// True while macOS and other apps' global shortcuts are paused for an active recorder.
    var isSystemHotKeyModePausedForRecording: Bool {
        systemHotKeyModeToken != nil
    }

    nonisolated static func isSuspendedForRecordingSnapshot() -> Bool {
        sharedRecordingSuspendedLock.withLock { $0 }
    }

    private func syncActiveBindingsSnapshot() {
        let bindings: [ActiveHotKeyBinding] = registrationsByID.values.compactMap { reg in
            guard let keyCode = reg.shortcut.carbonKeyCode else { return nil }
            return ActiveHotKeyBinding(
                name: reg.name,
                shortcut: reg.shortcut,
                keyCode: keyCode,
                modifiers: reg.shortcut.modifiers,
                isArmed: reg.hotKeyRef != nil
            )
        }
        .sorted { $0.name < $1.name }

        Self.sharedActiveBindingsLock.withLock { state in
            state = bindings
        }
    }

    nonisolated static func currentActiveBindingsSnapshot() -> [ActiveHotKeyBinding] {
        sharedActiveBindingsLock.withLock { $0 }
    }

    nonisolated func activeBindingsSnapshot() -> [ActiveHotKeyBinding] {
        Self.currentActiveBindingsSnapshot()
    }

    nonisolated func matchingArmedBinding(keyCode: UInt16, modifiers: [KeyModifier]) -> ActiveHotKeyBinding? {
        let targetCode = UInt32(keyCode)
        return Self.sharedActiveBindingsLock.withLock { bindings in
            bindings.first { $0.isArmed && $0.keyCode == targetCode && $0.modifiers == modifiers }
        }
    }

    private func armHotKey(
        id: UInt32,
        name: String,
        shortcut: ShortcutSpec,
        keyCode: UInt32
    ) -> EventHotKeyRef? {
        let hotKeyID = EventHotKeyID(signature: OSType(0x544C4258), id: id) // 'TLBX'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )

        guard status == noErr, let ref else {
            let msg = status == OSStatus(eventHotKeyExistsErr)
                ? "Shortcut \(shortcut.displayString) is already in use by another app or macOS."
                : "Failed to register \(shortcut.displayString) (OSStatus \(status))."
            registrationErrors[name] = msg
            DeveloperEventLog.shared.record(.hotkeys, "Failed registering '\(name)'", detail: msg)
            NSLog("Toolbox: \(msg)")
            return nil
        }

        registrationErrors.removeValue(forKey: name)
        return ref
    }

    /// Best-effort registration of a digit shortcut's keypad counterpart. A conflict here is
    /// not an error: the primary keycode registration still works, so we stay silent on failure.
    private func armAlternateHotKey(id: UInt32, shortcut: ShortcutSpec, keyCode: UInt32) -> EventHotKeyRef? {
        let hotKeyID = EventHotKeyID(signature: OSType(0x544C4258), id: id)
        var ref: EventHotKeyRef?
        guard RegisterEventHotKey(
            keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        ) == noErr else {
            return nil
        }
        return ref
    }

    func unregisterAll(prefix: String) {
        let matching = registrationsByName.keys.filter { $0.hasPrefix(prefix) }
        for name in matching {
            unregister(name: name)
        }
    }

    func isRegistered(name: String) -> Bool {
        registrationsByName[name] != nil
    }

    func registeredShortcut(forName name: String) -> ShortcutSpec? {
        registrationsByName[name].flatMap { registrationsByID[$0]?.shortcut }
    }

    var registeredHotKeys: [RegisteredHotKeySnapshot] {
        registrationsByID
            .map { id, reg in
                RegisteredHotKeySnapshot(
                    id: id,
                    name: reg.name,
                    shortcut: reg.shortcut,
                    isArmed: reg.hotKeyRef != nil
                )
            }
            .sorted { $0.name < $1.name }
    }

    @discardableResult
    func simulateTrigger(name: String) -> Bool {
        guard let id = registrationsByName[name], let reg = registrationsByID[id] else {
            return false
        }
        DeveloperEventLog.shared.record(.hotkeys, "Simulated trigger: \(reg.name)", detail: reg.shortcut.displayString)
        reg.handler()
        return true
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return noErr }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr else { return noErr }

                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                let triggeredID = hotKeyID.id
                Task { @MainActor in
                    manager.dispatch(id: triggeredID)
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }

    private func dispatch(id: UInt32) {
        guard let reg = registrationsByID[id] else { return }
        DeveloperEventLog.shared.record(.hotkeys, "Triggered hotkey: \(reg.name)", detail: reg.shortcut.displayString)
        reg.handler()
    }

    /// Checks whether `shortcut` collides with another active shortcut in `config`.
    /// `excludingSourceID` is `"clipboard"`, `"keep_awake"`, `"scroll_direction"`,
    /// `"dock_minimize"`, or `"custom_command.<id>"`.
    func inAppConflictDescription(
        for shortcut: ShortcutSpec,
        excludingSourceID: String?,
        in config: ToolboxConfig
    ) -> String? {
        ShortcutCatalog.inAppConflictDescription(
            for: shortcut,
            excludingSourceID: excludingSourceID,
            in: config
        )
    }

    /// Unbinds any other active shortcut in `config` that collides with `shortcut`.
    func clearConflictingShortcuts(
        matching shortcut: ShortcutSpec,
        excludingSourceID: String?,
        in config: inout ToolboxConfig
    ) {
        ShortcutCatalog.clearConflictingShortcuts(
            matching: shortcut,
            excludingSourceID: excludingSourceID,
            in: &config
        )
    }

    /// Checks whether `shortcut` collides with a Toolbox main-menu shortcut or an active macOS system shortcut.
    func systemOrMenuConflictDescription(for shortcut: ShortcutSpec) -> String? {
        switch systemOrMenuShortcutOwner(for: shortcut) {
        case .menuItem(let title):
            return "Used by Toolbox menu item “\(title)”."
        case .reservedByMacOS(let description):
            return "Reserved by macOS (\(description))."
        case .macOSShortcut(let name?):
            return "Active macOS system shortcut (\(name))."
        case .macOSShortcut(nil):
            return "Active macOS system shortcut (System Settings → Keyboard Shortcuts)."
        case nil:
            return nil
        }
    }

    /// Short owner label for recorder prompts ("Used by …"), e.g. `macOS (Spotlight Search)`.
    func systemOrMenuConflictOwner(for shortcut: ShortcutSpec) -> String? {
        switch systemOrMenuShortcutOwner(for: shortcut) {
        case .menuItem(let title):
            return "Toolbox menu item “\(title)”"
        case .reservedByMacOS(let description), .macOSShortcut(let description?):
            return "macOS (\(description))"
        case .macOSShortcut(nil):
            return "a macOS shortcut"
        case nil:
            return nil
        }
    }

    private enum SystemOrMenuShortcutOwner {
        case menuItem(String)
        case reservedByMacOS(String)
        case macOSShortcut(String?)
    }

    private func systemOrMenuShortcutOwner(for shortcut: ShortcutSpec) -> SystemOrMenuShortcutOwner? {
        guard !shortcut.isEmpty else { return nil }

        if let menuTitle = matchingMainMenuItemTitle(for: shortcut) {
            return .menuItem(menuTitle)
        }

        if Self.alwaysReservedSystemShortcuts.contains(shortcut),
           let description = Self.wellKnownSystemShortcuts[shortcut] {
            return .reservedByMacOS(description)
        }

        if isEnabledSymbolicHotKey(shortcut) {
            // Prefer the name of the System Settings entry that actually owns the combo (it may have
            // been remapped), then the well-known default for that combo.
            let ownerName = enabledUserSymbolicHotKeyID(for: shortcut).flatMap { Self.symbolicHotKeyNames[$0] }
            return .macOSShortcut(ownerName ?? Self.wellKnownSystemShortcuts[shortcut])
        }

        return nil
    }

    private static let symbolicModifierMask = UInt32(cmdKey | optionKey | shiftKey | controlKey)
    private static let cocoaSymbolicModifierMask: UInt =
        NSEvent.ModifierFlags.command.rawValue
        | NSEvent.ModifierFlags.option.rawValue
        | NSEvent.ModifierFlags.shift.rawValue
        | NSEvent.ModifierFlags.control.rawValue

    static let wellKnownSystemShortcuts: [ShortcutSpec: String] = [
        ShortcutSpec(key: "space", modifiers: [.command]): "Spotlight Search",
        ShortcutSpec(key: "space", modifiers: [.command, .option]): "Finder Search Window",
        ShortcutSpec(key: "space", modifiers: [.control]): "Input Source Switching",
        ShortcutSpec(key: "space", modifiers: [.control, .shift]): "Input Source Switching",
        ShortcutSpec(key: "space", modifiers: [.control, .command]): "Emoji & Symbols Picker",
        ShortcutSpec(key: "3", modifiers: [.command, .shift]): "Save Screen Screenshot",
        ShortcutSpec(key: "4", modifiers: [.command, .shift]): "Save Area Screenshot",
        ShortcutSpec(key: "5", modifiers: [.command, .shift]): "Screenshot & Recording Options",
        ShortcutSpec(key: "up", modifiers: [.control]): "Mission Control",
        ShortcutSpec(key: "down", modifiers: [.control]): "Application Windows",
        ShortcutSpec(key: "left", modifiers: [.control]): "Move Left a Space",
        ShortcutSpec(key: "right", modifiers: [.control]): "Move Right a Space",
        ShortcutSpec(key: "tab", modifiers: [.command]): "macOS App Switcher",
        ShortcutSpec(key: "tab", modifiers: [.command, .shift]): "macOS App Switcher (Reverse)",
        ShortcutSpec(key: "q", modifiers: [.control, .command]): "Lock Screen",
        ShortcutSpec(key: "h", modifiers: [.command]): "Hide Active Application",
        ShortcutSpec(key: "h", modifiers: [.command, .option]): "Hide Other Applications",
        ShortcutSpec(key: "m", modifiers: [.command]): "Minimize Window",
        ShortcutSpec(key: "d", modifiers: [.command, .option]): "Toggle Dock Hiding",
        ShortcutSpec(key: "m", modifiers: [.command, .option]): "Minimize All Windows",
        ShortcutSpec(key: "l", modifiers: [.command, .option]): "Downloads / Format Code",
        ShortcutSpec(key: "p", modifiers: [.command, .option]): "Toggle Path Bar (Finder)",
        ShortcutSpec(key: "b", modifiers: [.command, .option]): "Toggle Bookmarks Bar",
        ShortcutSpec(key: "i", modifiers: [.command, .option]): "Inspector / DevTools",
        ShortcutSpec(key: "c", modifiers: [.command, .option]): "DevTools Console / Copy Path"
    ]

    /// Names for `com.apple.symbolichotkeys` IDs, matching System Settings → Keyboard Shortcuts.
    static let symbolicHotKeyNames: [Int: String] = {
        var names: [Int: String] = [
            7: "Move Focus to the Menu Bar",
            8: "Move Focus to the Dock",
            9: "Move Focus to Active or Next Window",
            10: "Move Focus to Window Toolbar",
            11: "Move Focus to Floating Window",
            12: "Turn Keyboard Access On or Off",
            13: "Change the Way Tab Moves Focus",
            15: "Turn Zoom On or Off",
            17: "Zoom In",
            19: "Zoom Out",
            21: "Invert Colors",
            23: "Turn Image Smoothing On or Off",
            25: "Increase Contrast",
            26: "Decrease Contrast",
            27: "Move Focus to Next Window",
            28: "Save Screen Screenshot",
            29: "Copy Screen Screenshot",
            30: "Save Area Screenshot",
            31: "Copy Area Screenshot",
            32: "Mission Control",
            33: "Application Windows",
            36: "Show Desktop",
            52: "Toggle Dock Hiding",
            57: "Move Focus to Status Menus",
            59: "Turn VoiceOver On or Off",
            60: "Select Previous Input Source",
            61: "Select Next Input Source",
            64: "Spotlight Search",
            65: "Finder Search Window",
            79: "Move Left a Space",
            81: "Move Right a Space",
            98: "Show Help Menu",
            160: "Show Launchpad",
            162: "Show Accessibility Controls",
            163: "Show Notification Center",
            184: "Screenshot & Recording Options"
        ]
        for desktop in 1...9 {
            names[117 + desktop] = "Switch to Desktop \(desktop)"
        }
        return names
    }()

    private static let alwaysReservedSystemShortcuts: Set<ShortcutSpec> = [
        ShortcutSpec(key: "tab", modifiers: [.command]),
        ShortcutSpec(key: "tab", modifiers: [.command, .shift]),
        ShortcutSpec(key: "q", modifiers: [.control, .command]),
        ShortcutSpec(key: "space", modifiers: [.control, .command]),
        ShortcutSpec(key: "h", modifiers: [.command]),
        ShortcutSpec(key: "h", modifiers: [.command, .option]),
        ShortcutSpec(key: "m", modifiers: [.command])
    ]

    private func isEnabledSymbolicHotKey(_ shortcut: ShortcutSpec) -> Bool {
        guard let targetCode = shortcut.carbonKeyCode else { return false }

        // Check user-configured symbolic hotkeys in com.apple.symbolichotkeys first.
        if enabledUserSymbolicHotKeyID(for: shortcut) != nil {
            return true
        }

        // Only consult Apple's full CopySymbolicHotKeys table for known system shortcuts so
        // undocumented/unassigned internal slots (e.g. slot 232 Cmd+Shift+Space) do not cause false warnings.
        guard Self.wellKnownSystemShortcuts[shortcut] != nil else {
            return false
        }

        var rawArray: Unmanaged<CFArray>?
        let now = Date()
        if now.timeIntervalSince(cachedSystemSymbolicHotKeysAt) >= Self.symbolicCacheTTL {
            let status = CopySymbolicHotKeys(&rawArray)
            if status == noErr,
               let hotKeys = rawArray?.takeRetainedValue() as? [[String: Any]] {
                var parsed = Set<SymbolicCarbonPair>()
                for entry in hotKeys {
                    guard let enabled = (entry["kHISymbolicHotKeyEnabled"] as? NSNumber)?.boolValue, enabled,
                          let code = (entry["kHISymbolicHotKeyCode"] as? NSNumber)?.uint32Value,
                          let mods = (entry["kHISymbolicHotKeyModifiers"] as? NSNumber)?.uint32Value else {
                        continue
                    }
                    parsed.insert(SymbolicCarbonPair(keyCode: code, modifiers: mods & Self.symbolicModifierMask))
                }
                cachedSystemSymbolicHotKeys = parsed
            } else {
                cachedSystemSymbolicHotKeys = []
            }
            cachedSystemSymbolicHotKeysAt = now
        }

        let targetMods = shortcut.carbonModifiers & Self.symbolicModifierMask
        return cachedSystemSymbolicHotKeys.contains(SymbolicCarbonPair(keyCode: targetCode, modifiers: targetMods))
    }

    /// The `com.apple.symbolichotkeys` ID of the enabled macOS shortcut bound to `shortcut`
    /// (-1 when the entry's ID isn't numeric), or nil when none is.
    private func enabledUserSymbolicHotKeyID(for shortcut: ShortcutSpec) -> Int? {
        guard let targetCode = shortcut.carbonKeyCode else { return nil }
        let now = Date()
        if now.timeIntervalSince(cachedUserSymbolicHotKeysAt) >= Self.symbolicCacheTTL {
            if let domain = UserDefaults(suiteName: "com.apple.symbolichotkeys"),
               let table = domain.dictionary(forKey: "AppleSymbolicHotKeys") {
                var parsed: [SymbolicHotKeyPair: Int] = [:]
                for (rawID, rawEntry) in table {
                    guard let entry = rawEntry as? [String: Any],
                          let enabled = (entry["enabled"] as? NSNumber)?.boolValue, enabled,
                          let value = entry["value"] as? [String: Any],
                          let params = value["parameters"] as? [NSNumber],
                          params.count >= 3 else {
                        continue
                    }
                    let keyCode = params[1].uint32Value
                    let mods = params[2].uintValue & Self.cocoaSymbolicModifierMask
                    let pair = SymbolicHotKeyPair(keyCode: keyCode, modifiers: mods)
                    let id = Int(rawID) ?? -1
                    // Deterministic owner when two entries share a combo: the lowest known ID.
                    if let existing = parsed[pair], existing >= 0, existing <= id || id < 0 {
                        continue
                    }
                    parsed[pair] = id
                }
                cachedUserSymbolicHotKeys = parsed
            } else {
                cachedUserSymbolicHotKeys = [:]
            }
            cachedUserSymbolicHotKeysAt = now
        }

        var expectedCocoaMods: UInt = 0
        for mod in shortcut.modifiers {
            switch mod {
            case .command: expectedCocoaMods |= NSEvent.ModifierFlags.command.rawValue
            case .option: expectedCocoaMods |= NSEvent.ModifierFlags.option.rawValue
            case .control: expectedCocoaMods |= NSEvent.ModifierFlags.control.rawValue
            case .shift: expectedCocoaMods |= NSEvent.ModifierFlags.shift.rawValue
            }
        }
        return cachedUserSymbolicHotKeys[SymbolicHotKeyPair(keyCode: targetCode, modifiers: expectedCocoaMods)]
    }

    /// The app's main menu is static for the session's lifetime, so cache menu-title lookups
    /// per spec instead of walking the whole menu tree on every conflict check.
    private static var mainMenuTitleCache: [ShortcutSpec: String?] = [:]

    private func matchingMainMenuItemTitle(for shortcut: ShortcutSpec) -> String? {
        if let cached = Self.mainMenuTitleCache[shortcut] {
            return cached
        }
        guard let mainMenu = NSApp.mainMenu else { return nil }
        let targetKey = shortcut.key.lowercased()
        let targetLabel = shortcut.keyDisplayLabel.lowercased()
        let targetMods = Set(shortcut.modifiers)

        func search(menu: NSMenu) -> String? {
            for item in menu.items {
                if !item.keyEquivalent.isEmpty {
                    let rawKey = item.keyEquivalent.lowercased()
                    let needsShiftFromUppercase = item.keyEquivalent != rawKey
                    var itemMods = Set(KeyModifier.from(eventFlags: item.keyEquivalentModifierMask))
                    if needsShiftFromUppercase {
                        itemMods.insert(.shift)
                    }
                    let normalizedItemKey: String = {
                        switch rawKey {
                        case " ": return "space"
                        case "\r": return "return"
                        case "\t": return "tab"
                        case "\u{08}", "\u{7F}": return "delete"
                        default: return rawKey
                        }
                    }()
                    if (normalizedItemKey == targetKey || normalizedItemKey == targetLabel),
                       itemMods == targetMods {
                        return item.title.isEmpty ? "Menu Action" : item.title
                    }
                }
                if let submenu = item.submenu, let match = search(menu: submenu) {
                    return match
                }
            }
            return nil
        }

        let found = search(menu: mainMenu)
        Self.mainMenuTitleCache[shortcut] = found
        return found
    }
}
