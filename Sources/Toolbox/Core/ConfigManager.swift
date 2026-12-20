import Foundation
import Combine
import CoreGraphics

struct ToolboxConfig: Codable, Equatable, Sendable {
    private enum LegacyCodingKeys: String, CodingKey {
        case audioGuard
        case windowSnapping
    }

    var schemaVersion: Int = 22
    var general: GeneralConfig = GeneralConfig()
    var dockMinimize: DockMinimizeConfig = DockMinimizeConfig()
    var clipboard: ClipboardConfig = ClipboardConfig()
    var portKiller: PortKillerConfig = PortKillerConfig()
    var screenOCR: ScreenOCRConfig = ScreenOCRConfig()
    var keepAwake: KeepAwakeConfig = KeepAwakeConfig()
    var cleanLock: CleanLockConfig = CleanLockConfig()
    var customCommands: CustomCommandsConfig = CustomCommandsConfig()
    var scrollDirection: ScrollDirectionConfig = ScrollDirectionConfig()
    var callControls: CallControlsConfig = CallControlsConfig()
    var windowSnapper: WindowSnapperConfig = WindowSnapperConfig()
    var finderEnhancer: FinderEnhancerConfig = FinderEnhancerConfig()
    var windowSwitcher: WindowSwitcherConfig = WindowSwitcherConfig()
    var hyperKey: HyperKeyConfig = HyperKeyConfig()
    var quickScreenshot: QuickScreenshotConfig = QuickScreenshotConfig()
    var imageCompressor: ImageCompressorConfig = ImageCompressorConfig()
    var extensions: [String: JSONValue] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedSchema = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 6
        general = try c.decodeIfPresent(GeneralConfig.self, forKey: .general) ?? GeneralConfig()
        if decodedSchema < 21 {
            // v20 → v21: default-hide background/shortcut-driven modules from the status bar menu.
            // Only untouched configs (default order + no explicit hidden modules) are migrated;
            // users who customized their layout keep their choice.
            if general.menuBarHiddenModules.isEmpty
                && general.menuBarModuleOrder == GeneralConfig.defaultMenuBarModuleOrder {
                general.menuBarHiddenModules = GeneralConfig.defaultHiddenMenuBarModules
            }
        }
        if decodedSchema < 22 {
            // v21 → v22: un-hide Keep Awake from the status bar menu. Its persistent
            // toggle is a primary control now, not just an on-demand quick action.
            // Only untouched layouts are migrated (same rule as the v21 migration):
            // users who customized their layout keep their choice.
            if general.menuBarModuleOrder == GeneralConfig.defaultMenuBarModuleOrder
                && general.menuBarHiddenModules == GeneralConfig.legacyDefaultHiddenMenuBarModules {
                general.menuBarHiddenModules.removeAll { $0 == "keep_awake" }
            }
        }
        dockMinimize = try c.decodeIfPresent(DockMinimizeConfig.self, forKey: .dockMinimize) ?? DockMinimizeConfig()
        clipboard = try c.decodeIfPresent(ClipboardConfig.self, forKey: .clipboard) ?? ClipboardConfig()
        portKiller = try c.decodeIfPresent(PortKillerConfig.self, forKey: .portKiller) ?? PortKillerConfig()
        screenOCR = try c.decodeIfPresent(ScreenOCRConfig.self, forKey: .screenOCR) ?? ScreenOCRConfig()
        keepAwake = try c.decodeIfPresent(KeepAwakeConfig.self, forKey: .keepAwake) ?? KeepAwakeConfig()
        cleanLock = try c.decodeIfPresent(CleanLockConfig.self, forKey: .cleanLock) ?? CleanLockConfig()
        customCommands = try c.decodeIfPresent(CustomCommandsConfig.self, forKey: .customCommands) ?? CustomCommandsConfig()
        scrollDirection = try c.decodeIfPresent(ScrollDirectionConfig.self, forKey: .scrollDirection) ?? ScrollDirectionConfig()

        let legacyContainer = try decoder.container(keyedBy: LegacyCodingKeys.self)
        var decodedCallControls = try c.decodeIfPresent(CallControlsConfig.self, forKey: .callControls)
            ?? legacyContainer.decodeIfPresent(CallControlsConfig.self, forKey: .audioGuard)
            ?? CallControlsConfig()
        if decodedSchema < 7 {
            if decodedCallControls.overrideScope == .activeCallAppOnly {
                decodedCallControls.overrideScope = .everywhere
            }
            for idx in decodedCallControls.appShortcutMappings.indices where decodedCallControls.appShortcutMappings[idx].id == "facetime" {
                decodedCallControls.appShortcutMappings[idx].allowBriefFocusRestore = true
            }
        }
        if decodedSchema < 8 {
            decodedCallControls.showFloatingPillOnlyDuringCalls = true
        }
        schemaVersion = max(decodedSchema, 22)
        callControls = decodedCallControls
        windowSnapper = try c.decodeIfPresent(WindowSnapperConfig.self, forKey: .windowSnapper)
            ?? legacyContainer.decodeIfPresent(WindowSnapperConfig.self, forKey: .windowSnapping)
            ?? WindowSnapperConfig()
        finderEnhancer = try c.decodeIfPresent(FinderEnhancerConfig.self, forKey: .finderEnhancer) ?? FinderEnhancerConfig()
        windowSwitcher = try c.decodeIfPresent(WindowSwitcherConfig.self, forKey: .windowSwitcher) ?? WindowSwitcherConfig()
        hyperKey = try c.decodeIfPresent(HyperKeyConfig.self, forKey: .hyperKey) ?? HyperKeyConfig()
        quickScreenshot = try c.decodeIfPresent(QuickScreenshotConfig.self, forKey: .quickScreenshot) ?? QuickScreenshotConfig()
        imageCompressor = try c.decodeIfPresent(ImageCompressorConfig.self, forKey: .imageCompressor) ?? ImageCompressorConfig()
        extensions = try c.decodeIfPresent([String: JSONValue].self, forKey: .extensions) ?? [:]
    }

    /// Returns `true` when two configs are identical for all runtime module and
    /// app-presence behaviors (ignoring purely visual preferences: Dashboard layout,
    /// text size, icons, toast look, and dismissed tips).
    func runtimeBehaviorEquals(_ other: ToolboxConfig) -> Bool {
        var lhs = self
        var rhs = other
        lhs.general.showModuleCardDetails = true
        rhs.general.showModuleCardDetails = true
        lhs.general.textSize = .standard
        rhs.general.textSize = .standard
        lhs.general.appIconPreset = .toyoRed
        rhs.general.appIconPreset = .toyoRed
        lhs.general.appIconInlayStyle = .gold
        rhs.general.appIconInlayStyle = .gold
        lhs.general.appIconFollowsAppearance = false
        rhs.general.appIconFollowsAppearance = false
        lhs.general.menuBarIconStyle = .gearSpanner
        rhs.general.menuBarIconStyle = .gearSpanner
        lhs.general.hyperKeyTipDismissed = false
        rhs.general.hyperKeyTipDismissed = false
        lhs.general.toastStyle = .glass
        rhs.general.toastStyle = .glass
        lhs.general.toastPlacement = .high
        rhs.general.toastPlacement = .high
        lhs.general.toastIslandWithoutNotch = .topOfScreen
        rhs.general.toastIslandWithoutNotch = .topOfScreen
        lhs.general.toastAllDisplays = true
        rhs.general.toastAllDisplays = true
        return lhs == rhs
    }
}

@MainActor
final class ConfigManager: ObservableObject {
    static let shared = ConfigManager()

    @Published var config: ToolboxConfig {
        didSet {
            guard !isReloadingFromDisk else { return }
            saveToDisk()
            onConfigChanged?(config)
        }
    }

    @Published private(set) var lastConfigError: String?
    @Published private(set) var lastReloadedAt: Date = Date()

    var onConfigChanged: ((ToolboxConfig) -> Void)?
    let configURL: URL

    private var fileMonitorSource: DispatchSourceFileSystemObject?
    private var fileDescriptor: Int32 = -1
    private var isReloadingFromDisk = false

    private init() {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let isDiagnosticMode = CommandLine.arguments.contains("--self-test") || CommandLine.arguments.contains("--snapshot-ui")
        let dir: URL
        if let overridePath = ProcessInfo.processInfo.environment["TOOLBOX_CONFIG_DIR"], !overridePath.isEmpty {
            dir = URL(fileURLWithPath: overridePath, isDirectory: true)
        } else if isDiagnosticMode {
            dir = fm.temporaryDirectory.appendingPathComponent("toolbox-isolated-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        } else {
            dir = home.appendingPathComponent(".config/toolbox", isDirectory: true)
        }
        self.configURL = dir.appendingPathComponent("config.json")
        self.config = ToolboxConfig()

        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        if !isDiagnosticMode && ProcessInfo.processInfo.environment["TOOLBOX_CONFIG_DIR"] == nil {
            // Seamless one-time migration from legacy ~/.config/tuner/
            let legacyDir = home.appendingPathComponent(".config/tuner", isDirectory: true)
            for filename in ["config.json", "pinned_clipboard.json"] {
                let legacyFile = legacyDir.appendingPathComponent(filename)
                let newFile = dir.appendingPathComponent(filename)
                if fm.fileExists(atPath: legacyFile.path) && !fm.fileExists(atPath: newFile.path) {
                    try? fm.copyItem(at: legacyFile, to: newFile)
                }
            }
        }

        loadFromDisk()
        if !isDiagnosticMode {
            startWatchingFile()
        }
    }

    func loadFromDisk(onlyIfChanged: Bool = false) {
        guard FileManager.default.fileExists(atPath: configURL.path) else {
            saveToDisk()
            return
        }

        do {
            let data = try Data(contentsOf: configURL)
            let rawSchemaVersion = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["schemaVersion"] as? Int ?? 0
            let decoded = try JSONDecoder().decode(ToolboxConfig.self, from: data)
            if onlyIfChanged && decoded == self.config && rawSchemaVersion >= decoded.schemaVersion {
                return
            }
            isReloadingFromDisk = true
            self.config = decoded
            isReloadingFromDisk = false
            if rawSchemaVersion < decoded.schemaVersion {
                saveToDisk()
            }
            lastConfigError = nil
            lastReloadedAt = Date()
            DeveloperEventLog.shared.record(.config, "Reloaded config.json from disk")
            onConfigChanged?(decoded)
        } catch {
            lastConfigError = "Invalid config.json: \(error.localizedDescription)"
            NSLog("Toolbox: \(lastConfigError ?? "")")
        }
    }

    func saveToDisk() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(config)
            try data.write(to: configURL, options: .atomic)
            lastConfigError = nil
            lastReloadedAt = Date()
            DeveloperEventLog.shared.record(.config, "Saved config.json")
        } catch {
            lastConfigError = "Failed to save config.json: \(error.localizedDescription)"
            NSLog("Toolbox: \(lastConfigError ?? "")")
        }
    }

    func formattedJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(config),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }

    @discardableResult
    func applyRawJSON(_ jsonText: String) -> Bool {
        guard let data = jsonText.data(using: .utf8) else {
            lastConfigError = "Config text is not valid UTF-8."
            return false
        }
        do {
            let decoded = try JSONDecoder().decode(ToolboxConfig.self, from: data)
            lastConfigError = nil
            self.config = decoded
            return true
        } catch {
            lastConfigError = "JSON error: \(error.localizedDescription)"
            return false
        }
    }

    func resetToDefaults() {
        config = ToolboxConfig()
    }

    /// Replaces the user's home directory prefix with `~` only on full path-component boundaries.
    nonisolated static func compactHomePath(
        _ path: String,
        home: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> String {
        let normalizedHome = home.hasSuffix("/") && home.count > 1 ? String(home.dropLast()) : home
        if path == normalizedHome {
            return "~"
        }
        if path.hasPrefix(normalizedHome + "/") {
            return "~" + String(path.dropFirst(normalizedHome.count))
        }
        return path
    }

    private func startWatchingFile() {
        fileDescriptor = open(configURL.path, O_EVTONLY)
        guard fileDescriptor >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fileDescriptor,
            eventMask: [.write, .rename, .delete],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.loadFromDisk(onlyIfChanged: true)
            self.fileMonitorSource?.cancel()
            self.startWatchingFile()
        }
        source.setCancelHandler { [fd = fileDescriptor] in
            if fd >= 0 { close(fd) }
        }
        source.resume()
        fileMonitorSource = source
    }
}
