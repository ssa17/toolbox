import Foundation

/// Call Controls settings tabs: an overview first, then the shortcuts, the call apps that
/// receive them, and audio (headphones in stereo and the device lists).
enum CallControlsSettingsTab: String, ToolboxSettingsTab {
    case general = "general"
    case shortcuts = "shortcuts"
    case callApps = "call_apps"
    case audio = "audio"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .shortcuts: return "Shortcuts"
        case .callApps: return "Call Apps"
        case .audio: return "Audio"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .shortcuts: return "keyboard"
        case .callApps: return "phone"
        case .audio: return "hifispeaker"
        }
    }

    /// Every Call Controls shortcut lives on the Shortcuts tab; the floating pill card is on
    /// General.
    static func tab(focusing anchor: ModuleFocusAnchor) -> CallControlsSettingsTab? {
        switch anchor {
        case .shortcuts: return .shortcuts
        case .floatingPill: return .general
        }
    }
}

/// Short, page-local names for the shortcut scope (the config's own labels are longer).
extension CallOverrideScope {
    var settingsTitle: String {
        switch self {
        case .everywhere: return "Everywhere"
        case .activeOrRunningBackground: return "Open call apps"
        case .activeCallAppOnly: return "Focused call app"
        }
    }

    var settingsSymbol: String {
        switch self {
        case .everywhere: return "globe"
        case .activeOrRunningBackground: return "macwindow.on.rectangle"
        case .activeCallAppOnly: return "macwindow"
        }
    }

    /// "Works everywhere", for the Shortcuts card footer.
    var settingsWhere: String {
        switch self {
        case .everywhere: return "Works everywhere"
        case .activeOrRunningBackground: return "Works while a call app is open"
        case .activeCallAppOnly: return "Works in the focused call app"
        }
    }

    var settingsCaption: String {
        switch self {
        case .everywhere: return "Mutes the Mac mic in any app and tells call apps too."
        case .activeOrRunningBackground: return "Only while a call app is open. Other apps get the keys."
        case .activeCallAppOnly: return "Only while a call app is in front."
        }
    }
}

/// "Unmute after" chips for mute while typing, plus the Custom field's range.
enum CallControlsTypingDelay {
    static let presetsMs = [250, 450, 700, 1000]
    static let range = CallControlsConfig.minTypingDelayMs...CallControlsConfig.maxTypingDelayMs
    static let customStepMs = 50

    /// "0.25 s", "0.45 s", "1 s", "1.5 s".
    static func label(ms: Int) -> String {
        if ms % 1000 == 0 { return "\(ms / 1000) s" }
        var text = String(format: "%.2f", Double(ms) / 1000)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return "\(text) s"
    }

    /// Writes a delay, clamped to the config's range.
    static func set(_ ms: Int, in config: inout CallControlsConfig) {
        config.typingUnmuteDelayMs = CallControlsConfig.clampedTypingDelayMs(ms)
    }
}

/// What a call shortcut does right now, for the line under it on the Shortcuts tab.
enum CallShortcutReadiness: Equatable {
    case notSet
    case featureOff
    case needsAccessibility
    /// Everywhere scope (mic only): toggles the Mac mic; `alsoApp` is a call app that also
    /// gets the keys, `waitsForCall` when that app only accepts them during a call.
    case everywhere(alsoApp: String?, waitsForCall: Bool)
    /// A call app is ready and gets `sends`.
    case ready(app: String, sends: String)
    /// No call app open yet; `apps` would get the keys.
    case waiting(apps: [String])
    /// The running call app has no camera shortcut.
    case unsupported(app: String)

    var isActive: Bool {
        switch self {
        case .everywhere, .ready: return true
        default: return false
        }
    }
}

/// One-line summaries and config-dependent copy, kept out of the views so self-tests can
/// check them.
@MainActor
enum CallControlsSettingsSummary {
    // MARK: Shortcuts

    /// Footer of the Shortcuts card (the keys show as key caps above it): where they work.
    static func shortcutsCard(_ config: CallControlsConfig) -> String {
        guard !config.micShortcut.isEmpty || !config.videoShortcut.isEmpty else { return "No shortcuts set yet" }
        return config.overrideScope.settingsWhere
    }

    static func readinessText(_ readiness: CallShortcutReadiness) -> String {
        switch readiness {
        case .notSet:
            return "Not set. Record keys to use it."
        case .featureOff:
            return "Turn on Call Controls to use it."
        case .needsAccessibility:
            return "Waiting for Accessibility."
        case .everywhere(let app, let waitsForCall):
            guard let app else { return "Works in any app. Mutes the Mac mic." }
            return waitsForCall
                ? "Works in any app. \(app) joins once a call starts."
                : "Works in any app. Also mutes \(app)."
        case .ready(let app, let sends):
            return "Ready. Sends \(sends) to \(app)."
        case .waiting(let apps):
            guard !apps.isEmpty else { return "No call app has keys for this yet." }
            return "Works in \(apps.joined(separator: ", "))."
        case .unsupported(let app):
            return "\(app) has no camera shortcut."
        }
    }

    /// Shown when the mute shortcut and the Mac-mic-only shortcut use the same keys.
    static func osMuteClash(_ config: CallControlsConfig) -> String? {
        guard !config.micShortcut.isEmpty, config.micShortcut == config.osMuteShortcut else { return nil }
        return "Mute mic and Mac mic only both use \(config.micShortcut.displayString). Clear one."
    }

    // MARK: Call apps

    /// Short app names ("Teams", "Meet") of the enabled apps that have the given key.
    static func enabledAppNames(
        _ mappings: [CallAppShortcutMapping],
        where hasKey: (CallAppShortcutMapping) -> Bool = { _ in true }
    ) -> [String] {
        mappings
            .filter { $0.enabled && hasKey($0) }
            .map { CallControlsModule.shortCallAppName($0.appName) }
    }

    /// Footer of the Call apps card, e.g. "6 on · Teams, Zoom, Slack, Meet +2" (count first,
    /// so a narrow card only trims names).
    static func callAppsCard(_ mappings: [CallAppShortcutMapping]) -> String {
        let names = enabledAppNames(mappings)
        guard !names.isEmpty else {
            return mappings.isEmpty ? "No call apps" : "All \(mappings.count) apps off"
        }
        let shown = names.prefix(4).joined(separator: ", ")
        let extra = names.count > 4 ? " +\(names.count - 4)" : ""
        return "\(names.count) on · \(shown)\(extra)"
    }

    /// Reset Presets is disabled while the list still matches the built-in presets.
    static func presetsAreUnchanged(_ mappings: [CallAppShortcutMapping]) -> Bool {
        mappings == CallAppShortcutMapping.defaults
    }

    static func isBuiltIn(_ mapping: CallAppShortcutMapping) -> Bool {
        CallAppShortcutMapping.defaults.contains { $0.id == mapping.id }
    }

    static let browserSuffix = " (Browsers)"

    static func isBrowserApp(_ mapping: CallAppShortcutMapping) -> Bool {
        mapping.appName.hasSuffix(browserSuffix)
    }

    /// "Google Meet (Browsers)" shows as "Google Meet" with a "Web" tag.
    static func displayName(_ mapping: CallAppShortcutMapping) -> String {
        isBrowserApp(mapping) ? String(mapping.appName.dropLast(browserSuffix.count)) : mapping.appName
    }

    /// Tag under an app's name, e.g. "Mic and camera" or "Web · Mic only".
    static func capability(_ mapping: CallAppShortcutMapping) -> String {
        let text: String
        switch (!mapping.micShortcut.isEmpty, !mapping.videoShortcut.isEmpty) {
        case (true, true): text = "Mic and camera"
        case (true, false): text = "Mic only"
        case (false, true): text = "Camera only"
        case (false, false): text = "No keys yet"
        }
        return isBrowserApp(mapping) ? "Web · \(text)" : text
    }

    /// The window title gate as a short tag, or nil when the app has none.
    static func titleGate(_ mapping: CallAppShortcutMapping) -> String? {
        guard let gate = mapping.requiredWindowTitleSubstring?.trimmingCharacters(in: .whitespacesAndNewlines),
              !gate.isEmpty else { return nil }
        return "Title has \u{201C}\(gate)\u{201D}"
    }

    /// Writes a window title gate; blank text clears it.
    static func setTitleGate(_ text: String, in mapping: inout CallAppShortcutMapping) {
        mapping.requiredWindowTitleSubstring = text.isEmpty ? nil : text
    }

    // MARK: Floating pill and typing

    /// Status of the "Only during calls" quick row.
    static func pillVisibility(_ config: CallControlsConfig, isCallActive: Bool) -> String {
        guard config.showFloatingMicIndicator else { return "Pill is off." }
        guard config.showFloatingPillOnlyDuringCalls else { return "Always on screen." }
        return isCallActive ? "A call is on, so the pill shows." : "Hidden until a call starts."
    }

    /// Status of the "Unmute after" quick row.
    static func typingStatus(_ config: CallControlsConfig) -> String {
        let delay = CallControlsTypingDelay.label(ms: config.typingUnmuteDelayMs)
        return config.autoMuteWhileTyping ? "\(delay) after your last key." : "Off. Would unmute \(delay) after typing."
    }

    /// Fine-tuning summary, e.g. "Camera in pill · Default position · Toasts on".
    static func fineTuning(_ config: CallControlsConfig, hasCustomPillPosition: Bool) -> String {
        let camera = config.showVideoInFloatingIndicator ? "Camera in pill" : "No camera in pill"
        let position = hasCustomPillPosition ? "Moved pill" : "Default position"
        let toasts = config.showToasts ? "Toasts on" : "Toasts off"
        return "\(camera) · \(position) · \(toasts)"
    }

    static func cameraInPillSubtitle(_ mappings: [CallAppShortcutMapping]) -> String {
        let apps = enabledAppNames(mappings) { !$0.videoShortcut.isEmpty }
        guard !apps.isEmpty else { return "Shows camera status. No app can toggle it yet." }
        return "Click it to switch the camera in \(apps.joined(separator: ", "))."
    }

    static func pillPositionSubtitle(hasCustomPosition: Bool) -> String {
        hasCustomPosition ? "Moved from the top-right corner." : "In the top-right corner."
    }

    // MARK: Headphones in stereo

    /// Footer of the Headphones card, e.g. "On · Mic: Auto".
    static func headphonesCard(_ config: CallControlsConfig, fallbackName: String?) -> String {
        guard config.preventBluetoothMicSwitch else { return "Off · A headset mic lowers sound quality" }
        return "On · Mic: \(fallbackName ?? "Auto")"
    }

    /// Title of the "Use instead" dropdown for a saved fallback UID.
    static func fallbackTitle(
        uid: String?,
        available: [AudioDeviceInfo],
        disconnectedUID: String?
    ) -> String {
        guard let uid else { return autoFallbackTitle }
        if uid == disconnectedUID { return disconnectedFallbackTitle }
        return available.first { $0.uid == uid }?.name ?? autoFallbackTitle
    }

    static let autoFallbackTitle = "Auto"
    static let disconnectedFallbackTitle = "Unplugged mic (using Auto)"
    static let disconnectedWarning = "Your chosen mic is unplugged. Auto is used for now."

    /// Names the apps holding the headset mic, e.g. "Teams and Zoom".
    static func pinnedApps(_ apps: [String]) -> String {
        guard apps.count > 1 else { return apps.first ?? "" }
        return apps.dropLast().joined(separator: ", ") + " and " + (apps.last ?? "")
    }

    static func pinnedWarningTitle(_ apps: [String]) -> String {
        "\(pinnedApps(apps)) \(apps.count == 1 ? "is" : "are") using the headset mic"
    }

    static func pinnedWarningDetail(_ apps: [String]) -> String {
        "Set \(pinnedApps(apps))'s microphone to \u{201C}Same as System\u{201D} to get stereo back."
    }

    // MARK: Live status

    static func micStatus(isMuted: Bool, isTypingMuted: Bool, hasInput: Bool) -> String {
        guard hasInput else { return "No mic" }
        if isTypingMuted { return "Muted while typing" }
        return isMuted ? "Mic muted" : "Mic live"
    }

    static func cameraStatus(hasCamera: Bool, isActive: Bool) -> String {
        guard hasCamera else { return "No camera" }
        return isActive ? "Camera on" : "Camera off"
    }

    static func lastAction(_ label: String?) -> String? {
        label.map { "Last: \($0)" }
    }
}

/// Fixed page copy, checked by the layout self-test for length, sentence case and em dashes.
@MainActor
enum CallControlsSettingsCopy {
    static let fineTuningTitle = "Fine-tuning"

    // General
    static let nowTitle = "Now"
    static let featuresTitle = "Features"
    static let shortcutsCardTitle = "Shortcuts"
    static let shortcutsCardDetail = "One mute and camera shortcut for every call app."
    static let muteKeysLabel = "Mute"
    static let callAppsCardTitle = "Call apps"
    static let callAppsCardDetail = "Which apps get your mute and camera keys."
    static let pillTitle = "Floating pill"
    static let pillDetail = "A small mic and camera badge you can drag."
    static let pillOnlyDuringCallsTitle = "Only during calls"
    static let typingTitle = "Mute while typing"
    static let typingDetail = "Mutes the Mac mic as you type. Manual mute wins."
    static let typingDelayTitle = "Unmute after"
    static let headphonesTitle = "Headphones in stereo"
    static let headphonesDetail = "Uses your Mac's mic instead of the headset mic."
    static let cameraInPillTitle = "Show camera in the pill"
    static let pillPositionTitle = "Pill position"
    static let toastsTitle = "Show toasts"
    static let toastsSubtitle = "A short note when you mute or switch devices."

    // Shortcuts
    static let yourShortcutsTitle = "Your shortcuts"
    static let muteTitle = "Mute mic"
    static let cameraTitle = "Camera on/off"
    static let macMicOnlyTitle = "Mac mic only"
    static let macMicOnlySubtitle = "Leaves call apps alone. No Accessibility needed."
    static let nextOutputTitle = "Next favorite output"
    static let nextOutputSubtitle = "Switches between starred outputs on the Audio tab."
    static let whereTitle = "Where they work"
    static let syncTitle = "Also mute the Mac mic"
    static let syncSubtitle = "May trigger Slack or Teams warnings."

    // Call apps
    static let callAppsTitle = "Call apps"
    static let callAppsSubtitle = "Your keys are sent as each app's own shortcut."
    static let micKeyLabel = "Mic"
    static let cameraKeyLabel = "Camera"
    static let titleGateTitle = "Window title has"
    static let titleGateSubtitle = "Only send keys when the window title matches."
    static let focusRestoreTitle = "Brief focus switch"
    static let focusRestoreSubtitle = "Helps Electron and browser apps catch the keys."
    static let addTitle = "Add a call app"
    static let addNeedsAccessibility = "Reading an app's menus needs Accessibility."
    static let addPickHint = "Pick a menu item or record keys."
    static let addNeedsKeysHint = "Pick or record a mic or camera key to add it."
    static let addDuplicate = "That app is already in the list."

    // Audio
    static let headphonesOffTitle = "Headphones in stereo is off"
    static let headphonesOffDetail = "A Bluetooth headset mic lowers sound quality."
    static let useInsteadTitle = "Use instead"
    static let useInsteadSubtitle = "Auto prefers a USB mic, then the built-in mic."
    static let headsetToastTitle = "Show a toast when the mic switches"
    static let headsetToastSubtitle = "So a change in sound never feels random."
    static let whyTitle = "Why?"
    static let whySummary = "Bluetooth can't do stereo and a mic at once."
    static let whyBody = "A Bluetooth headset runs one audio mode at a time: rich stereo, or two-way call audio. Opening the headset mic forces call audio, so music turns mono and thin and you hear yourself. Keeping the headset mic closed keeps stereo."
    static let whyApps = "Zoom, Teams, Slack and Meet can open the headset mic themselves. Set their microphone to \u{201C}Same as System\u{201D} so this works. On a Mac with no other mic, Toolbox leaves the headset mic alone so you always have one."
    static let outputsTitle = "Outputs"
    static let outputsSubtitle = "Click to make default. Star outputs to cycle them."
    static let inputsTitle = "Inputs"
    static let inputsSubtitle = "Click to make default."

    /// Every subtitle-like string, for the word-count check.
    static var subtitles: [String] {
        [
            shortcutsCardDetail, callAppsCardDetail, pillDetail, typingDetail, headphonesDetail,
            toastsSubtitle, macMicOnlySubtitle, nextOutputSubtitle, syncSubtitle, callAppsSubtitle,
            titleGateSubtitle, focusRestoreSubtitle, headphonesOffDetail, useInsteadSubtitle,
            headsetToastSubtitle, whySummary, outputsSubtitle, inputsSubtitle
        ]
        + CallOverrideScope.allCases.map(\.settingsCaption)
    }

    /// Every title, for the sentence-case and em dash checks.
    static var titles: [String] {
        [
            fineTuningTitle, nowTitle, featuresTitle, shortcutsCardTitle, callAppsCardTitle, pillTitle,
            pillOnlyDuringCallsTitle, typingTitle, typingDelayTitle, headphonesTitle, cameraInPillTitle,
            pillPositionTitle, toastsTitle, yourShortcutsTitle, muteTitle, cameraTitle, macMicOnlyTitle,
            nextOutputTitle, whereTitle, syncTitle, callAppsTitle, titleGateTitle, focusRestoreTitle,
            addTitle, headphonesOffTitle, useInsteadTitle, headsetToastTitle, whyTitle, outputsTitle,
            inputsTitle
        ]
        + CallOverrideScope.allCases.map(\.settingsTitle)
    }

    /// Longer notes and hints, for the em dash check.
    static var notes: [String] {
        [
            addNeedsAccessibility, addPickHint, addNeedsKeysHint, addDuplicate, whyBody, whyApps,
            CallControlsSettingsSummary.disconnectedWarning
        ]
    }
}
