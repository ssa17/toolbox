import Foundation
import CoreGraphics

enum CallOverrideScope: String, Codable, CaseIterable, Sendable {
    case everywhere = "everywhere"
    case activeOrRunningBackground = "active_or_running_background"
    case activeCallAppOnly = "active_call_app_only"

    var label: String {
        switch self {
        case .everywhere:
            return "Everywhere (any app + macOS mic)"
        case .activeOrRunningBackground:
            return "Active or background call apps"
        case .activeCallAppOnly:
            return "Active call app only"
        }
    }

    var explanation: String {
        switch self {
        case .everywhere:
            return "Use My Mic Keybind in whichever app you are in: toggles your macOS microphone globally and also relays to any active or running call app."
        case .activeOrRunningBackground:
            return "Intercepts only while an enabled call app is active or running in the background; passes through in other apps when idle."
        case .activeCallAppOnly:
            return "Zero interference: intercepts only when an enabled call app is the active frontmost window."
        }
    }
}

struct CallAppShortcutMapping: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var appName: String
    var bundleIdentifier: String
    var enabled: Bool = true
    var micShortcut: ShortcutSpec = .none
    var videoShortcut: ShortcutSpec = .none
    var requiredWindowTitleSubstring: String? = nil
    var allowBriefFocusRestore: Bool = false

    init(
        id: String = UUID().uuidString,
        appName: String,
        bundleIdentifier: String,
        enabled: Bool = true,
        micShortcut: ShortcutSpec = .none,
        videoShortcut: ShortcutSpec = .none,
        requiredWindowTitleSubstring: String? = nil,
        allowBriefFocusRestore: Bool = false
    ) {
        self.id = id
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.enabled = enabled
        self.micShortcut = micShortcut
        self.videoShortcut = videoShortcut
        self.requiredWindowTitleSubstring = requiredWindowTitleSubstring
        self.allowBriefFocusRestore = allowBriefFocusRestore
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        appName = try c.decodeIfPresent(String.self, forKey: .appName) ?? "Custom App"
        bundleIdentifier = try c.decodeIfPresent(String.self, forKey: .bundleIdentifier) ?? ""
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        micShortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .micShortcut) ?? .none
        videoShortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .videoShortcut) ?? .none
        requiredWindowTitleSubstring = try c.decodeIfPresent(String.self, forKey: .requiredWindowTitleSubstring)
        allowBriefFocusRestore = try c.decodeIfPresent(Bool.self, forKey: .allowBriefFocusRestore) ?? false
    }

    var bundleIdentifiers: [String] {
        bundleIdentifier
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    func matches(bundleID: String?) -> Bool {
        guard let bundleID = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !bundleID.isEmpty else {
            return false
        }
        return bundleIdentifiers.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    static var defaults: [CallAppShortcutMapping] {
        [
            CallAppShortcutMapping(
                id: "teams",
                appName: "Microsoft Teams",
                bundleIdentifier: "com.microsoft.teams2,com.microsoft.teams",
                enabled: true,
                micShortcut: ShortcutSpec(key: "m", modifiers: [.command, .shift]),
                videoShortcut: ShortcutSpec(key: "o", modifiers: [.command, .shift]),
                requiredWindowTitleSubstring: nil,
                allowBriefFocusRestore: true
            ),
            CallAppShortcutMapping(
                id: "zoom",
                appName: "Zoom",
                bundleIdentifier: "us.zoom.xos",
                enabled: true,
                micShortcut: ShortcutSpec(key: "a", modifiers: [.command, .shift]),
                videoShortcut: ShortcutSpec(key: "v", modifiers: [.command, .shift]),
                requiredWindowTitleSubstring: nil,
                allowBriefFocusRestore: true
            ),
            CallAppShortcutMapping(
                id: "slack",
                appName: "Slack",
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                enabled: true,
                micShortcut: ShortcutSpec(key: "space", modifiers: [.command, .shift]),
                videoShortcut: .none,
                requiredWindowTitleSubstring: nil,
                allowBriefFocusRestore: true
            ),
            CallAppShortcutMapping(
                id: "google_meet",
                appName: "Google Meet (Browsers)",
                bundleIdentifier: "com.google.Chrome,company.thebrowser.Browser,com.apple.Safari,com.brave.Browser",
                enabled: true,
                micShortcut: ShortcutSpec(key: "d", modifiers: [.command]),
                videoShortcut: ShortcutSpec(key: "e", modifiers: [.command]),
                requiredWindowTitleSubstring: "Meet",
                allowBriefFocusRestore: true
            ),
            CallAppShortcutMapping(
                id: "discord",
                appName: "Discord",
                bundleIdentifier: "com.hnc.Discord",
                enabled: true,
                micShortcut: ShortcutSpec(key: "m", modifiers: [.command, .shift]),
                videoShortcut: .none,
                requiredWindowTitleSubstring: nil,
                allowBriefFocusRestore: true
            ),
            CallAppShortcutMapping(
                id: "facetime",
                appName: "FaceTime",
                bundleIdentifier: "com.apple.FaceTime",
                enabled: true,
                micShortcut: ShortcutSpec(key: "m", modifiers: [.command, .shift]),
                videoShortcut: .none,
                requiredWindowTitleSubstring: nil,
                allowBriefFocusRestore: true
            )
        ]
    }
}

struct CallControlsConfig: Codable, Equatable, Sendable {
    static let minTypingDelayMs = 150
    static let maxTypingDelayMs = 2000
    static let defaultMicShortcut = ShortcutSpec(key: "space", modifiers: [.control, .option, .command])
    static let defaultVideoShortcut = ShortcutSpec(key: "m", modifiers: [.control, .option, .command])

    var enabled: Bool = false
    var micShortcut: ShortcutSpec = CallControlsConfig.defaultMicShortcut
    var videoShortcut: ShortcutSpec = CallControlsConfig.defaultVideoShortcut
    var osMuteShortcut: ShortcutSpec = .none
    var cycleOutputShortcut: ShortcutSpec = .none
    var overrideScope: CallOverrideScope = .everywhere
    var syncHardwareMuteWithAppMicToggle: Bool = false
    var autoMuteWhileTyping: Bool = false
    var typingUnmuteDelayMs: Int = 450
    var showFloatingMicIndicator: Bool = true
    var showVideoInFloatingIndicator: Bool = true
    var showFloatingPillOnlyDuringCalls: Bool = true
    var showToasts: Bool = true
    var favoriteOutputUIDs: [String] = []
    var favoriteInputUIDs: [String] = []
    var appShortcutMappings: [CallAppShortcutMapping] = CallAppShortcutMapping.defaults
    /// Keeps the system default input off Bluetooth headsets so AirPods stay in high-quality stereo.
    var preventBluetoothMicSwitch: Bool = false
    /// Explicit fallback microphone `deviceUID`; `nil` means `Auto: USB → Built-in`.
    var bluetoothMicLockFallbackUID: String? = nil
    /// Shows a HUD toast each time the guard moves the mic back to the fallback device.
    var showBluetoothMicLockToast: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        micShortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .micShortcut) ?? Self.defaultMicShortcut
        videoShortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .videoShortcut) ?? Self.defaultVideoShortcut
        osMuteShortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .osMuteShortcut) ?? .none
        cycleOutputShortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .cycleOutputShortcut) ?? .none
        overrideScope = try c.decodeIfPresent(CallOverrideScope.self, forKey: .overrideScope) ?? .everywhere
        syncHardwareMuteWithAppMicToggle = try c.decodeIfPresent(Bool.self, forKey: .syncHardwareMuteWithAppMicToggle) ?? false
        autoMuteWhileTyping = try c.decodeIfPresent(Bool.self, forKey: .autoMuteWhileTyping) ?? false
        let decodedDelay = try c.decodeIfPresent(Int.self, forKey: .typingUnmuteDelayMs) ?? 450
        typingUnmuteDelayMs = Self.clampedTypingDelayMs(decodedDelay)
        showFloatingMicIndicator = try c.decodeIfPresent(Bool.self, forKey: .showFloatingMicIndicator) ?? true
        showVideoInFloatingIndicator = try c.decodeIfPresent(Bool.self, forKey: .showVideoInFloatingIndicator) ?? true
        showFloatingPillOnlyDuringCalls = try c.decodeIfPresent(Bool.self, forKey: .showFloatingPillOnlyDuringCalls) ?? true
        showToasts = try c.decodeIfPresent(Bool.self, forKey: .showToasts) ?? true
        favoriteOutputUIDs = try c.decodeIfPresent([String].self, forKey: .favoriteOutputUIDs) ?? []
        favoriteInputUIDs = try c.decodeIfPresent([String].self, forKey: .favoriteInputUIDs) ?? []
        appShortcutMappings = try c.decodeIfPresent([CallAppShortcutMapping].self, forKey: .appShortcutMappings) ?? CallAppShortcutMapping.defaults
        preventBluetoothMicSwitch = try c.decodeIfPresent(Bool.self, forKey: .preventBluetoothMicSwitch) ?? false
        let decodedFallbackUID = try c.decodeIfPresent(String.self, forKey: .bluetoothMicLockFallbackUID)
        bluetoothMicLockFallbackUID = (decodedFallbackUID?.isEmpty == true) ? nil : decodedFallbackUID
        showBluetoothMicLockToast = try c.decodeIfPresent(Bool.self, forKey: .showBluetoothMicLockToast) ?? true
    }

    static func clampedTypingDelayMs(_ ms: Int) -> Int {
        min(max(ms, minTypingDelayMs), maxTypingDelayMs)
    }
}
