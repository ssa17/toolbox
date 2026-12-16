import Foundation
import CoreGraphics

enum DisplayConnectMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case systemDefault = "system_default"
    case alwaysExtend = "always_extend"
    case alwaysMirror = "always_mirror"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .systemDefault: return "System Default"
        case .alwaysExtend: return "Always Extend"
        case .alwaysMirror: return "Always Mirror"
        }
    }

    /// Compact segmented-control label for the Profiles tab.
    var shortLabel: String {
        switch self {
        case .systemDefault: return "macOS Default"
        case .alwaysExtend: return "Extend"
        case .alwaysMirror: return "Mirror"
        }
    }

    var explanation: String {
        switch self {
        case .systemDefault:
            return "Keep macOS's own extend or mirror setting."
        case .alwaysExtend:
            return "Give each new display its own space."
        case .alwaysMirror:
            return "Mirror new displays to your main screen."
        }
    }
}

enum ProfileDisplayRole: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case main = "main"
    case external1 = "external_1"
    case external2 = "external_2"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .main: return "Main Display"
        case .external1: return "External 1"
        case .external2: return "External 2"
        }
    }

    var shortLabel: String {
        switch self {
        case .main: return "Main"
        case .external1: return "External 1"
        case .external2: return "External 2"
        }
    }

    var targetDisplay: ProfileTargetDisplay {
        switch self {
        case .main: return .main
        case .external1: return .externalSlot(0)
        case .external2: return .externalSlot(1)
        }
    }

    static func roles(forDisplayCount count: Int) -> [ProfileDisplayRole] {
        switch count {
        case ...1: return [.main]
        case 2: return [.main, .external1]
        default: return [.main, .external1, .external2]
        }
    }
}

enum ProfileTargetDisplay: Codable, Equatable, Hashable, Sendable {
    case main
    case anyExternal
    case externalSlot(Int)
    case specific(DisplaySignature)

    var label: String {
        switch self {
        case .main: return "Main Display"
        case .anyExternal: return "Any External Display"
        case .externalSlot(let idx): return "External \(idx + 1)"
        case .specific(let sig): return sig.localizedName
        }
    }
}

enum ProfileWindowPolicy: Codable, Equatable, Hashable, Sendable {
    case frontmost
    case largest
    case titleContains(String)
    case allTiledInZone

    var label: String {
        switch self {
        case .frontmost: return "Frontmost Window"
        case .largest: return "Largest Window"
        case .titleContains(let query): return "Title Contains '\(query)'"
        case .allTiledInZone: return "All Windows Tiled"
        }
    }
}

enum ProfileDisconnectedFallback: String, Codable, CaseIterable, Identifiable, Sendable {
    case moveToMainDisplay = "move_to_main"
    case moveToNextAvailableDisplay = "move_to_next"
    case skipRule = "skip"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .moveToMainDisplay: return "Move to Main Display"
        case .moveToNextAvailableDisplay: return "Move to Next Available"
        case .skipRule: return "Skip Rule"
        }
    }
}

enum DisplayTopologyTriggerMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case off = "off"
    case askViaHUD = "ask_via_hud"
    case autoApply = "auto_apply"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Manual Only"
        case .askViaHUD: return "Prompt via HUD"
        case .autoApply: return "Auto-Apply"
        }
    }
}

struct ProfileAppRule: Codable, Equatable, Identifiable, Hashable, Sendable {
    var id: String = UUID().uuidString
    var bundleIdentifier: String
    var appName: String
    var enabled: Bool = true
    var targetDisplay: ProfileTargetDisplay = .main
    var targetZoneID: String
    var fallbackRect: NormalizedRect? = nil
    var windowPolicy: ProfileWindowPolicy = .frontmost
    var launchIfNotRunning: Bool = true
    var autoPlaceNewWindowsWhileActive: Bool = false

    init(
        id: String = UUID().uuidString,
        bundleIdentifier: String,
        appName: String,
        enabled: Bool = true,
        targetDisplay: ProfileTargetDisplay = .main,
        targetZoneID: String,
        fallbackRect: NormalizedRect? = nil,
        windowPolicy: ProfileWindowPolicy = .frontmost,
        launchIfNotRunning: Bool = true,
        autoPlaceNewWindowsWhileActive: Bool = false
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.enabled = enabled
        self.targetDisplay = targetDisplay
        self.targetZoneID = targetZoneID
        self.fallbackRect = fallbackRect
        self.windowPolicy = windowPolicy
        self.launchIfNotRunning = launchIfNotRunning
        self.autoPlaceNewWindowsWhileActive = autoPlaceNewWindowsWhileActive
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        bundleIdentifier = try c.decodeIfPresent(String.self, forKey: .bundleIdentifier) ?? ""
        appName = try c.decodeIfPresent(String.self, forKey: .appName) ?? "Application"
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        targetDisplay = try c.decodeIfPresent(ProfileTargetDisplay.self, forKey: .targetDisplay) ?? .main
        targetZoneID = try c.decodeIfPresent(String.self, forKey: .targetZoneID) ?? "cell:0:0"
        fallbackRect = try c.decodeIfPresent(NormalizedRect.self, forKey: .fallbackRect)
        windowPolicy = try c.decodeIfPresent(ProfileWindowPolicy.self, forKey: .windowPolicy) ?? .frontmost
        launchIfNotRunning = try c.decodeIfPresent(Bool.self, forKey: .launchIfNotRunning) ?? true
        autoPlaceNewWindowsWhileActive = try c.decodeIfPresent(Bool.self, forKey: .autoPlaceNewWindowsWhileActive) ?? false
    }
}

struct ProfileDisplaySlotLayout: Codable, Equatable, Hashable, Sendable {
    var role: ProfileDisplayRole
    var presetID: String = DisplayPresetKind.halves.rawValue
    var division: DisplayDivision = DisplayDivision()
    var customZones: [ZoneDefinition] = []
    var outerMarginPoints: Double? = nil
    var innerGapPoints: Double? = nil

    init(
        role: ProfileDisplayRole,
        presetID: String = DisplayPresetKind.halves.rawValue,
        division: DisplayDivision = DisplayDivision(),
        customZones: [ZoneDefinition] = [],
        outerMarginPoints: Double? = nil,
        innerGapPoints: Double? = nil
    ) {
        self.role = role
        self.presetID = presetID
        self.division = division
        self.customZones = customZones
        self.outerMarginPoints = outerMarginPoints
        self.innerGapPoints = innerGapPoints
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        role = try c.decodeIfPresent(ProfileDisplayRole.self, forKey: .role) ?? .main
        presetID = try c.decodeIfPresent(String.self, forKey: .presetID) ?? DisplayPresetKind.halves.rawValue
        division = try c.decodeIfPresent(DisplayDivision.self, forKey: .division) ?? DisplayDivision()
        customZones = try c.decodeIfPresent([ZoneDefinition].self, forKey: .customZones) ?? []
        outerMarginPoints = try c.decodeIfPresent(Double.self, forKey: .outerMarginPoints)
        innerGapPoints = try c.decodeIfPresent(Double.self, forKey: .innerGapPoints)
    }

    var presetKind: DisplayPresetKind {
        DisplayPresetKind(rawValue: presetID) ?? .custom
    }

    var hasCustomDividerProportions: Bool {
        let base = presetKind.defaultDivision
        return !Self.normalizedWeightsEqual(division.columnWeights, base.columnWeights)
            || !Self.normalizedWeightsEqual(division.rowWeights, base.rowWeights)
    }

    func asDisplayLayoutConfig(for signature: DisplaySignature) -> DisplayLayoutConfig {
        DisplayLayoutConfig(
            id: "slot-\(role.rawValue)-\(signature.stableStorageKey)",
            display: signature,
            presetID: presetID,
            division: division,
            customZones: customZones,
            outerMarginPoints: outerMarginPoints,
            innerGapPoints: innerGapPoints
        )
    }

    private static func normalizedWeightsEqual(_ lhs: [Double], _ rhs: [Double], tolerance: Double = 0.01) -> Bool {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return false }
        let lhsSafe = lhs.map { max(0.05, $0) }
        let rhsSafe = rhs.map { max(0.05, $0) }
        let lhsSum = lhsSafe.reduce(0, +)
        let rhsSum = rhsSafe.reduce(0, +)
        guard lhsSum > 0, rhsSum > 0 else { return false }
        for (a, b) in zip(lhsSafe, rhsSafe) {
            if abs((a / lhsSum) - (b / rhsSum)) > tolerance {
                return false
            }
        }
        return true
    }
}

struct ProfileDisplayVariant: Codable, Equatable, Identifiable, Hashable, Sendable {
    var displayCount: Int
    var slotLayouts: [ProfileDisplaySlotLayout] = []
    var appRules: [ProfileAppRule] = []

    var id: Int { displayCount }

    init(
        displayCount: Int,
        slotLayouts: [ProfileDisplaySlotLayout] = [],
        appRules: [ProfileAppRule] = []
    ) {
        self.displayCount = min(max(displayCount, 1), 3)
        self.slotLayouts = slotLayouts
        self.appRules = Self.deduplicatedRules(appRules)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawCount = try c.decodeIfPresent(Int.self, forKey: .displayCount) ?? 1
        displayCount = min(max(rawCount, 1), 3)
        slotLayouts = try c.decodeIfPresent([ProfileDisplaySlotLayout].self, forKey: .slotLayouts) ?? []
        let decodedRules = try c.decodeIfPresent([ProfileAppRule].self, forKey: .appRules) ?? []
        appRules = Self.deduplicatedRules(decodedRules)
    }

    static func deduplicatedRules(_ rules: [ProfileAppRule]) -> [ProfileAppRule] {
        var seen = Set<String>()
        var result: [ProfileAppRule] = []
        for rule in rules {
            let roleKey: String
            switch rule.targetDisplay {
            case .main:
                roleKey = "main"
            case .anyExternal, .externalSlot(0):
                roleKey = "ext:0"
            case .externalSlot(let idx):
                roleKey = "ext:\(idx)"
            case .specific(let sig):
                roleKey = "spec:\(sig.stableStorageKey)"
            }
            let dedupKey = "\(roleKey)|\(rule.targetZoneID)"
            if seen.insert(dedupKey).inserted {
                result.append(rule)
            }
        }
        return result
    }

    func layout(for role: ProfileDisplayRole) -> ProfileDisplaySlotLayout {
        slotLayouts.first(where: { $0.role == role }) ?? ProfileDisplaySlotLayout(role: role)
    }
}

struct WorkspaceProfile: Codable, Equatable, Identifiable, Hashable, Sendable {
    var id: String = UUID().uuidString
    var name: String
    var symbolName: String = "rectangle.3.group"
    var shortcut: ShortcutSpec = .none
    var displayLayoutOverrides: [DisplayLayoutConfig] = []
    var appRules: [ProfileAppRule] = []
    var disconnectedFallback: ProfileDisconnectedFallback = .moveToMainDisplay
    var unminimizeAndUnhideApps: Bool = true
    var boundDisplaySignatures: [DisplaySignature] = []
    var topologyTriggerMode: DisplayTopologyTriggerMode = .off
    var maxDisplayCount: Int = 1
    var displayVariants: [ProfileDisplayVariant] = []

    init(
        id: String = UUID().uuidString,
        name: String,
        symbolName: String = "rectangle.3.group",
        shortcut: ShortcutSpec = .none,
        displayLayoutOverrides: [DisplayLayoutConfig] = [],
        appRules: [ProfileAppRule] = [],
        disconnectedFallback: ProfileDisconnectedFallback = .moveToMainDisplay,
        unminimizeAndUnhideApps: Bool = true,
        boundDisplaySignatures: [DisplaySignature] = [],
        topologyTriggerMode: DisplayTopologyTriggerMode = .off,
        maxDisplayCount: Int = 1,
        displayVariants: [ProfileDisplayVariant] = []
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.shortcut = shortcut
        self.displayLayoutOverrides = displayLayoutOverrides
        self.appRules = appRules
        self.disconnectedFallback = disconnectedFallback
        self.unminimizeAndUnhideApps = unminimizeAndUnhideApps
        self.boundDisplaySignatures = boundDisplaySignatures
        self.topologyTriggerMode = topologyTriggerMode
        self.maxDisplayCount = min(max(maxDisplayCount, 1), 3)
        self.displayVariants = displayVariants
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Workspace Profile"
        symbolName = try c.decodeIfPresent(String.self, forKey: .symbolName) ?? "rectangle.3.group"
        shortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .shortcut) ?? .none
        displayLayoutOverrides = try c.decodeIfPresent([DisplayLayoutConfig].self, forKey: .displayLayoutOverrides) ?? []
        appRules = try c.decodeIfPresent([ProfileAppRule].self, forKey: .appRules) ?? []
        disconnectedFallback = try c.decodeIfPresent(ProfileDisconnectedFallback.self, forKey: .disconnectedFallback) ?? .moveToMainDisplay
        unminimizeAndUnhideApps = try c.decodeIfPresent(Bool.self, forKey: .unminimizeAndUnhideApps) ?? true
        boundDisplaySignatures = try c.decodeIfPresent([DisplaySignature].self, forKey: .boundDisplaySignatures) ?? []
        topologyTriggerMode = try c.decodeIfPresent(DisplayTopologyTriggerMode.self, forKey: .topologyTriggerMode) ?? .off
        let rawMax = try c.decodeIfPresent(Int.self, forKey: .maxDisplayCount) ?? 1
        maxDisplayCount = min(max(rawMax, 1), 3)
        displayVariants = try c.decodeIfPresent([ProfileDisplayVariant].self, forKey: .displayVariants) ?? []
    }

    func resolvedVariant(forDisplayCount connectedCount: Int) -> ProfileDisplayVariant? {
        guard !displayVariants.isEmpty else { return nil }
        let targetCount = min(max(connectedCount, 1), min(max(maxDisplayCount, 1), 3))
        if let exact = displayVariants.first(where: { $0.displayCount == targetCount }) {
            return exact
        }
        if let lower = displayVariants
            .filter({ $0.displayCount <= targetCount })
            .max(by: { $0.displayCount < $1.displayCount }) {
            return lower
        }
        return displayVariants.min(by: { $0.displayCount < $1.displayCount })
    }

    func effectiveAppRules(forDisplayCount connectedCount: Int) -> [ProfileAppRule] {
        let raw = resolvedVariant(forDisplayCount: connectedCount)?.appRules ?? appRules
        return ProfileDisplayVariant.deduplicatedRules(raw)
    }

    func effectiveDisplayLayoutOverrides(
        for displays: [ConnectedDisplay],
        swapExternalDisplays: Bool
    ) -> [DisplayLayoutConfig] {
        guard let variant = resolvedVariant(forDisplayCount: displays.count) else {
            return displayLayoutOverrides
        }
        let rolesByDisplayID = Dictionary(
            uniqueKeysWithValues: DisplayRegistry.assignLogicalRoles(
                for: displays,
                swapExternalDisplays: swapExternalDisplays
            ).map { ($0.value.displayID, $0.key) }
        )
        return displays.map { disp in
            let role = rolesByDisplayID[disp.displayID] ?? .main
            return variant.layout(for: role).asDisplayLayoutConfig(for: disp.signature)
        }
    }

    mutating func ensureVariantsUpToMaxDisplayCount(defaultPreset: DisplayPresetKind = .leftMainRightStack) {
        maxDisplayCount = min(max(maxDisplayCount, 1), 3)
        if displayVariants.isEmpty {
            let legacyMainLayout = displayLayoutOverrides.first
            let mainSlot = ProfileDisplaySlotLayout(
                role: .main,
                presetID: legacyMainLayout?.presetID ?? defaultPreset.rawValue,
                division: legacyMainLayout?.division ?? defaultPreset.defaultDivision,
                customZones: legacyMainLayout?.customZones ?? [],
                outerMarginPoints: legacyMainLayout?.outerMarginPoints,
                innerGapPoints: legacyMainLayout?.innerGapPoints
            )
            let legacyMainRules = ProfileDisplayVariant.deduplicatedRules(
                appRules.filter {
                    if case .main = $0.targetDisplay { return true }
                    return false
                }
            )
            let legacyExternalRules = ProfileDisplayVariant.deduplicatedRules(
                appRules.compactMap { rule -> ProfileAppRule? in
                    if case .main = rule.targetDisplay { return nil }
                    var copy = rule
                    copy.targetDisplay = .externalSlot(0)
                    return copy
                }
            )
            var seededVariants = [
                ProfileDisplayVariant(displayCount: 1, slotLayouts: [mainSlot], appRules: legacyMainRules)
            ]
            if !legacyExternalRules.isEmpty {
                maxDisplayCount = max(maxDisplayCount, 2)
                let v2Rules = ProfileDisplayVariant.deduplicatedRules(
                    legacyMainRules.map { rule in
                        var copy = rule
                        copy.id = UUID().uuidString
                        return copy
                    } + legacyExternalRules
                )
                seededVariants.append(
                    ProfileDisplayVariant(
                        displayCount: 2,
                        slotLayouts: [mainSlot, ProfileDisplaySlotLayout(role: .external1)],
                        appRules: v2Rules
                    )
                )
            }
            displayVariants = seededVariants
        }

        let v1 = displayVariants.first(where: { $0.displayCount == 1 }) ?? displayVariants[0]
        let v1MainSlot = v1.layout(for: .main)
        let v1MainRules = v1.appRules.filter {
            if case .main = $0.targetDisplay { return true }
            return false
        }

        var normalized: [ProfileDisplayVariant] = []
        for count in 1...maxDisplayCount {
            var variant = displayVariants.first(where: { $0.displayCount == count })
                ?? ProfileDisplayVariant(
                    displayCount: count,
                    slotLayouts: [v1MainSlot],
                    appRules: v1MainRules.map { rule in
                        var copy = rule
                        copy.id = UUID().uuidString
                        return copy
                    }
                )
            let expectedRoles = ProfileDisplayRole.roles(forDisplayCount: count)
            var slots: [ProfileDisplaySlotLayout] = []
            for role in expectedRoles {
                if let existing = variant.slotLayouts.first(where: { $0.role == role }) {
                    slots.append(existing)
                } else if role == .main {
                    slots.append(v1MainSlot)
                } else {
                    slots.append(ProfileDisplaySlotLayout(role: role))
                }
            }
            variant.slotLayouts = slots
            variant.appRules = ProfileDisplayVariant.deduplicatedRules(variant.appRules)
            normalized.append(variant)
        }
        displayVariants = normalized
    }

    static var defaultTemplates: [WorkspaceProfile] {
        [
            WorkspaceProfile(
                id: "template-coding-split",
                name: "Coding & Terminal",
                symbolName: "chevron.left.forwardslash.chevron.right",
                appRules: [
                    ProfileAppRule(
                        bundleIdentifier: "com.microsoft.VSCode",
                        appName: "Visual Studio Code",
                        targetDisplay: .main,
                        targetZoneID: "cell:0:0",
                        fallbackRect: NormalizedRect(x: 0, y: 0, width: 0.667, height: 1.0)
                    ),
                    ProfileAppRule(
                        bundleIdentifier: "com.apple.Terminal",
                        appName: "Terminal",
                        targetDisplay: .main,
                        targetZoneID: "cell:1:0",
                        fallbackRect: NormalizedRect(x: 0.667, y: 0, width: 0.333, height: 1.0)
                    )
                ]
            ),
            WorkspaceProfile(
                id: "template-research-docs",
                name: "Research & Notes",
                symbolName: "book.pages",
                appRules: [
                    ProfileAppRule(
                        bundleIdentifier: "com.apple.Safari",
                        appName: "Safari",
                        targetDisplay: .main,
                        targetZoneID: "cell:0:0",
                        fallbackRect: .leftHalf
                    ),
                    ProfileAppRule(
                        bundleIdentifier: "com.apple.Notes",
                        appName: "Notes",
                        targetDisplay: .main,
                        targetZoneID: "cell:1:0",
                        fallbackRect: .rightHalf
                    )
                ]
            ),
            WorkspaceProfile(
                id: "template-focus-finder",
                name: "Side-by-Side Finder",
                symbolName: "macwindow.on.rectangle",
                appRules: [
                    ProfileAppRule(
                        bundleIdentifier: "com.apple.finder",
                        appName: "Finder",
                        targetDisplay: .main,
                        targetZoneID: "cell:0:0",
                        fallbackRect: .leftHalf,
                        windowPolicy: .allTiledInZone
                    )
                ]
            )
        ]
    }
}

struct WindowSnapperShortcutEntry: Sendable {
    let sourceID: String
    let label: String
    let shortcut: ShortcutSpec
}

enum WindowAnimationSpeed: String, Codable, CaseIterable, Identifiable, Sendable {
    case off = "off"
    case snappy = "snappy"
    case smooth = "smooth"
    case gentle = "gentle"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Off"
        case .snappy: return "Snappy"
        case .smooth: return "Smooth"
        case .gentle: return "Gentle"
        }
    }

    var snapDuration: TimeInterval {
        switch self {
        case .off: return 0
        case .snappy: return 0.10
        case .smooth: return 0.22
        case .gentle: return 0.42
        }
    }

    var unsnapResizeDuration: TimeInterval {
        switch self {
        case .off: return 0
        case .snappy: return 0.09
        case .smooth: return 0.18
        case .gentle: return 0.34
        }
    }

    /// Each half of the dip a window makes when it won't shrink straight into its zone:
    /// down to a smaller size, then out to fill the zone.
    var approachLegDuration: TimeInterval {
        snapDuration * 0.6
    }

    var isAnimated: Bool {
        self != .off
    }
}

struct WindowSnapperConfig: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var keyboardSnappingEnabled: Bool = true
    var cycleRepeatedDirectionShortcuts: Bool = true
    var showSnapHUDToasts: Bool = true
    var windowAnimationSpeed: WindowAnimationSpeed = .smooth
    var centerWidthFraction: Double = 0.70
    var centerHeightFraction: Double = 0.80
    var undoStackDepth: Int = 25
    var ignoredBundleIDs: [String] = []
    var gaps: GapConfig = GapConfig()
    var overlayStyle: OverlayStyleConfig = OverlayStyleConfig()
    var drag: DragSnapConfig = DragSnapConfig()
    var topEdgePanel: TopEdgePanelConfig = TopEdgePanelConfig()
    var hotKeys: WindowSnapperHotKeys = WindowSnapperHotKeys()
    var displayLayouts: [DisplayLayoutConfig] = []
    var profiles: [WorkspaceProfile] = []
    var activeProfileID: String? = nil
    var restorePreviousWorkspaceOnShortcutToggle: Bool = true
    var displayConnectMode: DisplayConnectMode = .systemDefault
    var autoApplyProfileID: String? = nil
    var swapExternalDisplays: Bool = false

    var animateWindowTransitions: Bool {
        get { windowAnimationSpeed.isAnimated }
        set { windowAnimationSpeed = newValue ? (windowAnimationSpeed == .off ? .smooth : windowAnimationSpeed) : .off }
    }

    private struct LegacyDragTopEdgeFields: Decodable {
        var showTopEdgeDropBar: Bool?
        var topDropBarTriggerDistancePoints: Double?
    }

    private enum CodingKeys: String, CodingKey {
        case enabled
        case keyboardSnappingEnabled
        case cycleRepeatedDirectionShortcuts
        case showSnapHUDToasts
        case windowAnimationSpeed
        case animateWindowTransitions
        case centerWidthFraction
        case centerHeightFraction
        case undoStackDepth
        case ignoredBundleIDs
        case gaps
        case overlayStyle
        case drag
        case topEdgePanel
        case hotKeys
        case displayLayouts
        case profiles
        case activeProfileID
        case restorePreviousWorkspaceOnShortcutToggle
        case displayConnectMode
        case autoApplyProfileID
        case swapExternalDisplays
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        keyboardSnappingEnabled = try c.decodeIfPresent(Bool.self, forKey: .keyboardSnappingEnabled) ?? true
        cycleRepeatedDirectionShortcuts = try c.decodeIfPresent(Bool.self, forKey: .cycleRepeatedDirectionShortcuts) ?? true
        showSnapHUDToasts = try c.decodeIfPresent(Bool.self, forKey: .showSnapHUDToasts) ?? true
        if let speed = try c.decodeIfPresent(WindowAnimationSpeed.self, forKey: .windowAnimationSpeed) {
            windowAnimationSpeed = speed
        } else if let legacyAnimate = try c.decodeIfPresent(Bool.self, forKey: .animateWindowTransitions) {
            windowAnimationSpeed = legacyAnimate ? .smooth : .off
        } else {
            windowAnimationSpeed = .smooth
        }
        let cw = try c.decodeIfPresent(Double.self, forKey: .centerWidthFraction) ?? 0.70
        let ch = try c.decodeIfPresent(Double.self, forKey: .centerHeightFraction) ?? 0.80
        centerWidthFraction = min(max(cw, 0.25), 0.98)
        centerHeightFraction = min(max(ch, 0.25), 0.98)
        let depth = try c.decodeIfPresent(Int.self, forKey: .undoStackDepth) ?? 25
        undoStackDepth = Self.clampedUndoDepth(depth)
        ignoredBundleIDs = try c.decodeIfPresent([String].self, forKey: .ignoredBundleIDs) ?? []
        gaps = try c.decodeIfPresent(GapConfig.self, forKey: .gaps) ?? GapConfig()
        overlayStyle = try c.decodeIfPresent(OverlayStyleConfig.self, forKey: .overlayStyle) ?? OverlayStyleConfig()
        drag = try c.decodeIfPresent(DragSnapConfig.self, forKey: .drag) ?? DragSnapConfig()
        if let decodedPanel = try c.decodeIfPresent(TopEdgePanelConfig.self, forKey: .topEdgePanel) {
            topEdgePanel = decodedPanel
        } else if let legacyDrag = try c.decodeIfPresent(LegacyDragTopEdgeFields.self, forKey: .drag) {
            topEdgePanel = TopEdgePanelConfig(
                enabled: legacyDrag.showTopEdgeDropBar ?? true,
                triggerDistancePoints: legacyDrag.topDropBarTriggerDistancePoints ?? 24
            )
        } else {
            topEdgePanel = TopEdgePanelConfig()
        }
        hotKeys = try c.decodeIfPresent(WindowSnapperHotKeys.self, forKey: .hotKeys) ?? WindowSnapperHotKeys()
        displayLayouts = try c.decodeIfPresent([DisplayLayoutConfig].self, forKey: .displayLayouts) ?? []
        profiles = try c.decodeIfPresent([WorkspaceProfile].self, forKey: .profiles) ?? []
        activeProfileID = try c.decodeIfPresent(String.self, forKey: .activeProfileID)
        restorePreviousWorkspaceOnShortcutToggle = try c.decodeIfPresent(Bool.self, forKey: .restorePreviousWorkspaceOnShortcutToggle) ?? true
        displayConnectMode = try c.decodeIfPresent(DisplayConnectMode.self, forKey: .displayConnectMode) ?? .systemDefault
        autoApplyProfileID = try c.decodeIfPresent(String.self, forKey: .autoApplyProfileID)
        swapExternalDisplays = try c.decodeIfPresent(Bool.self, forKey: .swapExternalDisplays) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(keyboardSnappingEnabled, forKey: .keyboardSnappingEnabled)
        try c.encode(cycleRepeatedDirectionShortcuts, forKey: .cycleRepeatedDirectionShortcuts)
        try c.encode(showSnapHUDToasts, forKey: .showSnapHUDToasts)
        try c.encode(windowAnimationSpeed, forKey: .windowAnimationSpeed)
        try c.encode(windowAnimationSpeed.isAnimated, forKey: .animateWindowTransitions)
        try c.encode(centerWidthFraction, forKey: .centerWidthFraction)
        try c.encode(centerHeightFraction, forKey: .centerHeightFraction)
        try c.encode(undoStackDepth, forKey: .undoStackDepth)
        try c.encode(ignoredBundleIDs, forKey: .ignoredBundleIDs)
        try c.encode(gaps, forKey: .gaps)
        try c.encode(overlayStyle, forKey: .overlayStyle)
        try c.encode(drag, forKey: .drag)
        try c.encode(topEdgePanel, forKey: .topEdgePanel)
        try c.encode(hotKeys, forKey: .hotKeys)
        try c.encode(displayLayouts, forKey: .displayLayouts)
        try c.encode(profiles, forKey: .profiles)
        try c.encodeIfPresent(activeProfileID, forKey: .activeProfileID)
        try c.encode(restorePreviousWorkspaceOnShortcutToggle, forKey: .restorePreviousWorkspaceOnShortcutToggle)
        try c.encode(displayConnectMode, forKey: .displayConnectMode)
        try c.encodeIfPresent(autoApplyProfileID, forKey: .autoApplyProfileID)
        try c.encode(swapExternalDisplays, forKey: .swapExternalDisplays)
    }

    static func clampedUndoDepth(_ depth: Int) -> Int {
        min(max(depth, 5), 100)
    }

    func allShortcutEntries(includeHotKeys: Bool = true, includeProfilesAndZones: Bool = true) -> [WindowSnapperShortcutEntry] {
        var entries: [WindowSnapperShortcutEntry] = []
        if includeHotKeys {
            for action in WindowSnapperHotKeyAction.allCases {
                let spec = hotKeys.shortcut(for: action)
                if !spec.isEmpty {
                    entries.append(WindowSnapperShortcutEntry(
                        sourceID: action.sourceID,
                        label: "Window Snapper (\(action.label))",
                        shortcut: spec
                    ))
                }
            }
        }
        if includeProfilesAndZones {
            for profile in profiles where !profile.shortcut.isEmpty {
                entries.append(WindowSnapperShortcutEntry(
                    sourceID: "window_snapper.profile.\(profile.id)",
                    label: "Window Snapper Profile '\(profile.name)'",
                    shortcut: profile.shortcut
                ))
            }
            for layout in displayLayouts {
                for zone in layout.customZones where !zone.shortcut.isEmpty {
                    entries.append(WindowSnapperShortcutEntry(
                        sourceID: "window_snapper.zone.\(layout.id).\(zone.id)",
                        label: "Window Snapper Zone '\(zone.name)'",
                        shortcut: zone.shortcut
                    ))
                }
            }
        }
        return entries
    }
}
