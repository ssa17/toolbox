import AppKit
import ApplicationServices
import CoreAudio
import SwiftUI

/// In-memory call & hardware state override used by Developer Tools to test Call Controls
/// behavior and floating pill UI without modifying config or OS audio hardware.
struct CallSimulationState: Equatable, Sendable {
    enum Preset: String, CaseIterable, Identifiable, Sendable {
        case zoomCall
        case faceTimeCall
        case slackHuddle
        case teamsBackground
        case googleMeetTab
        case discordCall
        case noCallApp
        case typingAutoMuted

        var id: String { rawValue }

        var label: String {
            switch self {
            case .zoomCall: return "Zoom Call"
            case .faceTimeCall: return "FaceTime Call"
            case .slackHuddle: return "Slack Huddle"
            case .teamsBackground: return "Teams (Bg)"
            case .googleMeetTab: return "Google Meet"
            case .discordCall: return "Discord Call"
            case .noCallApp: return "No Call App"
            case .typingAutoMuted: return "Typing Mute"
            }
        }
    }

    enum AppPlacement: String, CaseIterable, Identifiable, Sendable {
        case frontmost
        case background

        var id: String { rawValue }

        var label: String {
            switch self {
            case .frontmost: return "Frontmost App"
            case .background: return "Running in Background"
            }
        }
    }

    enum DeviceProfile: String, CaseIterable, Identifiable, Sendable {
        case macBookPro
        case airPods
        case noHardware

        var id: String { rawValue }

        var label: String {
            switch self {
            case .macBookPro: return "MacBook Pro"
            case .airPods: return "AirPods"
            case .noHardware: return "No Mic / No Cam"
            }
        }
    }

    enum PillVisibilityMode: String, CaseIterable, Identifiable, Sendable {
        case forceShow
        case autoDuringCall
        case forceHide

        var id: String { rawValue }

        var label: String {
            switch self {
            case .forceShow: return "Show"
            case .autoDuringCall: return "Auto (Call)"
            case .forceHide: return "Hide"
            }
        }
    }

    var targetAppID: String = "zoom" // "none" or a CallAppShortcutMapping.id
    var appPlacement: AppPlacement = .frontmost
    var customWindowTitle: String = "Zoom Meeting"
    var isMicStreamActive: Bool = true
    var isMuted: Bool = false
    var isTypingMuted: Bool = false
    var isCameraActive: Bool = true
    var hasInputDevice: Bool = true
    var hasCameraDevice: Bool = true
    var inputDeviceName: String = "MacBook Pro Microphone"
    var cameraDeviceName: String = "FaceTime HD"
    var pillVisibilityMode: PillVisibilityMode = .forceShow
    var simulateAccessibilityGranted: Bool = true
    var simulatedScopeOverride: CallOverrideScope? = nil

    var deviceProfile: DeviceProfile {
        get {
            if !hasInputDevice && !hasCameraDevice { return .noHardware }
            if inputDeviceName == "AirPods" { return .airPods }
            return .macBookPro
        }
        set {
            switch newValue {
            case .macBookPro:
                hasInputDevice = true
                hasCameraDevice = true
                inputDeviceName = "MacBook Pro Microphone"
                cameraDeviceName = "FaceTime HD"
            case .airPods:
                hasInputDevice = true
                hasCameraDevice = true
                inputDeviceName = "AirPods"
                cameraDeviceName = "FaceTime HD"
            case .noHardware:
                hasInputDevice = false
                hasCameraDevice = false
                isMicStreamActive = false
                isCameraActive = false
                isTypingMuted = false
                inputDeviceName = "No Microphone"
                cameraDeviceName = "No Camera"
            }
        }
    }

    static func preset(_ preset: Preset) -> CallSimulationState {
        switch preset {
        case .zoomCall:
            return CallSimulationState(
                targetAppID: "zoom",
                appPlacement: .frontmost,
                customWindowTitle: "Zoom Meeting",
                isMicStreamActive: true,
                isMuted: false,
                isTypingMuted: false,
                isCameraActive: true
            )
        case .faceTimeCall:
            return CallSimulationState(
                targetAppID: "facetime",
                appPlacement: .frontmost,
                customWindowTitle: "FaceTime",
                isMicStreamActive: true,
                isMuted: false,
                isTypingMuted: false,
                isCameraActive: true
            )
        case .slackHuddle:
            return CallSimulationState(
                targetAppID: "slack",
                appPlacement: .frontmost,
                customWindowTitle: "Slack Huddle",
                isMicStreamActive: true,
                isMuted: false,
                isTypingMuted: false,
                isCameraActive: false
            )
        case .teamsBackground:
            return CallSimulationState(
                targetAppID: "teams",
                appPlacement: .background,
                customWindowTitle: "Microsoft Teams Meeting",
                isMicStreamActive: true,
                isMuted: false,
                isTypingMuted: false,
                isCameraActive: true
            )
        case .googleMeetTab:
            return CallSimulationState(
                targetAppID: "google_meet",
                appPlacement: .frontmost,
                customWindowTitle: "Meet - Daily Standup",
                isMicStreamActive: true,
                isMuted: false,
                isTypingMuted: false,
                isCameraActive: true
            )
        case .discordCall:
            return CallSimulationState(
                targetAppID: "discord",
                appPlacement: .frontmost,
                customWindowTitle: "Discord Voice",
                isMicStreamActive: true,
                isMuted: false,
                isTypingMuted: false,
                isCameraActive: false
            )
        case .noCallApp:
            return CallSimulationState(
                targetAppID: "none",
                appPlacement: .frontmost,
                customWindowTitle: "Desktop",
                isMicStreamActive: true,
                isMuted: false,
                isTypingMuted: false,
                isCameraActive: false
            )
        case .typingAutoMuted:
            return CallSimulationState(
                targetAppID: "zoom",
                appPlacement: .background,
                customWindowTitle: "Zoom Meeting",
                isMicStreamActive: true,
                isMuted: true,
                isTypingMuted: true,
                isCameraActive: false
            )
        }
    }
}

@MainActor
final class CallControlsModule: ToolboxModule, ObservableObject {
    let id = "call_controls"
    let name = "Call Controls"
    let tagline = "One mute and camera shortcut for every call app."
    let aboutSummary = "Set one mute and one camera shortcut that work across apps: they mute your Mac's microphone and send each call app its own shortcut in FaceTime (mic), Microsoft Teams, Zoom, Slack, Google Meet, and Discord. Also includes a draggable mic and camera floating pill, audio device switching with favorite outputs, mute while typing, and keeping Bluetooth headphones in stereo by using your Mac's mic. Note: macOS has no global camera mute and FaceTime has no camera shortcut, so the camera shortcut works inside call apps that have one."
    let featureTips = [
        "Set Mute mic once: with Everywhere it mutes your Mac's mic in any app and also mutes calls in FaceTime, Teams, Zoom, Slack, or Meet.",
        "The camera shortcut works in apps with their own camera shortcut (Teams, Zoom, Google Meet, or any app you give camera keys on the Call Apps tab); FaceTime has no camera shortcut.",
        "If your shortcut should leave other apps alone (e.g. Cmd+Shift+Space in code editors), set Where they work to Open call apps or Focused call app.",
        "Star your favorite speakers and headphones to switch between them in one click or shortcut.",
        "Mute while typing never overrides a manual mute: if you muted yourself, typing will never unmute your mic."
    ]
    let symbolName = "mic.slash"
    let accentColor = Color.green
    let category: ModuleCategory = .system
    let requiresAccessibility = false
    let accessibilityReason = "Needed to send your mute and camera shortcuts to call apps and to notice typing for mute while typing. Hardware mic mute, camera status, and audio device switching work without Accessibility."

    let osMuteHotKeyName = "call_controls.os_mute"
    let cycleOutputHotKeyName = "call_controls.cycle_output"

    @Published private(set) var isRunning = false
    @Published private(set) var devices: [AudioDeviceInfo] = []
    @Published private(set) var hardwareInputMuted: Bool = false
    @Published private(set) var callAppMutedState: Bool? = nil
    @Published private(set) var callAppVideoState: Bool? = nil
    @Published private(set) var isInputMuted: Bool = false
    @Published private(set) var isTypingMuted: Bool = false
    @Published private(set) var isMicStreamActive: Bool = false
    @Published private(set) var hasActiveCallAppSession: Bool = false
    @Published private(set) var isCameraActive: Bool = false
    @Published private(set) var activeCameraName: String? = nil
    @Published private(set) var hasCameraDevice: Bool = false
    @Published private(set) var isRemapperTapInstalled: Bool = false
    @Published private(set) var isTypingTapInstalled: Bool = false
    @Published private(set) var lastRelayedActionLabel: String? = nil
    @Published private(set) var runningAppBundleIDs: Set<String> = []
    @Published private(set) var floatingPillFrameSnapshot: NSRect? = nil
    @Published var developerSimulation: CallSimulationState? = nil {
        didSet {
            syncCallShortcutRemapper()
            syncFloatingIndicator()
            ModuleRegistry.shared.notifyChanged()
        }
    }
    @Published private(set) var lastSimulationOutcome: String? = nil
    @Published private(set) var bluetoothMicLockState = BluetoothMicLockState()
    /// Apps that opened the Bluetooth mic themselves, so the mic guard cannot protect stereo.
    @Published private(set) var pinnedBluetoothMicAppNames: [String] = []

    private var config = CallControlsConfig()
    private var appEnabled = true

    private let coreAudio = CoreAudioController()
    private let callRemapper = CallShortcutRemapper()
    private let typingGuard = TypingMicGuard()
    private let floatingIndicator = FloatingMicIndicatorPanel()
    private lazy var bluetoothMicLock = BluetoothMicLockController(
        listDevices: { CoreAudioController.listDevices() },
        setDefaultInputDevice: { [weak self] uid in
            guard let self else { return false }
            return self.coreAudio.setDefaultInputDevice(uid: uid)
        }
    )
    private var appLifecycleObservers: [NSObjectProtocol] = []
    private var callAppPollTimer: Timer?
    private let callAppInspectionQueue = DispatchQueue(label: "app.toolbox.call-app-ax-poll", qos: .utility)
    private var lastCallRelayUptime: TimeInterval = 0
    private var lastVideoRelayUptime: TimeInterval = 0
    private var consecutiveNilCallAppPolls: Int = 0
    /// The app whose call controls opened the current call session; only it can keep the session
    /// alive on controls alone (see `CallSessionEvidence`).
    private var callAppSessionOwnerPID: pid_t?
    /// When the session's owner last had live media of its own (mic capture, camera, or a title-gated
    /// call), which bounds how long its buttons alone keep the session open.
    private var callAppSessionOwnerMediaUptime: TimeInterval?
    /// Last app whose stray call controls were ignored, so the event log notes it once, not every poll.
    private var lastIgnoredCallControlsPID: pid_t?
    private var pendingSmartUnmuteOnly: Bool = false
    /// True when Toolbox applied the current hardware mute itself (fallback or app sync), so it may
    /// clear it when a call app reports live. Deliberate user/OS hardware mutes stay untouched.
    private var hardwareMuteOwnedByToolbox: Bool = false
    private var simulatedTypingBurstTask: Task<Void, Never>?
    private var reportedPinnedBluetoothMicApps: Set<String> = []
    #if DEBUG
    private var pinnedBluetoothMicAppsDiagnosticOverride: [String]?
    #endif

    init() {
        coreAudio.onDevicesChanged = { [weak self] in
            guard let self else { return }
            self.refreshAudioDevices()
            self.bluetoothMicLock.handleDevicesChanged()
            self.refreshPinnedBluetoothMicApps()
        }
        coreAudio.onDefaultInputChanged = { [weak self] _ in
            guard let self else { return }
            self.restoreTypingMuteIfNeeded(forceUnmuteCurrentDevice: true)
            self.refreshAudioDevices()
            self.bluetoothMicLock.handleDefaultInputChanged()
            self.refreshPinnedBluetoothMicApps()
        }
        coreAudio.onDefaultOutputChanged = { [weak self] _ in
            self?.refreshAudioDevices()
        }
        coreAudio.onInputMuteOrVolumeChanged = { [weak self] in
            self?.refreshMuteStateFromHardware()
        }
        coreAudio.onInputStreamActivityChanged = { [weak self] in
            self?.refreshMicStreamActivity()
        }
        coreAudio.onCameraStateChanged = { [weak self] in
            self?.refreshCameraStatus()
        }

        bluetoothMicLock.onStateChanged = { [weak self] in
            guard let self else { return }
            if self.bluetoothMicLockState != self.bluetoothMicLock.state {
                self.bluetoothMicLockState = self.bluetoothMicLock.state
            }
        }
        bluetoothMicLock.onReverted = { [weak self] from, to in
            guard let self else { return }
            self.handleBluetoothMicReverted(from: from, to: to)
        }
        bluetoothMicLock.onLoopBreakerTripped = { [weak self] device, resumeAt in
            guard let self else { return }
            self.handleBluetoothMicLockThrottled(for: device, resumeAt: resumeAt)
        }

        callRemapper.onRemapTriggered = { [weak self] action, mapping, targetShortcut, deliveredToCallApp, preRelayAppMuted, preRelayAppVideoOn, targetPID in
            Task { @MainActor in
                self?.handleCallShortcutRelayed(
                    action: action,
                    mapping: mapping,
                    targetShortcut: targetShortcut,
                    deliveredToCallApp: deliveredToCallApp,
                    preRelayAppMuted: preRelayAppMuted,
                    preRelayAppVideoOn: preRelayAppVideoOn,
                    targetPID: targetPID
                )
            }
        }
        callRemapper.onGlobalActionTriggered = { [weak self] action, passedThrough in
            Task { @MainActor in
                self?.handleGlobalKeybindWithoutRelay(action: action, passedThrough: passedThrough)
            }
        }
        callRemapper.onNativeAppMicShortcutPressed = { [weak self] mapping, pid in
            Task { @MainActor in
                self?.handleNativeAppMicShortcutPressed(mapping: mapping, pid: pid)
            }
        }
        callRemapper.onSimulatedActionTriggered = { [weak self] action, wasConsumed in
            Task { @MainActor in
                self?.handlePhysicalKeybindDuringSimulation(action: action, wasConsumed: wasConsumed)
            }
        }

        typingGuard.onSetTypingMute = { [weak self] shouldMute in
            Task { @MainActor in
                self?.applyTypingMute(shouldMute)
            }
        }

        floatingIndicator.onToggleMute = { [weak self] in
            guard let self else { return }
            if self.developerSimulation != nil {
                self.toggleSimulatedMicFromPill()
            } else {
                self.toggleSmartMicMute()
            }
        }
        floatingIndicator.onToggleVideo = { [weak self] in
            guard let self else { return }
            if self.developerSimulation != nil {
                self.triggerSimulatedAction(.video, fallbackToDefaultIfUnbound: true, respectSimulatedAccessibility: true)
            } else {
                self.toggleCallVideo()
            }
        }
        floatingIndicator.onToggleShowVideo = { [weak self] in
            guard let self else { return }
            let next = !ConfigManager.shared.config.callControls.showVideoInFloatingIndicator
            ConfigManager.shared.config.callControls.showVideoInFloatingIndicator = next
            self.showToast(
                title: next ? "Camera status shown in floating pill" : "Camera status hidden from pill",
                symbol: next ? "video.fill" : "video.slash.fill",
                tone: next ? .success : .error
            )
        }
        floatingIndicator.onOpenSettings = { [weak self] in
            guard let self else { return }
            MainWindowController.shared.show(module: self.id, focusing: .floatingPill)
        }
        floatingIndicator.onHidePill = { [weak self] in
            guard let self else { return }
            if self.developerSimulation != nil {
                self.developerSimulation?.pillVisibilityMode = .forceHide
                self.showToast(title: "Simulated floating pill hidden", symbol: "eye.slash", tone: .neutral, force: true)
            } else {
                ConfigManager.shared.config.callControls.showFloatingMicIndicator = false
                self.showToast(title: "Floating status pill hidden", symbol: "eye.slash", tone: .neutral)
            }
        }
        floatingIndicator.onFrameChanged = { [weak self] frame in
            self?.floatingPillFrameSnapshot = frame
        }
    }

    var inputDevices: [AudioDeviceInfo] {
        devices.filter(\.hasInput)
    }

    var outputDevices: [AudioDeviceInfo] {
        devices.filter(\.hasOutput)
    }

    var defaultInputDevice: AudioDeviceInfo? {
        inputDevices.first(where: \.isDefaultInput)
    }

    var defaultOutputDevice: AudioDeviceInfo? {
        outputDevices.first(where: \.isDefaultOutput)
    }

    func needsAccessibilityForConfiguredFeatures(_ cfg: CallControlsConfig) -> Bool {
        let hasUnifiedCallKeybind = !cfg.micShortcut.isEmpty || !cfg.videoShortcut.isEmpty
        return hasUnifiedCallKeybind || cfg.autoMuteWhileTyping
    }

    func isEnabled(in config: ToolboxConfig) -> Bool {
        config.callControls.enabled
    }

    func setEnabled(_ enabled: Bool, in config: inout ToolboxConfig) {
        config.callControls.enabled = enabled
    }

    func shortcutText(in config: ToolboxConfig) -> String? {
        if !config.callControls.micShortcut.isEmpty {
            return config.callControls.micShortcut.displayString
        }
        if !config.callControls.osMuteShortcut.isEmpty {
            return config.callControls.osMuteShortcut.displayString
        }
        if !config.callControls.cycleOutputShortcut.isEmpty {
            return config.callControls.cycleOutputShortcut.displayString
        }
        return nil
    }

    func statusText(in config: ToolboxConfig, accessibilityGranted: Bool) -> String {
        if !config.callControls.enabled { return "Disabled" }
        if !config.general.appEnabled { return "Paused" }
        if needsAccessibilityForConfiguredFeatures(config.callControls) && !accessibilityGranted {
            return "Needs Accessibility"
        }
        if isTypingMuted { return "Typing Mute" }
        if isInputMuted { return "Mic Muted" }
        return isRunning ? "Active" : "Standby"
    }

    func start() {
        isRunning = true
        coreAudio.startObserving()
        installAppLifecycleObservers()
        refreshAudioDevices()
        refreshMicStreamActivity()
        refreshCameraStatus()
        refreshRunningApplications()
        syncSubfeatures()
    }

    func stop() {
        shutdown(preserveDeveloperSimulation: false)
    }

    private func shutdown(preserveDeveloperSimulation: Bool) {
        HotKeyManager.shared.unregister(name: osMuteHotKeyName)
        HotKeyManager.shared.unregister(name: cycleOutputHotKeyName)

        if !preserveDeveloperSimulation {
            simulatedTypingBurstTask?.cancel()
            simulatedTypingBurstTask = nil
            developerSimulation = nil
        }

        restoreTypingMuteIfNeeded(forceUnmuteCurrentDevice: true)
        typingGuard.uninstall()
        isTypingTapInstalled = false
        bluetoothMicLock.invalidate()
        bluetoothMicLockState = bluetoothMicLock.state
        pinnedBluetoothMicAppNames = []
        reportedPinnedBluetoothMicApps.removeAll()

        if developerSimulation == nil {
            callRemapper.uninstall()
            isRemapperTapInstalled = false
            floatingIndicator.hide()
        }
        coreAudio.stopObserving()
        coreAudio.clearSavedFallbackVolumes()
        removeAppLifecycleObservers()
        stopCallAppPollTimer()

        callAppMutedState = nil
        callAppVideoState = nil
        lastVideoRelayUptime = 0
        hasActiveCallAppSession = false
        callAppSessionOwnerPID = nil
        callAppSessionOwnerMediaUptime = nil
        lastIgnoredCallControlsPID = nil
        syncRemapperCallSession()
        consecutiveNilCallAppPolls = 0
        pendingSmartUnmuteOnly = false
        hardwareMuteOwnedByToolbox = false
        isTypingMuted = false
        isRunning = false
        updateEffectiveMuteState()
        syncCallShortcutRemapper()
        syncFloatingIndicator()
    }

    func reload(with fullConfig: ToolboxConfig) {
        let previousConfig = self.config
        self.config = fullConfig.callControls
        self.appEnabled = fullConfig.general.appEnabled

        if previousConfig.autoMuteWhileTyping && !config.autoMuteWhileTyping {
            restoreTypingMuteIfNeeded(forceUnmuteCurrentDevice: true)
        }

        if config.enabled && appEnabled {
            if !isRunning {
                start()
            } else {
                syncSubfeatures()
            }
        } else {
            shutdown(preserveDeveloperSimulation: true)
        }
    }

    func makeSettingsView() -> AnyView {
        AnyView(CallControlsSettingsView(module: self))
    }

    // MARK: - Subfeature Synchronization

    private func syncSubfeatures() {
        registerHotKeys()
        syncCallShortcutRemapper()
        syncTypingMicGuard()
        syncCallAppPollTimer()
        syncFloatingIndicator()
        syncBluetoothMicLock()
    }

    // MARK: - Bluetooth Mic Lock

    /// Keeps AirPods / Bluetooth headsets in high-quality stereo by holding the default input
    /// on a non-Bluetooth microphone whenever a call app opens the headset mic.
    private func syncBluetoothMicLock() {
        let shouldEngage = isRunning && appEnabled && config.enabled && config.preventBluetoothMicSwitch
        // configure() already schedules an evaluation when the guard engages or the fallback
        // changes, so no extra evaluateSoon() here (it would restart the 150 ms debounce on
        // every unrelated config reload).
        bluetoothMicLock.configure(
            enabled: shouldEngage,
            fallbackUID: config.bluetoothMicLockFallbackUID
        )
        if bluetoothMicLockState != bluetoothMicLock.state {
            bluetoothMicLockState = bluetoothMicLock.state
        }
        refreshPinnedBluetoothMicApps()
    }

    private func handleBluetoothMicReverted(from bluetooth: AudioDeviceInfo, to fallback: AudioDeviceInfo) {
        // Re-sync this module's mute state and the typing guard against the new default device.
        refreshAudioDevices()
        syncTypingMicGuard()
        refreshPinnedBluetoothMicApps()
        DeveloperEventLog.shared.record(
            .callControls,
            "Kept Bluetooth audio in stereo",
            detail: "\(bluetooth.name) mic -> \(fallback.name)"
        )
        if config.showToasts && config.showBluetoothMicLockToast {
            HUDToast.shared.show(
                title: "\(bluetooth.name) kept in stereo",
                subtitle: "Apps now use \(fallback.name) - not the headset mic",
                symbol: "dot.radiowaves.left.and.right",
                tone: .info
            )
        }
        ModuleRegistry.shared.notifyChanged()
    }

    private func handleBluetoothMicLockThrottled(for device: AudioDeviceInfo, resumeAt: TimeInterval) {
        let seconds = max(1, Int((resumeAt - ProcessInfo.processInfo.systemUptime).rounded()))
        DeveloperEventLog.shared.record(
            .callControls,
            "Bluetooth mic lock paused",
            detail: "\(device.name) re-selected too often; retrying in \(seconds)s"
        )
        ModuleRegistry.shared.notifyChanged()
    }

    /// Detects apps that opened the Bluetooth microphone directly. Those apps force the headset
    /// into hands-free call mode regardless of the system default input, so the only real fix is
    /// for the user to point that app at "Same as System".
    private func refreshPinnedBluetoothMicApps() {
        #if DEBUG
        if let override = pinnedBluetoothMicAppsDiagnosticOverride {
            if pinnedBluetoothMicAppNames != override {
                pinnedBluetoothMicAppNames = override
            }
            return
        }
        #endif
        let guardEngaged = isRunning && appEnabled && config.enabled && config.preventBluetoothMicSwitch
        guard guardEngaged else {
            if !pinnedBluetoothMicAppNames.isEmpty {
                pinnedBluetoothMicAppNames = []
            }
            if !reportedPinnedBluetoothMicApps.isEmpty {
                // Re-engaging the guard must announce hijacking apps again.
                reportedPinnedBluetoothMicApps.removeAll()
            }
            return
        }

        let devices = CoreAudioController.listDevices()
        let defaultInputUID = devices.first(where: \.isDefaultInput)?.uid
        let pinnedBundleIDs = BluetoothMicLockPolicy.pinnedBluetoothMicBundleIDs(
            captures: CoreAudioController.activeInputProcessCaptures(),
            devices: devices,
            defaultInputUID: defaultInputUID
        )

        let names = pinnedBundleIDs
            .filter { !$0.isEmpty }
            .map { displayName(forBundleID: $0) }
            .reduce(into: [String]()) { unique, name in
                if !unique.contains(name) { unique.append(name) }
            }
        if pinnedBluetoothMicAppNames != names {
            pinnedBluetoothMicAppNames = names
        }

        for bundleID in pinnedBundleIDs where !reportedPinnedBluetoothMicApps.contains(bundleID) {
            reportedPinnedBluetoothMicApps.insert(bundleID)
            let appName = displayName(forBundleID: bundleID)
            DeveloperEventLog.shared.record(
                .callControls,
                "App opened the Bluetooth mic directly",
                detail: "\(appName) (\(bundleID)) - set its mic to Same as System"
            )
            showToast(
                title: "\(appName) is using the headset mic",
                subtitle: "Set its microphone to \"Same as System\" to keep stereo",
                symbol: "exclamationmark.triangle.fill",
                tone: .warning
            )
        }
    }

    /// Best-effort friendly name for a process bundle ID (call app presets → running app → ID).
    func displayName(forBundleID bundleID: String) -> String {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "An app" }
        let low = trimmed.lowercased()

        for mapping in config.appShortcutMappings {
            let matched = mapping.bundleIdentifiers.contains { candidate in
                let preset = candidate.lowercased()
                return low == preset || low.hasPrefix(preset + ".")
            }
            if matched {
                return mapping.appName
            }
        }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: trimmed).first,
           let name = app.localizedName,
           !name.isEmpty {
            return name
        }
        // Helper processes report as "com.acme.app.helper"; fall back to the owning app.
        if let parent = NSWorkspace.shared.runningApplications.first(where: { app in
            guard let appBundle = app.bundleIdentifier?.lowercased() else { return false }
            return !app.isTerminated && low.hasPrefix(appBundle + ".")
        }), let name = parent.localizedName, !name.isEmpty {
            return name
        }
        return trimmed
    }

    #if DEBUG
    /// Snapshot / self-test hook: the pinned-app warning can only be rendered on screen when a
    /// real app is hijacking a Bluetooth mic, so allow diagnostics to fake it.
    func setPinnedBluetoothMicAppsForDiagnostics(_ appNames: [String]?) {
        pinnedBluetoothMicAppsDiagnosticOverride = appNames
        pinnedBluetoothMicAppNames = appNames ?? []
        ModuleRegistry.shared.notifyChanged()
    }
    #endif

    /// One-line actionable hint for the menu bar and Settings warning.
    func pinnedBluetoothMicHint(for appName: String) -> String {
        "\(appName) opened the headset's mic itself, so Toolbox can't keep stereo. Set \(appName)'s microphone to \"Same as System\"."
    }

    /// Non-Bluetooth microphones that can serve as the mic-lock fallback.
    var bluetoothMicFallbackOptions: [AudioDeviceInfo] {
        BluetoothMicLockPolicy.fallbackCandidates(from: devices)
    }

    /// Bluetooth headsets currently connected with an input (AirPods, Beats, headsets).
    var connectedBluetoothInputs: [AudioDeviceInfo] {
        inputDevices.filter { $0.transport == .bluetooth }
    }

    var isBluetoothMicLockAvailable: Bool {
        !connectedBluetoothInputs.isEmpty && !bluetoothMicFallbackOptions.isEmpty
    }

    var isBluetoothMicLockEnabled: Bool {
        bluetoothMicLockState.isEnabled
    }

    var isBluetoothMicBypassed: Bool {
        bluetoothMicLockState.isBluetoothMicBypassed
    }

    /// Short one-line description for the menu bar row and Settings status row.
    func bluetoothMicLockStatusText(in cfg: CallControlsConfig) -> String {
        guard cfg.preventBluetoothMicSwitch else { return "Off - apps may use the headset mic" }
        guard !connectedBluetoothInputs.isEmpty else { return "No Bluetooth headset connected" }
        if let bypassed = bluetoothMicLockState.bypassedBluetoothName {
            return "Using \(bypassed)'s mic - audio is in call mode until it disconnects"
        }
        if let pinnedApp = pinnedBluetoothMicAppNames.first {
            return "\(pinnedApp) is using the headset mic - set it to Same as System"
        }
        if bluetoothMicLockState.isThrottled {
            return "Paused - an app keeps re-opening the headset mic"
        }
        if let fallback = bluetoothMicLockState.resolvedFallbackName {
            return "Stereo kept - apps use \(fallback)"
        }
        return "Stereo kept - no other microphone available yet"
    }

    /// "Allow Headset Mic" (until disconnect): arms the temporary override and, when needed,
    /// switches the default input to the headset so the user can walk away from the desk.
    func allowBluetoothMicUntilDisconnect() {
        let target = connectedBluetoothInputs.first(where: \.isDefaultInput) ?? connectedBluetoothInputs.first
        guard let target else {
            showToast(
                title: "No Bluetooth headset connected",
                symbol: "dot.radiowaves.left.and.right",
                tone: .warning,
                force: true
            )
            return
        }

        if !target.isDefaultInput {
            restoreTypingMuteIfNeeded(forceUnmuteCurrentDevice: true)
            guard coreAudio.setDefaultInputDevice(uid: target.uid) else {
                refreshAudioDevices()
                showToast(
                    title: "Could not switch to \(target.name) mic",
                    subtitle: "The microphone stayed where it was",
                    symbol: "exclamationmark.triangle.fill",
                    tone: .warning,
                    force: true
                )
                return
            }
        }
        // Only arm the override once the headset mic really is the active input.
        bluetoothMicLock.armBypass(bluetoothUID: target.uid)
        refreshAudioDevices()
        refreshPinnedBluetoothMicApps()
        bluetoothMicLockState = bluetoothMicLock.state
        DeveloperEventLog.shared.record(.callControls, "Using Bluetooth headset mic until disconnect", detail: target.name)
        showToast(
            title: "Using \(target.name)'s mic",
            subtitle: "Audio drops to call quality until the headset disconnects",
            symbol: "dot.radiowaves.left.and.right",
            tone: .info
        )
        ModuleRegistry.shared.notifyChanged()
    }

    /// Re-arms the guard immediately (clears the temporary override and reverts the mic).
    func restoreBluetoothMicLock() {
        bluetoothMicLock.clearBypass()
        let outcome = bluetoothMicLock.evaluate()
        bluetoothMicLockState = bluetoothMicLock.state
        switch outcome {
        case .reverted, .suppressedByBypass:
            break // The revert handler already logged and toasted the device switch.
        case .suppressedByLoopBreaker:
            showToast(
                title: "Mic switch paused",
                subtitle: "An app keeps re-opening the headset mic - retrying shortly",
                symbol: "pause.circle.fill",
                tone: .warning
            )
        case .suppressedByNoFallback, .revertFailed:
            showToast(
                title: "No other microphone available",
                subtitle: "The headset's mic has to be used",
                symbol: "mic.slash",
                tone: .warning,
                force: true
            )
        case .idle:
            showToast(
                title: connectedBluetoothInputs.isEmpty
                    ? "No Bluetooth headset connected"
                    : "Back to stereo",
                symbol: "waveform",
                tone: .neutral
            )
        }
        ModuleRegistry.shared.notifyChanged()
    }

    private func registerHotKeys() {
        if !config.osMuteShortcut.isEmpty {
            HotKeyManager.shared.register(name: osMuteHotKeyName, shortcut: config.osMuteShortcut) { [weak self] in
                guard let self else { return }
                if self.developerSimulation != nil {
                    self.triggerSimulatedAction(.mic, fallbackToDefaultIfUnbound: true)
                } else {
                    self.toggleHardwareMicMute()
                }
            }
        } else {
            HotKeyManager.shared.unregister(name: osMuteHotKeyName)
        }

        if !config.cycleOutputShortcut.isEmpty {
            HotKeyManager.shared.register(name: cycleOutputHotKeyName, shortcut: config.cycleOutputShortcut) { [weak self] in
                self?.cycleOutputDevice()
            }
        } else {
            HotKeyManager.shared.unregister(name: cycleOutputHotKeyName)
        }
    }

    private func syncCallShortcutRemapper() {
        if let sim = developerSimulation {
            let activeCfg = ConfigManager.shared.config.callControls
            let effectiveScope = sim.simulatedScopeOverride ?? activeCfg.overrideScope
            let wantsSimRemapper = !activeCfg.micShortcut.isEmpty
                || !activeCfg.videoShortcut.isEmpty
                || !activeCfg.osMuteShortcut.isEmpty

            callRemapper.updateConfiguration(
                micShortcut: activeCfg.micShortcut,
                videoShortcut: activeCfg.videoShortcut,
                overrideScope: effectiveScope,
                mappings: activeCfg.appShortcutMappings
            )
            callRemapper.updateSimulatedContext(
                Self.buildSimulatedContext(sim: sim, config: activeCfg)
            )

            guard wantsSimRemapper, PermissionsManager.shared.actualAccessibilityGranted else {
                callRemapper.uninstall()
                isRemapperTapInstalled = false
                return
            }

            if !callRemapper.isInstalled {
                isRemapperTapInstalled = callRemapper.install()
                if !isRemapperTapInstalled {
                    DeveloperEventLog.shared.record(.callControls, "Simulated keybind tap failed to install")
                }
            } else {
                isRemapperTapInstalled = true
            }
            return
        }

        callRemapper.updateSimulatedContext(nil)

        guard isRunning else {
            callRemapper.uninstall()
            isRemapperTapInstalled = false
            return
        }

        let wantsRemapper = (!config.micShortcut.isEmpty || !config.videoShortcut.isEmpty)
            && (config.overrideScope == .everywhere || config.appShortcutMappings.contains(where: \.enabled))

        guard wantsRemapper, PermissionsManager.shared.isAccessibilityGranted else {
            callRemapper.uninstall()
            isRemapperTapInstalled = false
            return
        }

        callRemapper.updateConfiguration(
            micShortcut: config.micShortcut,
            videoShortcut: config.videoShortcut,
            overrideScope: config.overrideScope,
            mappings: config.appShortcutMappings
        )

        if !callRemapper.isInstalled {
            isRemapperTapInstalled = callRemapper.install()
            if !isRemapperTapInstalled {
                DeveloperEventLog.shared.record(.callControls, "Call shortcut event tap failed to install")
            }
        } else {
            isRemapperTapInstalled = true
        }
    }

    private func syncTypingMicGuard() {
        guard config.autoMuteWhileTyping, PermissionsManager.shared.isAccessibilityGranted else {
            restoreTypingMuteIfNeeded(forceUnmuteCurrentDevice: true)
            typingGuard.uninstall()
            isTypingTapInstalled = false
            return
        }

        let ignored = [
            config.micShortcut,
            config.videoShortcut,
            config.osMuteShortcut,
            config.cycleOutputShortcut
        ].filter { !$0.isEmpty }

        let manualMute = isTypingMuted ? false : isInputMuted
        typingGuard.configure(
            unmuteDelayMs: config.typingUnmuteDelayMs,
            ignoredShortcuts: ignored,
            isManuallyMuted: manualMute
        )

        if !typingGuard.isInstalled {
            isTypingTapInstalled = typingGuard.install()
            if !isTypingTapInstalled {
                DeveloperEventLog.shared.record(.callControls, "Typing mic guard event tap failed to install")
            }
        } else {
            isTypingTapInstalled = true
        }
    }

    var isFloatingPillVisible: Bool {
        floatingIndicator.isVisible
    }

    var floatingPillFrame: NSRect? {
        floatingIndicator.currentFrame
    }

    var hasCustomFloatingPillPosition: Bool {
        floatingIndicator.hasCustomPosition
    }

    func applyDeveloperSimulationPreset(_ preset: CallSimulationState.Preset) {
        simulatedTypingBurstTask?.cancel()
        simulatedTypingBurstTask = nil
        developerSimulation = .preset(preset)
        DeveloperEventLog.shared.record(.callControls, "Started call simulation preset", detail: preset.label)
    }

    func applyDeveloperSimulation(for mapping: CallAppShortcutMapping) {
        simulatedTypingBurstTask?.cancel()
        simulatedTypingBurstTask = nil
        let title = (mapping.requiredWindowTitleSubstring?.isEmpty == false)
            ? "\(mapping.requiredWindowTitleSubstring!) - Call"
            : mapping.appName
        developerSimulation = CallSimulationState(
            targetAppID: mapping.id,
            appPlacement: .frontmost,
            customWindowTitle: title,
            isMicStreamActive: true,
            isMuted: false,
            isTypingMuted: false,
            isCameraActive: !mapping.videoShortcut.isEmpty
        )
        DeveloperEventLog.shared.record(.callControls, "Started call simulation for app", detail: mapping.appName)
    }

    func clearDeveloperSimulation() {
        guard developerSimulation != nil || lastSimulationOutcome != nil else { return }
        simulatedTypingBurstTask?.cancel()
        simulatedTypingBurstTask = nil
        developerSimulation = nil
        lastSimulationOutcome = nil
    }

    func simulatedTargetMapping(in cfg: CallControlsConfig) -> CallAppShortcutMapping? {
        guard let sim = developerSimulation, sim.targetAppID != "none" else { return nil }
        return cfg.appShortcutMappings.first(where: { $0.id == sim.targetAppID })
    }

    static func buildSimulatedContext(
        sim: CallSimulationState,
        config activeConfig: CallControlsConfig
    ) -> SimulatedCallContext {
        var frontBundleID = "com.apple.Xcode"
        var frontPID: pid_t = 9001
        var frontTitle = "Toolbox — Developer Simulation"
        var backgroundApps: [RunningCallAppSnapshot] = []

        if sim.targetAppID != "none",
           let target = activeConfig.appShortcutMappings.first(where: { $0.id == sim.targetAppID }),
           let firstBundle = target.bundleIdentifiers.first {
            let titles: [String] = {
                if !sim.customWindowTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return [sim.customWindowTitle]
                }
                if let required = target.requiredWindowTitleSubstring, !required.isEmpty {
                    return ["\(required) - Call"]
                }
                return [target.appName]
            }()

            if sim.appPlacement == .frontmost {
                frontBundleID = firstBundle
                frontPID = 8401
                frontTitle = titles.first ?? target.appName
            } else {
                backgroundApps.append(
                    RunningCallAppSnapshot(
                        bundleIdentifier: firstBundle,
                        pid: 8401,
                        windowTitles: titles
                    )
                )
            }
        }

        return SimulatedCallContext(
            frontmostBundleID: frontBundleID,
            frontmostPID: frontPID,
            frontmostWindowTitle: frontTitle,
            runningApps: backgroundApps,
            simulateAccessibilityGranted: sim.simulateAccessibilityGranted,
            osMuteShortcut: activeConfig.osMuteShortcut
        )
    }

    func simulatedRoutingDecision(
        for action: CallActionKind,
        using cfg: CallControlsConfig? = nil,
        fallbackToDefaultIfUnbound: Bool = false
    ) -> CallRemapDecision {
        let activeConfig = cfg ?? ConfigManager.shared.config.callControls
        guard let sim = developerSimulation else { return .passThrough }
        let effectiveScope = sim.simulatedScopeOverride ?? activeConfig.overrideScope
        let shortcut = (action == .mic) ? activeConfig.micShortcut : activeConfig.videoShortcut
        let effectiveShortcut: ShortcutSpec = {
            if !shortcut.isEmpty { return shortcut }
            guard fallbackToDefaultIfUnbound else { return .none }
            return action == .mic ? CallControlsConfig.defaultMicShortcut : CallControlsConfig.defaultVideoShortcut
        }()
        guard let keyCode = effectiveShortcut.carbonKeyCode else { return .passThrough }

        let context = Self.buildSimulatedContext(sim: sim, config: activeConfig)
        return CallShortcutRemapper.resolveDecision(
            keyCode: UInt16(keyCode),
            modifiers: effectiveShortcut.modifiers,
            eventUserData: 0,
            micShortcut: action == .mic ? effectiveShortcut : .none,
            videoShortcut: action == .video ? effectiveShortcut : .none,
            overrideScope: effectiveScope,
            mappings: activeConfig.appShortcutMappings,
            frontmostBundleID: context.frontmostBundleID,
            frontmostPID: context.frontmostPID,
            frontmostWindowTitle: context.frontmostWindowTitle,
            runningApps: context.runningApps
        )
    }

    func toggleSimulatedMicFromPill() {
        guard var sim = developerSimulation else { return }
        simulatedTypingBurstTask?.cancel()
        simulatedTypingBurstTask = nil
        guard sim.hasInputDevice else {
            let msg = "No input microphone available"
            lastSimulationOutcome = msg
            HUDToast.shared.show(title: msg, symbol: "mic.slash", tone: .warning)
            return
        }
        sim.isTypingMuted = false
        sim.isMuted.toggle()
        developerSimulation = sim
        let label = sim.isMuted ? "Mic Muted - \(sim.inputDeviceName)" : "Mic Live - \(sim.inputDeviceName)"
        lastSimulationOutcome = "\(label) (Pill Click)"
        DeveloperEventLog.shared.record(.callControls, "Simulated Pill Mic Toggle", detail: lastSimulationOutcome)
        HUDToast.shared.show(
            title: label,
            symbol: sim.isMuted ? "mic.slash.fill" : "mic.fill",
            tone: sim.isMuted ? .accent(.red) : .success
        )
    }

    func simulateTypingBurst() {
        guard var sim = developerSimulation else { return }
        guard sim.hasInputDevice else {
            lastSimulationOutcome = "Typing Burst skipped — No input microphone available"
            HUDToast.shared.show(title: "No input microphone available", symbol: "mic.slash", tone: .warning)
            return
        }
        if sim.isMuted && !sim.isTypingMuted {
            let msg = "Typing Burst skipped — mic is manually muted (manual mute takes precedence)"
            lastSimulationOutcome = msg
            DeveloperEventLog.shared.record(.callControls, "Simulated Typing Burst Skipped", detail: msg)
            HUDToast.shared.show(title: "Manual mute stays active while typing", symbol: "mic.slash.fill", tone: .error)
            return
        }

        simulatedTypingBurstTask?.cancel()
        let delayMs = CallControlsConfig.clampedTypingDelayMs(ConfigManager.shared.config.callControls.typingUnmuteDelayMs)
        sim.isTypingMuted = true
        sim.isMuted = true
        developerSimulation = sim

        let startMsg = "Typing Auto-Mute active · restores after \(delayMs) ms idle"
        lastSimulationOutcome = startMsg
        DeveloperEventLog.shared.record(.callControls, "Simulated Typing Burst Started", detail: startMsg)
        HUDToast.shared.show(title: "Typing Mute active (\(delayMs) ms restore)", symbol: "keyboard", tone: .accent(.orange))

        simulatedTypingBurstTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
            guard !Task.isCancelled, let self, var current = self.developerSimulation, current.isTypingMuted else { return }
            current.isTypingMuted = false
            current.isMuted = false
            self.developerSimulation = current
            self.simulatedTypingBurstTask = nil
            let restoredMsg = "Mic Live - \(current.inputDeviceName) (Typing Restored after \(delayMs) ms)"
            self.lastSimulationOutcome = restoredMsg
            DeveloperEventLog.shared.record(.callControls, "Simulated Typing Burst Restored", detail: restoredMsg)
            HUDToast.shared.show(title: "Mic Live - \(current.inputDeviceName)", symbol: "mic.fill", tone: .success)
        }
    }

    private func handlePhysicalKeybindDuringSimulation(action: CallActionKind, wasConsumed: Bool) {
        guard let sim = developerSimulation else { return }
        let cfg = ConfigManager.shared.config.callControls
        let effectiveScope = sim.simulatedScopeOverride ?? cfg.overrideScope
        if !wasConsumed {
            let mapped = simulatedTargetMapping(in: cfg)
            let msg: String = {
                if effectiveScope == .activeCallAppOnly && sim.appPlacement == .background, let mapped {
                    return "Keybind passed through (Background \(mapped.appName) ignored in Active App Only mode)"
                }
                if let mapped, !mapped.enabled {
                    return "Keybind passed through (\(mapped.appName) disabled in Call Apps)"
                }
                if let mapped,
                   let req = mapped.requiredWindowTitleSubstring,
                   !req.isEmpty,
                   !sim.customWindowTitle.localizedCaseInsensitiveContains(req) {
                    return "Keybind passed through (\(mapped.appName) title '\(sim.customWindowTitle)' lacks '\(req)')"
                }
                return "Keybind passed through to active app (no call target matched)"
            }()
            lastSimulationOutcome = msg
            DeveloperEventLog.shared.record(.callControls, "Simulated Keybind Pass-Through", detail: msg)
            HUDToast.shared.show(title: msg, symbol: "arrow.uturn.right.circle", tone: .neutral)
            return
        }
        triggerSimulatedAction(action, fallbackToDefaultIfUnbound: false, respectSimulatedAccessibility: true)
    }

    func triggerSimulatedAction(
        _ action: CallActionKind,
        fallbackToDefaultIfUnbound: Bool = true,
        respectSimulatedAccessibility: Bool = true
    ) {
        guard var sim = developerSimulation else { return }
        let cfg = ConfigManager.shared.config.callControls
        let effectiveScope = sim.simulatedScopeOverride ?? cfg.overrideScope
        let mapped = simulatedTargetMapping(in: cfg)
        let videoCapableSummary = Self.videoCapableAppsSummary(from: cfg.appShortcutMappings)

        if respectSimulatedAccessibility && !sim.simulateAccessibilityGranted {
            let msg = "\(action.label) blocked — Accessibility is simulated as Denied"
            lastSimulationOutcome = msg
            DeveloperEventLog.shared.record(.callControls, "Simulated \(action.label) Blocked (Accessibility)", detail: msg)
            HUDToast.shared.show(
                title: "Grant Accessibility for \(action.label.lowercased()) keybind (Simulated)",
                symbol: "lock.shield",
                tone: .permission
            )
            return
        }

        let decision = simulatedRoutingDecision(
            for: action,
            using: cfg,
            fallbackToDefaultIfUnbound: fallbackToDefaultIfUnbound
        )
        switch decision {
        case .remap(let resolvedAction, let app, _, let targetShortcut, let focusRestore):
            if resolvedAction == .mic {
                simulatedTypingBurstTask?.cancel()
                simulatedTypingBurstTask = nil
                guard sim.hasInputDevice else {
                    let msg = "No input microphone available"
                    lastSimulationOutcome = msg
                    HUDToast.shared.show(title: msg, symbol: "mic.slash", tone: .warning)
                    return
                }
                sim.isTypingMuted = false
                sim.isMuted.toggle()
                developerSimulation = sim
                let stateLabel = sim.isMuted ? "Mic Muted" : "Mic Live"
                let note = "\(stateLabel) · \(app.appName) (Sim · \(targetShortcut.displayString)\(focusRestore ? ", bg relay" : ""))"
                lastSimulationOutcome = note
                DeveloperEventLog.shared.record(.callControls, "Simulated Mic Action", detail: note)
                HUDToast.shared.show(
                    title: "\(stateLabel) · \(app.appName)",
                    symbol: sim.isMuted ? "mic.slash.fill" : "mic.fill",
                    tone: sim.isMuted ? .accent(.red) : .success
                )
            } else {
                guard sim.hasCameraDevice else {
                    let msg = "No camera detected"
                    lastSimulationOutcome = msg
                    HUDToast.shared.show(title: msg, symbol: "video.slash", tone: .warning)
                    return
                }
                sim.isCameraActive.toggle()
                developerSimulation = sim
                let stateLabel = sim.isCameraActive ? "Camera On" : "Camera Off"
                let note = "\(stateLabel) · \(app.appName) (Sim -> \(targetShortcut.displayString))"
                lastSimulationOutcome = note
                DeveloperEventLog.shared.record(.callControls, "Simulated Video Action", detail: note)
                HUDToast.shared.show(
                    title: "\(stateLabel) · \(app.appName)",
                    symbol: sim.isCameraActive ? "video.fill" : "video.slash.fill",
                    tone: sim.isCameraActive ? .success : .accent(.red)
                )
            }

        case .passThroughWithHardwareSync(let resolvedAction):
            if resolvedAction == .mic {
                simulatedTypingBurstTask?.cancel()
                simulatedTypingBurstTask = nil
                guard sim.hasInputDevice else {
                    let msg = "No input microphone available"
                    lastSimulationOutcome = msg
                    HUDToast.shared.show(title: msg, symbol: "mic.slash", tone: .warning)
                    return
                }
                sim.isTypingMuted = false
                sim.isMuted.toggle()
                developerSimulation = sim
                let stateLabel = sim.isMuted ? "Mic Muted" : "Mic Live"
                let appLabel = mapped?.appName ?? "Call App"
                let note = "\(stateLabel) · \(appLabel) (Same-Key Sync)"
                lastSimulationOutcome = note
                DeveloperEventLog.shared.record(.callControls, "Simulated Mic Sync", detail: note)
                HUDToast.shared.show(
                    title: "\(stateLabel) - \(sim.inputDeviceName) (Synced)",
                    symbol: sim.isMuted ? "mic.slash.fill" : "mic.fill",
                    tone: sim.isMuted ? .accent(.red) : .success
                )
            } else {
                guard sim.hasCameraDevice else {
                    let msg = "No camera detected"
                    lastSimulationOutcome = msg
                    HUDToast.shared.show(title: msg, symbol: "video.slash", tone: .warning)
                    return
                }
                sim.isCameraActive.toggle()
                developerSimulation = sim
                let stateLabel = sim.isCameraActive ? "Camera On" : "Camera Off"
                let appLabel = mapped?.appName ?? "Call App"
                let note = "\(stateLabel) · \(appLabel) (Synced)"
                lastSimulationOutcome = note
                DeveloperEventLog.shared.record(.callControls, "Simulated Video Sync", detail: note)
                HUDToast.shared.show(
                    title: note,
                    symbol: sim.isCameraActive ? "video.fill" : "video.slash.fill",
                    tone: sim.isCameraActive ? .success : .accent(.red)
                )
            }

        case .globalHardwareOnly(let resolvedAction):
            if resolvedAction == .mic {
                simulatedTypingBurstTask?.cancel()
                simulatedTypingBurstTask = nil
                guard sim.hasInputDevice else {
                    let msg = "No input microphone available"
                    lastSimulationOutcome = msg
                    HUDToast.shared.show(title: msg, symbol: "mic.slash", tone: .warning)
                    return
                }
                sim.isTypingMuted = false
                sim.isMuted.toggle()
                developerSimulation = sim
                let label = sim.isMuted ? "Mic Muted - \(sim.inputDeviceName)" : "Mic Live - \(sim.inputDeviceName)"
                let suffix = (mapped != nil && mapped?.enabled == true) ? "" : " (No active call app)"
                lastSimulationOutcome = label + suffix
                DeveloperEventLog.shared.record(.callControls, "Simulated Global Mic", detail: lastSimulationOutcome)
                HUDToast.shared.show(title: label, symbol: sim.isMuted ? "mic.slash.fill" : "mic.fill", tone: sim.isMuted ? .accent(.red) : .success)
            } else {
                let unsupported = (mapped?.videoShortcut.isEmpty == true) ? mapped?.appName : nil
                let bgCapable = (effectiveScope == .activeCallAppOnly && mapped != nil && !(mapped!.videoShortcut.isEmpty) && sim.appPlacement == .background) ? mapped?.appName : nil
                let msg = Self.videoUnavailableMessage(
                    frontUnsupportedAppName: sim.appPlacement == .frontmost ? unsupported : nil,
                    anyUnsupportedAppName: unsupported,
                    backgroundCapableAppName: bgCapable,
                    overrideScope: effectiveScope,
                    videoCapableSummary: videoCapableSummary
                )
                lastSimulationOutcome = msg
                DeveloperEventLog.shared.record(.callControls, "Simulated Video Blocked", detail: msg)
                HUDToast.shared.show(title: msg, symbol: "video.slash", tone: .warning)
            }

        case .passThrough:
            let msg: String = {
                if effectiveScope == .activeCallAppOnly && sim.appPlacement == .background, let mapped {
                    return "Passed through (Background \(mapped.appName) ignored in Active App Only mode)"
                }
                if let mapped, !mapped.enabled {
                    return "Passed through (\(mapped.appName) is disabled in Call Apps)"
                }
                if let mapped,
                   let req = mapped.requiredWindowTitleSubstring,
                   !req.isEmpty,
                   !sim.customWindowTitle.localizedCaseInsensitiveContains(req) {
                    return "Passed through (\(mapped.appName) tab '\(sim.customWindowTitle)' does not match '\(req)')"
                }
                return "Passed through to active app (no call target matched)"
            }()
            lastSimulationOutcome = msg
            DeveloperEventLog.shared.record(.callControls, "Simulated Keybind Pass-Through", detail: msg)
            HUDToast.shared.show(title: msg, symbol: "arrow.uturn.right.circle", tone: .neutral)
        }
    }

    private struct FloatingIndicatorPayload {
        let isMuted: Bool
        let isTypingMuted: Bool
        let inputDeviceName: String
        let hasInputDevice: Bool
        let showVideoStatus: Bool
        let isCameraActive: Bool
        let cameraDeviceName: String?
        let hasCameraDevice: Bool
        let canToggleVideo: Bool
        let videoTargetAppName: String?
        let videoUnavailableAppName: String?
        let videoCapableSummary: String
    }

    private func buildFloatingIndicatorPayload() -> FloatingIndicatorPayload {
        if let sim = developerSimulation {
            let cfg = ConfigManager.shared.config.callControls
            let effectiveScope = sim.simulatedScopeOverride ?? cfg.overrideScope
            let mapped = simulatedTargetMapping(in: cfg)
            let titleMatches: Bool = {
                guard let mapped else { return true }
                guard let req = mapped.requiredWindowTitleSubstring, !req.isEmpty else { return true }
                return sim.customWindowTitle.localizedCaseInsensitiveContains(req)
            }()
            let canToggleVideo: Bool = {
                guard sim.simulateAccessibilityGranted,
                      sim.hasCameraDevice,
                      let mapped,
                      mapped.enabled,
                      titleMatches,
                      !mapped.videoShortcut.isEmpty else {
                    return false
                }
                return effectiveScope != .activeCallAppOnly || sim.appPlacement == .frontmost
            }()
            return FloatingIndicatorPayload(
                isMuted: sim.isMuted,
                isTypingMuted: sim.isTypingMuted,
                inputDeviceName: sim.inputDeviceName,
                hasInputDevice: sim.hasInputDevice,
                showVideoStatus: cfg.showVideoInFloatingIndicator,
                isCameraActive: sim.isCameraActive,
                cameraDeviceName: sim.hasCameraDevice ? sim.cameraDeviceName : nil,
                hasCameraDevice: sim.hasCameraDevice,
                canToggleVideo: canToggleVideo,
                videoTargetAppName: canToggleVideo ? mapped?.appName : nil,
                videoUnavailableAppName: canToggleVideo ? nil : (mapped?.videoShortcut.isEmpty == true ? mapped?.appName : nil),
                videoCapableSummary: Self.videoCapableAppsSummary(from: cfg.appShortcutMappings)
            )
        }

        let inputName = defaultInputDevice?.name ?? "No Microphone"
        let videoTarget = currentTargetSummary(for: .video)
        let canToggleVideo = PermissionsManager.shared.isAccessibilityGranted && videoTarget != nil
        return FloatingIndicatorPayload(
            isMuted: isInputMuted,
            isTypingMuted: isTypingMuted,
            inputDeviceName: inputName,
            hasInputDevice: defaultInputDevice != nil,
            showVideoStatus: config.showVideoInFloatingIndicator,
            isCameraActive: callAppVideoState ?? isCameraActive,
            cameraDeviceName: activeCameraName,
            hasCameraDevice: hasCameraDevice,
            canToggleVideo: canToggleVideo,
            videoTargetAppName: videoTarget?.appName,
            videoUnavailableAppName: canToggleVideo ? nil : runningVideoUnsupportedApp()?.appName,
            videoCapableSummary: Self.videoCapableAppsSummary(from: config.appShortcutMappings)
        )
    }

    func populateFloatingState(_ targetState: FloatingMicIndicatorState) {
        let p = buildFloatingIndicatorPayload()
        targetState.isMuted = p.isMuted
        targetState.isTypingMuted = p.isTypingMuted
        targetState.inputDeviceName = p.inputDeviceName
        targetState.hasInputDevice = p.hasInputDevice
        targetState.showVideoStatus = p.showVideoStatus
        targetState.isCameraActive = p.isCameraActive
        targetState.cameraDeviceName = p.cameraDeviceName
        targetState.hasCameraDevice = p.hasCameraDevice
        targetState.canToggleVideo = p.canToggleVideo
        targetState.videoTargetAppName = p.videoTargetAppName
        targetState.videoUnavailableAppName = p.videoUnavailableAppName
        targetState.videoCapableSummary = p.videoCapableSummary
    }

    private func syncFloatingIndicator() {
        let p = buildFloatingIndicatorPayload()
        floatingIndicator.update(
            isMuted: p.isMuted,
            isTypingMuted: p.isTypingMuted,
            inputDeviceName: p.inputDeviceName,
            hasInputDevice: p.hasInputDevice,
            showVideoStatus: p.showVideoStatus,
            isCameraActive: p.isCameraActive,
            cameraDeviceName: p.cameraDeviceName,
            hasCameraDevice: p.hasCameraDevice,
            canToggleVideo: p.canToggleVideo,
            videoTargetAppName: p.videoTargetAppName,
            videoUnavailableAppName: p.videoUnavailableAppName,
            videoCapableSummary: p.videoCapableSummary
        )

        if let sim = developerSimulation {
            let cfg = ConfigManager.shared.config.callControls
            let simCallActive = sim.isMicStreamActive || sim.isCameraActive
            let shouldShowSimPill: Bool = {
                switch sim.pillVisibilityMode {
                case .forceShow: return true
                case .forceHide: return false
                case .autoDuringCall:
                    return cfg.showFloatingMicIndicator && (!cfg.showFloatingPillOnlyDuringCalls || simCallActive)
                }
            }()
            if shouldShowSimPill {
                floatingIndicator.show()
            } else {
                floatingIndicator.hide()
            }
            return
        }

        let shouldShowPill = isRunning
            && config.showFloatingMicIndicator
            && (!config.showFloatingPillOnlyDuringCalls || isCallOrMediaActive)
        if shouldShowPill {
            floatingIndicator.show()
        } else {
            floatingIndicator.hide()
        }
    }

    // MARK: - User Actions (Hardware Mic Mute, Device Switching, Call Relay)

    static func resolveCallOrMediaActive(
        isCameraActive: Bool,
        isMicStreamActive: Bool,
        hasActiveCallAppSession: Bool
    ) -> Bool {
        isCameraActive || isMicStreamActive || hasActiveCallAppSession
    }

    var isCallOrMediaActive: Bool {
        if let sim = developerSimulation {
            return sim.isMicStreamActive || sim.isCameraActive
        }
        return Self.resolveCallOrMediaActive(
            isCameraActive: isCameraActive,
            isMicStreamActive: isMicStreamActive,
            hasActiveCallAppSession: hasActiveCallAppSession
        )
    }

    func refreshMicStreamActivity() {
        let active = CoreAudioController.isDefaultInputRunningSomewhere()
        let changed = isMicStreamActive != active
        if changed {
            isMicStreamActive = active
        }
        refreshPinnedBluetoothMicApps()
        if !active && !isCameraActive && !hasActiveCallAppSession {
            if callAppMutedState != nil { callAppMutedState = nil }
            if callAppVideoState != nil { callAppVideoState = nil }
            lastVideoRelayUptime = 0
            hardwareMuteOwnedByToolbox = false
        }
        callRemapper.updateCallActivity(isCallOrMediaActive)
        // Also on stop: with the camera or a session still live, call activity stays "on", and only
        // this refresh clears the app that stopped capturing from routing's snapshots.
        if active || changed {
            callRemapper.refreshContextIfInstalled()
        }
        syncCallAppPollTimer()
        updateEffectiveMuteState()
    }

    func refreshCameraStatus() {
        let cam = CoreAudioController.currentCameraStatus()
        hasCameraDevice = cam.hasCamera
        isCameraActive = cam.isCameraActive
        activeCameraName = cam.activeCameraName
        if !isCameraActive && !isMicStreamActive && !hasActiveCallAppSession {
            if callAppMutedState != nil { callAppMutedState = nil }
            if callAppVideoState != nil { callAppVideoState = nil }
            lastVideoRelayUptime = 0
            hardwareMuteOwnedByToolbox = false
        }
        syncRemapperCallSession()
        callRemapper.updateCallActivity(isCallOrMediaActive)
        syncCallAppPollTimer()
        syncFloatingIndicator()
    }

    func toggleFloatingPillVisibility() {
        let next = !ConfigManager.shared.config.callControls.showFloatingMicIndicator
        ConfigManager.shared.config.callControls.showFloatingMicIndicator = next
        if next && ConfigManager.shared.config.callControls.showFloatingPillOnlyDuringCalls && !isCallOrMediaActive {
            showToast(
                title: "Floating pill enabled (appears when a call starts)",
                symbol: "capsule.portrait.tophalf.filled",
                tone: .info,
                force: true
            )
        } else {
            showToast(
                title: next ? "Floating status pill shown" : "Floating status pill hidden",
                symbol: next ? "capsule.inset.filled" : "eye.slash",
                tone: .neutral
            )
        }
    }

    func resetFloatingPillPosition() {
        floatingIndicator.resetToDefaultPosition()
        showToast(title: "Floating pill reset to top-right", symbol: "arrow.up.right.square", tone: .neutral)
    }

    func moveMicKeybindToGlobalOSMute() {
        let current = ConfigManager.shared.config.callControls.micShortcut
        guard !current.isEmpty else { return }
        ConfigManager.shared.config.callControls.osMuteShortcut = current
        ConfigManager.shared.config.callControls.micShortcut = .none
        showToast(
            title: "Moved \(current.displayString) to Global Mic Mute",
            symbol: "mic.fill",
            tone: .success,
            force: true
        )
    }

    func currentTargetSummary(for action: CallActionKind) -> (appName: String, pid: pid_t?, shortcut: ShortcutSpec)? {
        if let summary = callRemapper.currentTargetSummary(for: action) {
            return summary
        }
        // Fallback summary before/without tap install so UI still accurately reflects what would match.
        let front = NSWorkspace.shared.frontmostApplication
        let enabledMappings = config.appShortcutMappings.filter(\.enabled)
        let frontTitle = CallShortcutRemapper.frontmostWindowTitleIfNeeded(
            frontPID: front?.processIdentifier,
            frontBundle: front?.bundleIdentifier,
            enabledMappings: enabledMappings
        )
        let runningApps: [(bundleID: String, pid: pid_t)] = NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated, let bundleID = app.bundleIdentifier else { return nil }
            return (bundleID, app.processIdentifier)
        }
        let snapshots = CallShortcutRemapper.buildRunningCallAppSnapshots(
            runningApps: runningApps,
            enabledMappings: enabledMappings,
            frontmostPID: front?.processIdentifier,
            mruOrder: [:],
            isCallActivityActive: isCallOrMediaActive,
            sessionOwnerPID: hasActiveCallAppSession ? callAppSessionOwnerPID : nil,
            isCameraActive: isCameraActive,
            probeAX: false
        )
        guard let target = CallShortcutRemapper.resolveTargetPreview(
            action: action,
            overrideScope: config.overrideScope,
            mappings: config.appShortcutMappings,
            frontmostBundleID: front?.bundleIdentifier,
            frontmostPID: front?.processIdentifier,
            frontmostWindowTitle: frontTitle,
            runningApps: snapshots,
            isCallActivityActive: isCallOrMediaActive
        ) else {
            return nil
        }
        return (target.app.appName, target.pid, target.shortcut)
    }

    private func mappingForTargetAppName(_ appName: String) -> CallAppShortcutMapping? {
        config.appShortcutMappings.first(where: { $0.appName == appName })
    }

    func targetReadinessNote(for action: CallActionKind) -> (appName: String, isMenuReady: Bool?)? {
        guard let summary = currentTargetSummary(for: action) else { return nil }
        guard let pid = summary.pid, PermissionsManager.shared.isAccessibilityGranted else {
            return (summary.appName, nil)
        }
        if let mapping = mappingForTargetAppName(summary.appName),
           CallShortcutRemapper.isBrowserMapping(mapping) {
            return (summary.appName, true)
        }
        switch CallShortcutRemapper.inspectOrPressMenuItem(
            pid: pid,
            shortcut: summary.shortcut,
            action: action,
            performPress: false
        ) {
        case .pressed:
            return (summary.appName, true)
        case .menuItemDisabled:
            return (summary.appName, false)
        case .notFound:
            return (summary.appName, nil)
        }
    }

    func runningVideoUnsupportedApp(frontmostOnly: Bool = false) -> CallAppShortcutMapping? {
        let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if let frontBundle,
           let frontUnsupported = config.appShortcutMappings.first(where: {
               $0.enabled && $0.videoShortcut.isEmpty && $0.matches(bundleID: frontBundle)
           }) {
            return frontUnsupported
        }
        guard !frontmostOnly else { return nil }
        let activeInputBundles = CoreAudioController.activeInputProcessBundleIDs()
        if let activeUnsupported = config.appShortcutMappings.first(where: { mapping in
            mapping.enabled
                && mapping.videoShortcut.isEmpty
                && mapping.bundleIdentifiers.contains {
                    CoreAudioController.bundleID($0, matchesActiveInputProcessBundleIDs: activeInputBundles)
                }
        }) {
            return activeUnsupported
        }
        return config.appShortcutMappings.first { mapping in
            mapping.enabled && mapping.videoShortcut.isEmpty && isAppRunning(for: mapping)
        }
    }

    private func runningVideoCapableApp() -> CallAppShortcutMapping? {
        config.appShortcutMappings.first { mapping in
            mapping.enabled && !mapping.videoShortcut.isEmpty && isAppRunning(for: mapping)
        }
    }

    static func shortCallAppName(_ appName: String) -> String {
        switch appName {
        case "Microsoft Teams": return "Teams"
        case "Google Meet (Browsers)": return "Meet"
        default: return appName
        }
    }

    static func formattedAppList(_ names: [String]) -> String {
        switch names.count {
        case 0: return "a supported call app"
        case 1: return names[0]
        case 2: return "\(names[0]) or \(names[1])"
        default:
            let head = names.dropLast().joined(separator: ", ")
            return "\(head), or \(names[names.count - 1])"
        }
    }

    static func videoCapableAppsSummary(from mappings: [CallAppShortcutMapping]) -> String {
        let names = mappings
            .filter { $0.enabled && !$0.videoShortcut.isEmpty }
            .map { shortCallAppName($0.appName) }
        return formattedAppList(names)
    }

    static func videoUnavailableMessage(
        frontUnsupportedAppName: String?,
        anyUnsupportedAppName: String?,
        backgroundCapableAppName: String?,
        overrideScope: CallOverrideScope,
        videoCapableSummary: String
    ) -> String {
        if let frontUnsupportedAppName {
            return "\(frontUnsupportedAppName) doesn't allow video shortcuts (macOS has no OS camera mute)"
        }
        if overrideScope == .activeCallAppOnly, let backgroundCapableAppName {
            return "Focus \(backgroundCapableAppName) or switch scope to Everywhere to toggle camera"
        }
        if let anyUnsupportedAppName {
            return "\(anyUnsupportedAppName) doesn't allow video shortcuts (macOS has no OS camera mute)"
        }
        return "Open \(videoCapableSummary) to toggle camera (macOS has no OS camera mute)"
    }

    private func showVideoUnavailableToast() {
        let message = Self.videoUnavailableMessage(
            frontUnsupportedAppName: runningVideoUnsupportedApp(frontmostOnly: true)?.appName,
            anyUnsupportedAppName: runningVideoUnsupportedApp()?.appName,
            backgroundCapableAppName: runningVideoCapableApp()?.appName,
            overrideScope: config.overrideScope,
            videoCapableSummary: Self.videoCapableAppsSummary(from: config.appShortcutMappings)
        )
        showToast(title: message, symbol: "video.slash", tone: .warning, force: true)
    }

    func toggleCallVideo() {
        guard PermissionsManager.shared.isAccessibilityGranted else {
            showToast(title: "Video toggle needs Accessibility", symbol: "lock.shield", tone: .permission, action: .turnOn(.accessibility), force: true)
            PermissionsManager.shared.promptAndOpenSettings()
            return
        }
        let sent = callRemapper.triggerManualAction(
            .video,
            mappings: config.appShortcutMappings,
            overrideScope: config.overrideScope
        )
        if !sent {
            showVideoUnavailableToast()
        }
    }

    func triggerUnifiedActionFromHyperKey(_ action: CallActionKind) {
        switch action {
        case .mic:
            if developerSimulation != nil {
                triggerSimulatedAction(.mic, fallbackToDefaultIfUnbound: true, respectSimulatedAccessibility: true)
            } else {
                toggleSmartMicMute()
            }
        case .video:
            if developerSimulation != nil {
                triggerSimulatedAction(.video, fallbackToDefaultIfUnbound: true, respectSimulatedAccessibility: true)
            } else {
                toggleCallVideo()
            }
        }
    }

    func refreshAudioDevices() {
        let updated = CoreAudioController.listDevices()
        if devices != updated {
            devices = updated
        }
        let nextHardwareMuted = coreAudio.currentInputMuteState()
        if nextHardwareMuted != hardwareInputMuted {
            hardwareMuteOwnedByToolbox = false
        }
        hardwareInputMuted = nextHardwareMuted
        updateEffectiveMuteState()
    }

    private func refreshMuteStateFromHardware() {
        let hardwareMuted = coreAudio.currentInputMuteState()
        if hardwareMuted != hardwareInputMuted {
            hardwareMuteOwnedByToolbox = false
        }
        hardwareInputMuted = hardwareMuted
        if isTypingMuted && !hardwareMuted {
            // External app or hardware button unmuted while typing-muted; clear transient flag.
            isTypingMuted = false
        }
        let updated = CoreAudioController.listDevices()
        if devices != updated {
            devices = updated
        }
        updateEffectiveMuteState()
    }

    static func resolveEffectiveMuteState(
        isTypingMuted: Bool,
        hardwareMuted: Bool,
        callAppMuted: Bool?
    ) -> Bool {
        if isTypingMuted { return true }
        return hardwareMuted || (callAppMuted ?? false)
    }

    private func updateEffectiveMuteState() {
        let effective = Self.resolveEffectiveMuteState(
            isTypingMuted: isTypingMuted,
            hardwareMuted: hardwareInputMuted,
            callAppMuted: callAppMutedState
        )
        if isInputMuted != effective {
            isInputMuted = effective
        }
        if !isTypingMuted {
            typingGuard.syncManualMuteState(effective)
        }
        syncFloatingIndicator()
    }

    func toggleHardwareMicMute() {
        setHardwareMicMuted(!hardwareInputMuted, announceToast: true)
    }

    /// Context-aware mic toggle used by the Floating Pill and Menu Bar button:
    /// reads the live app mute status first so hardware and in-app mute stay aligned.
    func toggleSmartMicMute() {
        let wasEffectivelyMuted = isInputMuted
        guard PermissionsManager.shared.isAccessibilityGranted,
              let target = currentTargetSummary(for: .mic),
              let pid = target.pid else {
            toggleHardwareMicFallback()
            return
        }

        let requiredTitle = mappingForTargetAppName(target.appName)?.requiredWindowTitleSubstring
        callAppInspectionQueue.async { [weak self] in
            let inspected = CallShortcutRemapper.inspectCallAppState(
                pid: pid,
                requiredWindowTitleSubstring: requiredTitle
            )
            Task { @MainActor [weak self] in
                guard let self else { return }
                let judgement = self.judgeCallApp(
                    pid: pid,
                    appName: target.appName,
                    controlsFound: inspected.hasActiveControl,
                    controlsReportMuted: inspected.isMuted
                )
                let controlsCount = judgement.acceptsControls
                if controlsCount {
                    self.openCallAppSession(ownerPID: pid, appName: target.appName, ownerHasLiveMedia: judgement.mayOpen)
                }
                // Relay only to an app that is in a call; otherwise mute the mic itself. Media from
                // another app (a dictation tool) is no reason to send Slack its mute shortcut.
                if !controlsCount && !judgement.hasLiveCall {
                    self.toggleHardwareMicFallback()
                    return
                }
                if controlsCount, let freshObserved = inspected.isMuted {
                    self.callAppMutedState = freshObserved
                    self.updateEffectiveMuteState()
                }
                self.performSmartMicToggle(targetAppName: target.appName, wasEffectivelyMuted: wasEffectivelyMuted)
            }
        }
    }

    private func performSmartMicToggle(targetAppName: String, wasEffectivelyMuted: Bool) {
        let plan = Self.planSmartMicToggle(
            hasCallAppTarget: true,
            knownCallAppMuted: callAppMutedState,
            effectiveMuted: wasEffectivelyMuted,
            hardwareInputMuted: hardwareInputMuted,
            isTypingMuted: isTypingMuted,
            defaultInputAvailable: defaultInputDevice != nil
        )
        if !plan.nextMuted {
            // User wants to UNMUTE. Clear any leftover local mute first; relay only if the call app
            // itself needs to change (or state is unknown and the user is muting).
            let hadHardwareMute = hardwareInputMuted
            let hadTypingMute = isTypingMuted
            let hadOwnedHardwareMute = hardwareMuteOwnedByToolbox
            if plan.hardwareMuteTarget == false {
                _ = setHardwareMicMuted(false, announceToast: false)
                if hadOwnedHardwareMute {
                    DeveloperEventLog.shared.record(
                        .callControls,
                        "Cleared fallback mic mute",
                        detail: targetAppName
                    )
                }
            }
            if plan.clearTypingMute {
                restoreTypingMuteIfNeeded(forceUnmuteCurrentDevice: false)
            }
            if plan.shouldRelayToCallApp {
                pendingSmartUnmuteOnly = hadHardwareMute || hadTypingMute || plan.hardwareMuteTarget == false
                let sent = callRemapper.triggerManualAction(
                    .mic,
                    mappings: config.appShortcutMappings,
                    overrideScope: config.overrideScope,
                    isCallActivityActive: isCallOrMediaActive
                )
                if !sent {
                    pendingSmartUnmuteOnly = false
                    if hadHardwareMute || hadTypingMute || plan.hardwareMuteTarget == false {
                        let micName = defaultInputDevice?.name ?? "Microphone"
                        showToast(title: "Mic Live - \(micName)", symbol: "mic.fill", tone: .success)
                    }
                }
            } else {
                updateEffectiveMuteState()
                let micName = defaultInputDevice?.name ?? "Microphone"
                showToast(title: "Mic Live · \(targetAppName) (\(micName))", symbol: "mic.fill", tone: .success)
            }
        } else {
            // User wants to MUTE.
            pendingSmartUnmuteOnly = false
            if plan.shouldRelayToCallApp {
                let sent = callRemapper.triggerManualAction(
                    .mic,
                    mappings: config.appShortcutMappings,
                    overrideScope: config.overrideScope,
                    isCallActivityActive: isCallOrMediaActive
                )
                if !sent {
                    _ = setHardwareMicMuted(true, announceToast: true, ownedByToolbox: true)
                }
            } else {
                if config.syncHardwareMuteWithAppMicToggle, defaultInputDevice != nil, !hardwareInputMuted {
                    _ = setHardwareMicMuted(true, announceToast: false, ownedByToolbox: true)
                } else {
                    updateEffectiveMuteState()
                }
                let micName = defaultInputDevice?.name ?? "Microphone"
                showToast(title: "Mic Muted - \(micName)", symbol: "mic.slash.fill", tone: .error)
            }
        }
    }

    private func toggleHardwareMicFallback() {
        let plan = Self.planSmartMicToggle(
            hasCallAppTarget: false,
            knownCallAppMuted: nil,
            effectiveMuted: isInputMuted,
            hardwareInputMuted: hardwareInputMuted,
            isTypingMuted: isTypingMuted,
            defaultInputAvailable: defaultInputDevice != nil
        )
        _ = setHardwareMicMuted(
            plan.nextMuted,
            announceToast: true,
            ownedByToolbox: Self.fallbackHardwareMuteIsToolboxOwned(
                nextMuted: plan.nextMuted,
                isCallOrMediaActive: isCallOrMediaActive
            )
        )
    }

    @discardableResult
    func setHardwareMicMuted(
        _ muted: Bool,
        announceToast: Bool = true,
        ownedByToolbox: Bool = false
    ) -> Bool {
        guard defaultInputDevice != nil else {
            showToast(title: "No input microphone available", symbol: "mic.slash", tone: .warning, force: true)
            return false
        }

        // Manual mute/unmute always takes precedence over typing guard.
        isTypingMuted = false
        typingGuard.syncManualMuteState(muted)

        let ok = coreAudio.setDefaultInputMuted(muted)
        if ok {
            hardwareInputMuted = muted
            hardwareMuteOwnedByToolbox = muted ? ownedByToolbox : false
        }
        refreshAudioDevices()

        guard ok else {
            showToast(title: "Could not change mic mute", symbol: "exclamationmark.triangle.fill", tone: .warning, force: true)
            return false
        }

        let micName = defaultInputDevice?.name ?? "Microphone"
        DeveloperEventLog.shared.record(
            .callControls,
            muted ? "Hardware mic muted" : "Hardware mic unmuted",
            detail: micName
        )

        if announceToast {
            showToast(
                title: muted ? "Mic Muted - \(micName)" : "Mic Live - \(micName)",
                symbol: muted ? "mic.slash.fill" : "mic.fill",
                tone: muted ? .error : .success
            )
        }
        ModuleRegistry.shared.notifyChanged()
        return true
    }

    @discardableResult
    func selectOutputDevice(_ device: AudioDeviceInfo) -> Bool {
        guard device.hasOutput else { return false }
        let ok = coreAudio.setDefaultOutputDevice(uid: device.uid)
        refreshAudioDevices()
        if ok {
            DeveloperEventLog.shared.record(.callControls, "Switched output device", detail: device.name)
            showToast(
                title: "Output -> \(device.name)",
                symbol: device.transport.symbolName(isInput: false),
                tone: .info
            )
        } else {
            showToast(title: "Could not switch output device", symbol: "exclamationmark.triangle.fill", tone: .warning, force: true)
        }
        return ok
    }

    @discardableResult
    func selectInputDevice(_ device: AudioDeviceInfo) -> Bool {
        guard device.hasInput else { return false }
        restoreTypingMuteIfNeeded(forceUnmuteCurrentDevice: true)
        let ok = coreAudio.setDefaultInputDevice(uid: device.uid)
        // Reconcile the temporary override with the device the user actually landed on: an explicit
        // Bluetooth pick must win until the headset disconnects, while picking a wired mic is an
        // explicit "back to stereo" that drops the bypass. A failed switch changes nothing.
        switch BluetoothMicLockPolicy.bypassActionAfterManualInputSelection(
            selectedUID: device.uid,
            selectedIsBluetooth: device.transport == .bluetooth,
            switchSucceeded: ok,
            guardEnabled: config.preventBluetoothMicSwitch,
            currentlyBypassed: bluetoothMicLock.bypassedUID != nil
        ) {
        case .arm(let uid):
            bluetoothMicLock.armBypass(bluetoothUID: uid)
        case .clear:
            bluetoothMicLock.clearBypass()
        case .unchanged:
            break
        }
        refreshAudioDevices()
        refreshPinnedBluetoothMicApps()
        if bluetoothMicLockState != bluetoothMicLock.state {
            bluetoothMicLockState = bluetoothMicLock.state
        }
        if ok {
            DeveloperEventLog.shared.record(.callControls, "Switched input device", detail: device.name)
            showToast(
                title: "Input -> \(device.name)",
                symbol: "mic.circle.fill",
                tone: .success
            )
        } else {
            showToast(title: "Could not switch input device", symbol: "exclamationmark.triangle.fill", tone: .warning, force: true)
        }
        return ok
    }

    func cycleOutputDevice() {
        let availableOutputs = outputDevices
        guard availableOutputs.count >= 2 else {
            showToast(
                title: availableOutputs.isEmpty ? "No output devices found" : "Only 1 output device connected",
                symbol: "speaker.slash",
                tone: .warning,
                force: true
            )
            return
        }

        let favoriteUIDs = config.favoriteOutputUIDs
        let favoriteOutputs = favoriteUIDs.compactMap { uid in
            availableOutputs.first(where: { $0.uid == uid })
        }

        let pool: [AudioDeviceInfo]
        let hintSuffix: String
        if favoriteOutputs.count >= 2 {
            pool = favoriteOutputs
            hintSuffix = ""
        } else if favoriteOutputs.count == 1,
                  let fav = favoriteOutputs.first,
                  defaultOutputDevice?.uid == fav.uid {
            showToast(title: "Star 2+ output devices to cycle", symbol: "star.circle", tone: .warning, force: true)
            return
        } else if favoriteOutputs.count == 1, let fav = favoriteOutputs.first {
            let ok = coreAudio.setDefaultOutputDevice(uid: fav.uid)
            refreshAudioDevices()
            if ok {
                DeveloperEventLog.shared.record(.callControls, "Switched to favorite output", detail: fav.name)
                showToast(title: "Output -> \(fav.name)", symbol: fav.transport.symbolName(isInput: false), tone: .info)
            }
            return
        } else {
            pool = availableOutputs
            hintSuffix = " (star favorites to narrow)"
        }

        let currentUID = defaultOutputDevice?.uid
        let nextDevice: AudioDeviceInfo
        if let currentUID, let idx = pool.firstIndex(where: { $0.uid == currentUID }) {
            nextDevice = pool[(idx + 1) % pool.count]
        } else {
            nextDevice = pool[0]
        }

        if coreAudio.setDefaultOutputDevice(uid: nextDevice.uid) {
            refreshAudioDevices()
            DeveloperEventLog.shared.record(.callControls, "Cycled output device", detail: nextDevice.name)
            showToast(
                title: "Output -> \(nextDevice.name)\(hintSuffix)",
                symbol: nextDevice.transport.symbolName(isInput: false),
                tone: .info
            )
        }
    }

    func toggleFavoriteOutput(_ uid: String) {
        var favs = ConfigManager.shared.config.callControls.favoriteOutputUIDs
        if let idx = favs.firstIndex(of: uid) {
            favs.remove(at: idx)
        } else {
            favs.append(uid)
        }
        ConfigManager.shared.config.callControls.favoriteOutputUIDs = favs
    }

    func toggleFavoriteInput(_ uid: String) {
        var favs = ConfigManager.shared.config.callControls.favoriteInputUIDs
        if let idx = favs.firstIndex(of: uid) {
            favs.remove(at: idx)
        } else {
            favs.append(uid)
        }
        ConfigManager.shared.config.callControls.favoriteInputUIDs = favs
    }

    func isAppRunning(for mapping: CallAppShortcutMapping) -> Bool {
        mapping.bundleIdentifiers.contains { candidate in
            runningAppBundleIDs.contains { $0.caseInsensitiveCompare(candidate) == .orderedSame }
        }
    }

    func resetMappingsToDefaults() {
        ConfigManager.shared.config.callControls.appShortcutMappings = CallAppShortcutMapping.defaults
        showToast(title: "Call app presets restored", symbol: "arrow.counterclockwise", tone: .success)
    }

    // MARK: - Private Handlers

    private func handleGlobalKeybindWithoutRelay(action: CallActionKind, passedThrough: Bool) {
        switch action {
        case .mic:
            if passedThrough,
               let target = currentTargetSummary(for: .mic),
               let pid = target.pid,
               PermissionsManager.shared.isAccessibilityGranted {
                lastCallRelayUptime = ProcessInfo.processInfo.systemUptime
                callAppInspectionQueue.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                    let observedPostToggle = CallShortcutRemapper.inspectCallAppMuteState(pid: pid)
                    Task { @MainActor [weak self] in
                        guard let self, self.isRunning, self.developerSimulation == nil else { return }
                        let nextMuted = observedPostToggle ?? !self.isInputMuted
                        self.callAppMutedState = nextMuted
                        if self.config.syncHardwareMuteWithAppMicToggle, self.defaultInputDevice != nil {
                            if self.hardwareInputMuted != nextMuted {
                                _ = self.setHardwareMicMuted(nextMuted, announceToast: false, ownedByToolbox: true)
                            } else {
                                self.updateEffectiveMuteState()
                            }
                        } else if self.defaultInputDevice != nil,
                                  Self.shouldClearOwnedHardwareMute(
                                      observedCallAppMuted: nextMuted,
                                      hardwareInputMuted: self.hardwareInputMuted,
                                      ownedByToolbox: self.hardwareMuteOwnedByToolbox
                                  ) {
                            _ = self.setHardwareMicMuted(false, announceToast: false)
                        } else {
                            self.updateEffectiveMuteState()
                        }
                        let title = "\(nextMuted ? "Mic Muted" : "Mic Live") · \(target.appName)"
                        self.lastRelayedActionLabel = "\(title) (Synced)"
                        self.showToast(
                            title: title,
                            symbol: nextMuted ? "mic.slash.fill" : "mic.fill",
                            tone: nextMuted ? .error : .success
                        )
                        self.scheduleCallAppMuteStateRefresh(pid: pid, appName: target.appName)
                    }
                }
                return
            }

            guard defaultInputDevice != nil else {
                showToast(title: "No input microphone available", symbol: "mic.slash", tone: .warning, force: true)
                return
            }
            let nextMuted = !hardwareInputMuted
            guard setHardwareMicMuted(
                nextMuted,
                announceToast: false,
                ownedByToolbox: Self.fallbackHardwareMuteIsToolboxOwned(
                    nextMuted: nextMuted,
                    isCallOrMediaActive: isCallOrMediaActive
                )
            ) else { return }
            let micName = defaultInputDevice?.name ?? "Microphone"
            let label = nextMuted ? "Mic Muted - \(micName)" : "Mic Live - \(micName)"
            lastRelayedActionLabel = passedThrough ? "\(label) (Synced)" : label
            showToast(
                title: label,
                symbol: nextMuted ? "mic.slash.fill" : "mic.fill",
                tone: nextMuted ? .error : .success
            )

        case .video:
            showVideoUnavailableToast()
        }
    }

    private func handleNativeAppMicShortcutPressed(mapping: CallAppShortcutMapping, pid: pid_t) {
        guard isRunning, developerSimulation == nil else { return }
        lastCallRelayUptime = ProcessInfo.processInfo.systemUptime
        scheduleCallAppMuteStateRefresh(
            pid: pid,
            appName: mapping.appName,
            requiredWindowTitleSubstring: mapping.requiredWindowTitleSubstring
        )
    }

    private func handleCallShortcutRelayed(
        action: CallActionKind,
        mapping: CallAppShortcutMapping,
        targetShortcut: ShortcutSpec,
        deliveredToCallApp: Bool,
        preRelayAppMuted: Bool?,
        preRelayAppVideoOn: Bool?,
        targetPID: pid_t?
    ) {
        if action == .mic {
            let wasPendingSmartUnmuteOnly = pendingSmartUnmuteOnly
            pendingSmartUnmuteOnly = false

            if !deliveredToCallApp {
                if wasPendingSmartUnmuteOnly {
                    let micName = defaultInputDevice?.name ?? "Microphone"
                    let title = "Mic Live - \(micName)"
                    lastRelayedActionLabel = title
                    DeveloperEventLog.shared.record(.callControls, title, detail: "\(mapping.appName) idle")
                    showToast(title: title, symbol: "mic.fill", tone: .success)
                    return
                }
                if config.overrideScope == .everywhere, defaultInputDevice != nil {
                    let nextMuted = !hardwareInputMuted
                    if setHardwareMicMuted(
                        nextMuted,
                        announceToast: false,
                        ownedByToolbox: Self.fallbackHardwareMuteIsToolboxOwned(
                            nextMuted: nextMuted,
                            isCallOrMediaActive: isCallOrMediaActive
                        )
                    ) {
                        let hwLabel = nextMuted ? "Mic Muted" : "Mic Live"
                        let title = "\(hwLabel) (\(mapping.appName) idle)"
                        lastRelayedActionLabel = title
                        DeveloperEventLog.shared.record(.callControls, title, detail: targetShortcut.displayString)
                        showToast(
                            title: title,
                            symbol: nextMuted ? "mic.slash.fill" : "mic.fill",
                            tone: nextMuted ? .error : .success
                        )
                        return
                    }
                }
                let note = "\(mapping.appName) mic is disabled until a call is active"
                lastRelayedActionLabel = note
                DeveloperEventLog.shared.record(.callControls, note)
                showToast(title: note, symbol: "mic.slash", tone: .warning, force: true)
                return
            }

            let targetMuted: Bool
            if let preMuted = preRelayAppMuted {
                targetMuted = !preMuted
            } else if let cached = callAppMutedState {
                targetMuted = !cached
            } else {
                targetMuted = !isInputMuted
            }

            lastCallRelayUptime = ProcessInfo.processInfo.systemUptime
            if preRelayAppMuted != nil, let pid = targetPID {
                let judgement = judgeCallApp(
                    pid: pid,
                    appName: mapping.appName,
                    controlsFound: true,
                    controlsReportMuted: preRelayAppMuted
                )
                if judgement.acceptsControls {
                    openCallAppSession(ownerPID: pid, appName: mapping.appName, ownerHasLiveMedia: judgement.mayOpen)
                }
            }
            callAppMutedState = targetMuted
            if config.syncHardwareMuteWithAppMicToggle && defaultInputDevice != nil {
                if hardwareInputMuted != targetMuted {
                    _ = setHardwareMicMuted(targetMuted, announceToast: false, ownedByToolbox: true)
                } else {
                    updateEffectiveMuteState()
                }
            } else {
                if !targetMuted && hardwareInputMuted && defaultInputDevice != nil {
                    _ = setHardwareMicMuted(false, announceToast: false)
                } else {
                    updateEffectiveMuteState()
                }
            }
            callRemapper.updateCallActivity(isCallOrMediaActive)
            syncCallAppPollTimer()

            let stateLabel = targetMuted ? "Mic Muted" : "Mic Live"
            let title = "\(stateLabel) · \(mapping.appName)"
            lastRelayedActionLabel = title
            DeveloperEventLog.shared.record(
                .callControls,
                title,
                detail: "\(targetShortcut.displayString) · preAX=\(preRelayAppMuted.map { $0 ? "muted" : "live" } ?? "unknown")"
            )
            showToast(
                title: title,
                symbol: targetMuted ? "mic.slash.fill" : "mic.fill",
                tone: targetMuted ? .error : .success
            )

            if let pid = targetPID ?? currentTargetSummary(for: .mic)?.pid {
                scheduleCallAppMuteStateRefresh(
                    pid: pid,
                    appName: mapping.appName,
                    requiredWindowTitleSubstring: mapping.requiredWindowTitleSubstring
                )
            }
            return
        }

        if !deliveredToCallApp {
            let note = "\(mapping.appName) \(action.label.lowercased()) is disabled until a call is active"
            lastRelayedActionLabel = note
            DeveloperEventLog.shared.record(.callControls, note)
            showToast(title: note, symbol: "video.slash", tone: .warning, force: true)
            return
        }

        let cachedVideoBefore = callAppVideoState
        let now = ProcessInfo.processInfo.systemUptime
        let expectedCameraOn = Self.planRelayedVideoState(
            preRelayAppVideoOn: preRelayAppVideoOn,
            cachedAppVideoOn: cachedVideoBefore,
            lastVideoRelayUptime: lastVideoRelayUptime,
            now: now,
            hardwareCameraActive: isCameraActive
        )
        callAppVideoState = expectedCameraOn
        lastVideoRelayUptime = now
        syncFloatingIndicator()
        let stateTitle = expectedCameraOn ? "Camera On · \(mapping.appName)" : "Camera Off · \(mapping.appName)"
        let label = "\(stateTitle) (\(targetShortcut.displayString))"
        lastRelayedActionLabel = label
        DeveloperEventLog.shared.record(
            .callControls,
            "Relayed Video shortcut",
            detail: "\(label) · preAX=\(preRelayAppVideoOn.map { $0 ? "on" : "off" } ?? "unknown") cached=\(cachedVideoBefore.map { $0 ? "on" : "off" } ?? "unknown")"
        )
        showToast(
            title: stateTitle,
            symbol: expectedCameraOn ? "video.fill" : "video.slash.fill",
            tone: expectedCameraOn ? .success : .error
        )
        // Refresh call-app AX state promptly so turning camera off keeps the floating pill
        // visible while the call session (e.g. Google Meet) remains open.
        pollActiveCallAppMuteState()
    }

    private func hasRunningTitleGatedCallBrowser() -> Bool {
        config.appShortcutMappings.contains { mapping in
            mapping.enabled
                && !(mapping.requiredWindowTitleSubstring ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && isAppRunning(for: mapping)
        }
    }

    private func syncCallAppPollTimer() {
        let shouldPoll = isRunning
            && PermissionsManager.shared.isAccessibilityGranted
            && developerSimulation == nil
            && (isMicStreamActive || isCameraActive || hasActiveCallAppSession || hasRunningTitleGatedCallBrowser())
        guard shouldPoll else {
            stopCallAppPollTimer()
            return
        }
        guard callAppPollTimer == nil else { return }
        pollActiveCallAppMuteState()
        let timer = Timer(timeInterval: 0.9, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollActiveCallAppMuteState()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        callAppPollTimer = timer
    }

    private func stopCallAppPollTimer() {
        callAppPollTimer?.invalidate()
        callAppPollTimer = nil
    }

    private func callAppPollCandidates() -> [CallAppPollCandidate] {
        var candidates: [CallAppPollCandidate] = []
        var seenKeys = Set<String>()
        // With no mic, camera or call session, only title-gated calls (Google Meet) are worth an
        // Accessibility scan. Scanning an idle native app such as Slack every poll mistook its stray
        // "Mute" buttons for a call, and keeps Electron apps' full Accessibility tree switched on.
        let allowNonGatedIdleCheck = isMicStreamActive || isCameraActive || hasActiveCallAppSession

        func add(pid: pid_t, bundleID: String?, appName: String, requiredTitle: String?) {
            let req = requiredTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
            let candidate = CallAppPollCandidate(
                pid: pid,
                bundleID: bundleID,
                appName: appName,
                requiredWindowTitleSubstring: (req ?? "").isEmpty ? nil : req
            )
            guard candidate.isTitleGated || allowNonGatedIdleCheck else { return }
            if seenKeys.insert("\(pid)::\(req ?? "")").inserted {
                candidates.append(candidate)
            }
        }

        if let summary = currentTargetSummary(for: .mic), let pid = summary.pid {
            add(
                pid: pid,
                bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
                appName: summary.appName,
                requiredTitle: mappingForTargetAppName(summary.appName)?.requiredWindowTitleSubstring
            )
        }

        let runningApps = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated && $0.bundleIdentifier != nil }
        for mapping in config.appShortcutMappings where mapping.enabled && !mapping.micShortcut.isEmpty {
            for app in runningApps where mapping.matches(bundleID: app.bundleIdentifier) {
                add(
                    pid: app.processIdentifier,
                    bundleID: app.bundleIdentifier,
                    appName: mapping.appName,
                    requiredTitle: mapping.requiredWindowTitleSubstring
                )
            }
        }
        return candidates
    }

    private func pollActiveCallAppMuteState() {
        guard isRunning, PermissionsManager.shared.isAccessibilityGranted, developerSimulation == nil else {
            return
        }
        let candidates = callAppPollCandidates()
        guard !candidates.isEmpty else {
            handlePollNoActiveCallControl()
            return
        }

        let sessionOwnerPID = hasActiveCallAppSession ? callAppSessionOwnerPID : nil
        let secondsSinceOwnerMedia = secondsSinceCallAppSessionOwnerMedia
        let cameraActive = isCameraActive
        callAppInspectionQueue.async { [weak self] in
            let streamActive = CoreAudioController.isDefaultInputRunningSomewhere()
            let micCaptures = CoreAudioController.activeInputProcessCaptures()
            // A live call (its own mic, camera, or a title-gated call) beats the owner's leftover
            // buttons, so a new Zoom call takes over from a Slack huddle that just ended.
            var liveMatch: (candidate: CallAppPollCandidate, isMuted: Bool?, isVideoOn: Bool?)? = nil
            var ownerMatch: (candidate: CallAppPollCandidate, isMuted: Bool?, isVideoOn: Bool?)? = nil
            var ignored: CallAppPollCandidate? = nil

            for candidate in candidates {
                if let needle = candidate.requiredWindowTitleSubstring {
                    let titles = CallShortcutRemapper.allWindowTitles(for: candidate.pid)
                    guard titles.contains(where: { $0.localizedCaseInsensitiveContains(needle) }) else {
                        continue
                    }
                }
                let inspected = CallShortcutRemapper.inspectCallAppStateAndVideo(
                    pid: candidate.pid,
                    requiredWindowTitleSubstring: candidate.requiredWindowTitleSubstring
                )
                guard inspected.hasActiveControl else { continue }
                let mayOpen = CallSessionEvidence.mayOpenSession(
                    passedWindowTitleGate: candidate.isTitleGated,
                    micAttribution: CallSessionEvidence.micAttribution(
                        candidatePID: candidate.pid,
                        candidateBundleID: candidate.bundleID,
                        captures: micCaptures
                    ),
                    isCameraActive: cameraActive
                )
                if mayOpen {
                    liveMatch = (candidate, inspected.isMuted, inspected.isVideoOn)
                    break
                }
                if ownerMatch == nil, CallSessionEvidence.ownerKeepsSession(
                    candidatePID: candidate.pid,
                    sessionOwnerPID: sessionOwnerPID,
                    reportsMicLive: inspected.isMuted == false,
                    secondsSinceOwnerMedia: secondsSinceOwnerMedia
                ) {
                    ownerMatch = (candidate, inspected.isMuted, inspected.isVideoOn)
                    continue
                }
                if ignored == nil { ignored = candidate }
            }
            let match = liveMatch ?? ownerMatch
            let matchHasLiveMedia = liveMatch != nil

            Task { @MainActor [weak self] in
                guard let self, self.isRunning, self.developerSimulation == nil else { return }
                if self.isMicStreamActive != streamActive {
                    self.isMicStreamActive = streamActive
                    self.callRemapper.updateCallActivity(self.isCallOrMediaActive)
                    // Which app captures the mic changed, so routing's per-app snapshots are stale.
                    self.callRemapper.refreshContextIfInstalled()
                }
                if let match {
                    let matched = match.candidate
                    let sessionChanged = self.openCallAppSession(
                        ownerPID: matched.pid,
                        appName: matched.appName,
                        ownerHasLiveMedia: matchHasLiveMedia
                    )
                    if sessionChanged {
                        self.callRemapper.updateCallActivity(self.isCallOrMediaActive)
                        self.callRemapper.refreshContextIfInstalled()
                    }
                    if let observed = match.isMuted {
                        self.applyObservedCallAppMuteState(observed, appName: matched.appName)
                    }
                    if let observedVideo = match.isVideoOn {
                        self.applyObservedCallAppVideoState(observedVideo, appName: matched.appName)
                    }
                    if sessionChanged && match.isMuted == nil && match.isVideoOn == nil {
                        self.syncFloatingIndicator()
                    }
                } else {
                    if let ignored { self.noteIgnoredCallControls(in: ignored) }
                    self.handlePollNoActiveCallControl()
                }
            }
        }
    }

    /// Marks a call session as live, owned by `ownerPID`. Returns whether the session (or its owner)
    /// just changed. `ownerHasLiveMedia` restarts the owner's grace period for button-only stretches.
    @discardableResult
    private func openCallAppSession(ownerPID: pid_t, appName: String, ownerHasLiveMedia: Bool) -> Bool {
        consecutiveNilCallAppPolls = 0
        let opened = !hasActiveCallAppSession
        let ownerChanged = callAppSessionOwnerPID != ownerPID
        if ownerChanged && !Self.isWithinVideoRelaySettleWindow(
            lastVideoRelayUptime: lastVideoRelayUptime,
            now: ProcessInfo.processInfo.systemUptime
        ) {
            callAppVideoState = nil
            lastVideoRelayUptime = 0
        }
        hasActiveCallAppSession = true
        callAppSessionOwnerPID = ownerPID
        if ownerHasLiveMedia {
            callAppSessionOwnerMediaUptime = ProcessInfo.processInfo.systemUptime
        } else if ownerChanged {
            callAppSessionOwnerMediaUptime = nil
        }
        syncRemapperCallSession()
        if opened {
            lastIgnoredCallControlsPID = nil
            DeveloperEventLog.shared.record(.callControls, "Call detected in \(appName)")
        } else if ownerChanged {
            DeveloperEventLog.shared.record(.callControls, "Call moved to \(appName)")
        }
        return opened || ownerChanged
    }

    private var secondsSinceCallAppSessionOwnerMedia: TimeInterval? {
        callAppSessionOwnerMediaUptime.map { ProcessInfo.processInfo.systemUptime - $0 }
    }

    /// How a call app looks right now, for user-triggered toggles (the background poll runs the same
    /// `CallSessionEvidence` checks). `hasLiveCall`: its own mic, camera, or a title-gated call, or it
    /// owns the live session. `acceptsControls`: buttons found in it (reporting `isMuted`) count.
    private func judgeCallApp(
        pid: pid_t,
        appName: String,
        controlsFound: Bool,
        controlsReportMuted isMuted: Bool?
    ) -> (hasLiveCall: Bool, mayOpen: Bool, acceptsControls: Bool) {
        let candidate = CallAppPollCandidate(
            pid: pid,
            bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
            appName: appName,
            requiredWindowTitleSubstring: mappingForTargetAppName(appName)?.requiredWindowTitleSubstring?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let mayOpen = CallSessionEvidence.mayOpenSession(
            passedWindowTitleGate: candidate.isTitleGated,
            micAttribution: CallSessionEvidence.micAttribution(
                candidatePID: pid,
                candidateBundleID: candidate.bundleID,
                captures: CoreAudioController.activeInputProcessCaptures()
            ),
            isCameraActive: isCameraActive
        )
        let sessionOwnerPID = hasActiveCallAppSession ? callAppSessionOwnerPID : nil
        let accepted = CallSessionEvidence.acceptsControls(
            candidatePID: pid,
            sessionOwnerPID: sessionOwnerPID,
            mayOpenSession: mayOpen,
            reportsMicLive: isMuted == false,
            secondsSinceOwnerMedia: secondsSinceCallAppSessionOwnerMedia
        )
        if controlsFound && !accepted { noteIgnoredCallControls(in: candidate) }
        return (mayOpen || sessionOwnerPID == pid, mayOpen, controlsFound && accepted)
    }

    /// Hands the call session's owner and the camera state to shortcut routing, so the mic shortcut
    /// only goes to an app that is actually in a call.
    private func syncRemapperCallSession() {
        callRemapper.updateCallSessionEvidence(
            ownerPID: hasActiveCallAppSession ? callAppSessionOwnerPID : nil,
            isCameraActive: isCameraActive
        )
    }

    private func noteIgnoredCallControls(in candidate: CallAppPollCandidate) {
        guard lastIgnoredCallControlsPID != candidate.pid else { return }
        lastIgnoredCallControlsPID = candidate.pid
        DeveloperEventLog.shared.record(
            .callControls,
            "Ignored call buttons in \(candidate.appName)",
            detail: "No call audio or camera from this app"
        )
    }

    private func handlePollNoActiveCallControl() {
        consecutiveNilCallAppPolls += 1
        guard consecutiveNilCallAppPolls >= 2 else { return }
        let changed = hasActiveCallAppSession
        hasActiveCallAppSession = false
        callAppSessionOwnerPID = nil
        callAppSessionOwnerMediaUptime = nil
        syncRemapperCallSession()
        if !isMicStreamActive && !isCameraActive && callAppMutedState != nil {
            callAppMutedState = nil
        }
        if !isMicStreamActive && !isCameraActive {
            if callAppVideoState != nil { callAppVideoState = nil }
            lastVideoRelayUptime = 0
            hardwareMuteOwnedByToolbox = false
        }
        if changed {
            if callAppVideoState != nil { callAppVideoState = nil }
            lastVideoRelayUptime = 0
            callRemapper.updateCallActivity(isCallOrMediaActive)
        }
        updateEffectiveMuteState()
        syncCallAppPollTimer()
    }

    private func scheduleCallAppMuteStateRefresh(
        pid: pid_t,
        appName: String,
        requiredWindowTitleSubstring: String? = nil
    ) {
        for delay in [0.18, 0.48] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.isRunning, self.developerSimulation == nil else { return }
                self.callAppInspectionQueue.async { [weak self] in
                    let observed = CallShortcutRemapper.inspectCallAppMuteState(
                        pid: pid,
                        requiredWindowTitleSubstring: requiredWindowTitleSubstring
                    )
                    Task { @MainActor [weak self] in
                        self?.applyObservedCallAppMuteState(observed, appName: appName)
                    }
                }
            }
        }
    }

    struct ObservedCallMutePlan: Equatable, Sendable {
        let adoptCallAppMuted: Bool
        let hardwareMuteTarget: Bool?
        let announceHardwareSyncLog: Bool
    }

    struct SmartMicTogglePlan: Equatable, Sendable {
        let nextMuted: Bool
        let shouldRelayToCallApp: Bool
        let hardwareMuteTarget: Bool?
        let hardwareFallbackOwned: Bool
        let clearTypingMute: Bool
    }

    /// Explicit toggle direction honors the visible effective mute state. Relay to the call app only
    /// when its state actually needs to change; unknown app state only receives an explicit mute.
    static func planSmartMicToggle(
        hasCallAppTarget: Bool,
        knownCallAppMuted: Bool?,
        effectiveMuted: Bool,
        hardwareInputMuted: Bool,
        isTypingMuted: Bool,
        defaultInputAvailable: Bool
    ) -> SmartMicTogglePlan {
        if !hasCallAppTarget {
            let nextMuted = !hardwareInputMuted
            let canSetHardware = defaultInputAvailable && nextMuted != hardwareInputMuted
            return SmartMicTogglePlan(
                nextMuted: nextMuted,
                shouldRelayToCallApp: false,
                hardwareMuteTarget: canSetHardware ? nextMuted : nil,
                hardwareFallbackOwned: nextMuted && canSetHardware,
                clearTypingMute: false
            )
        }
        let nextMuted = !effectiveMuted
        let clearHardware = !nextMuted && hardwareInputMuted && defaultInputAvailable
        let clearTyping = !nextMuted && isTypingMuted
        let shouldRelay: Bool
        if let knownCallAppMuted {
            shouldRelay = knownCallAppMuted != nextMuted
        } else {
            shouldRelay = nextMuted
        }
        return SmartMicTogglePlan(
            nextMuted: nextMuted,
            shouldRelayToCallApp: shouldRelay,
            hardwareMuteTarget: clearHardware ? false : nil,
            hardwareFallbackOwned: false,
            clearTypingMute: clearTyping
        )
    }

    /// Clear a hardware mute only when a call app reports live and Toolbox itself applied that mute.
    /// A deliberate user/OS hardware mute is left alone.
    static func shouldClearOwnedHardwareMute(
        observedCallAppMuted: Bool?,
        hardwareInputMuted: Bool,
        ownedByToolbox: Bool
    ) -> Bool {
        observedCallAppMuted == false && hardwareInputMuted && ownedByToolbox
    }

    /// Hardware fallback mutes are only Toolbox-owned during active call/media activity, so a
    /// deliberate pre-call mic mute is not auto-cleared when a live call starts later.
    static func fallbackHardwareMuteIsToolboxOwned(
        nextMuted: Bool,
        isCallOrMediaActive: Bool
    ) -> Bool {
        nextMuted && isCallOrMediaActive
    }

    static let videoRelaySettleWindow: TimeInterval = 1.2

    static func isWithinVideoRelaySettleWindow(
        lastVideoRelayUptime: TimeInterval,
        now: TimeInterval
    ) -> Bool {
        guard lastVideoRelayUptime > 0 else { return false }
        let elapsed = now - lastVideoRelayUptime
        return elapsed >= 0 && elapsed < videoRelaySettleWindow
    }

    static func planRelayedVideoState(
        preRelayAppVideoOn: Bool?,
        cachedAppVideoOn: Bool?,
        lastVideoRelayUptime: TimeInterval,
        now: TimeInterval,
        hardwareCameraActive: Bool
    ) -> Bool {
        if let cached = cachedAppVideoOn,
           isWithinVideoRelaySettleWindow(lastVideoRelayUptime: lastVideoRelayUptime, now: now) {
            return !cached
        }
        if let preRelay = preRelayAppVideoOn {
            return !preRelay
        }
        if let cached = cachedAppVideoOn {
            return !cached
        }
        return !hardwareCameraActive
    }

    static func planObservedCallMuteSync(
        observedMuted: Bool?,
        previousCallAppMuted: Bool?,
        hardwareInputMuted: Bool,
        syncHardwareWithApp: Bool,
        isTypingMuted: Bool,
        withinPostRelaySettleWindow: Bool,
        defaultInputAvailable: Bool
    ) -> ObservedCallMutePlan? {
        guard let observedMuted else { return nil }
        if withinPostRelaySettleWindow,
           let prev = previousCallAppMuted,
           prev != observedMuted {
            return nil
        }
        let hardwareTarget: Bool? = {
            guard syncHardwareWithApp, !isTypingMuted, defaultInputAvailable else {
                return nil
            }
            return hardwareInputMuted != observedMuted ? observedMuted : nil
        }()
        let shouldLog = (hardwareTarget != nil) && (previousCallAppMuted == nil || previousCallAppMuted != observedMuted)
        return ObservedCallMutePlan(
            adoptCallAppMuted: observedMuted,
            hardwareMuteTarget: hardwareTarget,
            announceHardwareSyncLog: shouldLog
        )
    }

    private func applyObservedCallAppMuteState(_ observedMuted: Bool?, appName: String?) {
        guard isRunning, isCallOrMediaActive, developerSimulation == nil else {
            return
        }
        let elapsedSinceRelay = ProcessInfo.processInfo.systemUptime - lastCallRelayUptime
        guard let plan = Self.planObservedCallMuteSync(
            observedMuted: observedMuted,
            previousCallAppMuted: callAppMutedState,
            hardwareInputMuted: hardwareInputMuted,
            syncHardwareWithApp: config.syncHardwareMuteWithAppMicToggle,
            isTypingMuted: isTypingMuted,
            withinPostRelaySettleWindow: elapsedSinceRelay < 0.42,
            defaultInputAvailable: defaultInputDevice != nil
        ) else {
            return
        }

        callAppMutedState = plan.adoptCallAppMuted
        let clearOwnedFallback = Self.shouldClearOwnedHardwareMute(
            observedCallAppMuted: observedMuted,
            hardwareInputMuted: hardwareInputMuted,
            ownedByToolbox: hardwareMuteOwnedByToolbox
        )
        if let hardwareTarget = plan.hardwareMuteTarget {
            if hardwareTarget == false && hardwareInputMuted && !hardwareMuteOwnedByToolbox {
                // Deliberate user/OS hardware mute: keep it and only reflect the app state.
                updateEffectiveMuteState()
                return
            }
            _ = setHardwareMicMuted(hardwareTarget, announceToast: false, ownedByToolbox: true)
            if plan.announceHardwareSyncLog {
                DeveloperEventLog.shared.record(
                    .callControls,
                    hardwareTarget ? "Synced hardware mic to app mute" : "Synced hardware mic to app live",
                    detail: appName
                )
            }
            return
        }
        if clearOwnedFallback {
            _ = setHardwareMicMuted(false, announceToast: false)
            DeveloperEventLog.shared.record(
                .callControls,
                "Cleared fallback mic mute",
                detail: appName ?? "Call app"
            )
            updateEffectiveMuteState()
            return
        }
        updateEffectiveMuteState()
    }

    private func applyObservedCallAppVideoState(_ observedVideoOn: Bool?, appName: String?) {
        guard isRunning, isCallOrMediaActive, developerSimulation == nil else {
            return
        }
        guard let observedVideoOn else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard !Self.isWithinVideoRelaySettleWindow(
            lastVideoRelayUptime: lastVideoRelayUptime,
            now: now
        ) else {
            return
        }
        if callAppVideoState != observedVideoOn {
            callAppVideoState = observedVideoOn
            DeveloperEventLog.shared.record(
                .callControls,
                observedVideoOn ? "Camera on in call app" : "Camera off in call app",
                detail: appName ?? "Call app"
            )
        }
        syncFloatingIndicator()
    }

    private func applyTypingMute(_ shouldMute: Bool) {
        guard config.enabled && appEnabled && config.autoMuteWhileTyping else {
            if isTypingMuted {
                isTypingMuted = false
                _ = coreAudio.setDefaultInputMuted(false)
                refreshAudioDevices()
            }
            return
        }

        if shouldMute {
            guard !typingGuard.isManuallyMuted else { return }
            if coreAudio.setDefaultInputMuted(true) {
                isTypingMuted = true
                refreshAudioDevices()
                DeveloperEventLog.shared.record(.callControls, "Typing guard muted microphone")
            }
        } else {
            guard isTypingMuted && !typingGuard.isManuallyMuted else { return }
            isTypingMuted = false
            _ = coreAudio.setDefaultInputMuted(false)
            refreshAudioDevices()
            DeveloperEventLog.shared.record(.callControls, "Typing guard restored microphone")
        }
        ModuleRegistry.shared.notifyChanged()
    }

    private func restoreTypingMuteIfNeeded(forceUnmuteCurrentDevice: Bool) {
        let shouldRestore = typingGuard.restoreIfTypingMuted() || isTypingMuted
        isTypingMuted = false
        if shouldRestore && forceUnmuteCurrentDevice {
            _ = coreAudio.setDefaultInputMuted(false)
            hardwareInputMuted = coreAudio.currentInputMuteState()
            DeveloperEventLog.shared.record(.callControls, "Restored mic from typing mute")
        }
        updateEffectiveMuteState()
    }

    private func showToast(
        title: String,
        subtitle: String? = nil,
        symbol: String,
        tone: HUDToastTone,
        action: HUDToastAction? = nil,
        force: Bool = false
    ) {
        guard force || config.showToasts else { return }
        HUDToast.shared.show(title: title, subtitle: subtitle, symbol: symbol, tone: tone, action: action)
    }

    // MARK: - App Running Status Tracking

    private func installAppLifecycleObservers() {
        removeAppLifecycleObservers()
        let nc = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification
        ]
        for name in names {
            let obs = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshRunningApplications()
                }
            }
            appLifecycleObservers.append(obs)
        }
    }

    private func removeAppLifecycleObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in appLifecycleObservers {
            nc.removeObserver(obs)
        }
        appLifecycleObservers.removeAll()
    }

    func refreshRunningApplications() {
        runningAppBundleIDs = Set(
            NSWorkspace.shared.runningApplications.compactMap { app in
                app.isTerminated ? nil : app.bundleIdentifier
            }
        )
        let wantsRemapper = (!config.micShortcut.isEmpty || !config.videoShortcut.isEmpty)
            && (config.overrideScope == .everywhere || config.appShortcutMappings.contains(where: \.enabled))
        if isRunning, appEnabled, config.enabled, developerSimulation == nil,
           wantsRemapper, PermissionsManager.shared.isAccessibilityGranted,
           !callRemapper.isInstalled {
            // A tap install can miss the first launch (e.g. Accessibility granted just after start).
            // Retrying on app activation keeps the global shortcut alive without a config change.
            syncCallShortcutRemapper()
        }
        syncCallAppPollTimer()
        syncFloatingIndicator()
    }
}
