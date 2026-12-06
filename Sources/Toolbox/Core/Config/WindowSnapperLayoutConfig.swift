import Foundation
import CoreGraphics

struct NormalizedRect: Codable, Equatable, Hashable, Sendable {
    static let full = NormalizedRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0)
    static let leftHalf = NormalizedRect(x: 0.0, y: 0.0, width: 0.5, height: 1.0)
    static let rightHalf = NormalizedRect(x: 0.5, y: 0.0, width: 0.5, height: 1.0)
    static let topHalf = NormalizedRect(x: 0.0, y: 0.0, width: 1.0, height: 0.5)
    static let bottomHalf = NormalizedRect(x: 0.0, y: 0.5, width: 1.0, height: 0.5)
    static let topLeft = NormalizedRect(x: 0.0, y: 0.0, width: 0.5, height: 0.5)
    static let topRight = NormalizedRect(x: 0.5, y: 0.0, width: 0.5, height: 0.5)
    static let bottomLeft = NormalizedRect(x: 0.0, y: 0.5, width: 0.5, height: 0.5)
    static let bottomRight = NormalizedRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
    static let centerDefault = NormalizedRect(x: 0.15, y: 0.10, width: 0.70, height: 0.80)

    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 0.0
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 0.0
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? 1.0
        height = try c.decodeIfPresent(Double.self, forKey: .height) ?? 1.0
    }

    var clamped: NormalizedRect {
        let cx = min(max(x, 0.0), 0.98)
        let cy = min(max(y, 0.0), 0.98)
        let cw = min(max(width, 0.02), 1.0 - cx)
        let ch = min(max(height, 0.02), 1.0 - cy)
        return NormalizedRect(x: cx, y: cy, width: cw, height: ch)
    }

    var maxX: Double { x + width }
    var maxY: Double { y + height }
}

struct ZoneDefinition: Codable, Equatable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var normalizedRect: NormalizedRect
    var shortcut: ShortcutSpec = .none
    var isCustom: Bool = false

    init(
        id: String = UUID().uuidString,
        name: String,
        normalizedRect: NormalizedRect,
        shortcut: ShortcutSpec = .none,
        isCustom: Bool = false
    ) {
        self.id = id
        self.name = name
        self.normalizedRect = normalizedRect
        self.shortcut = shortcut
        self.isCustom = isCustom
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Zone"
        normalizedRect = try c.decodeIfPresent(NormalizedRect.self, forKey: .normalizedRect) ?? .full
        shortcut = try c.decodeIfPresent(ShortcutSpec.self, forKey: .shortcut) ?? .none
        isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false
    }
}

struct DisplayDivision: Codable, Equatable, Hashable, Sendable {
    var columnWeights: [Double] = [1.0, 1.0]
    var rowWeights: [Double] = [1.0]

    init(columnWeights: [Double] = [1.0, 1.0], rowWeights: [Double] = [1.0]) {
        self.columnWeights = columnWeights.isEmpty ? [1.0] : columnWeights.map { max(0.05, $0) }
        self.rowWeights = rowWeights.isEmpty ? [1.0] : rowWeights.map { max(0.05, $0) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let cols = try c.decodeIfPresent([Double].self, forKey: .columnWeights) ?? [1.0, 1.0]
        let rows = try c.decodeIfPresent([Double].self, forKey: .rowWeights) ?? [1.0]
        self.init(columnWeights: cols, rowWeights: rows)
    }
}

enum DisplayPresetKind: String, Codable, CaseIterable, Identifiable, Sendable {
    // 1 Window
    case maximized = "maximized"
    // 2 Windows
    case halves = "halves"
    case asymmetric = "asymmetric"
    case asymmetricRight = "asymmetric_right"
    case verticalStack2 = "vertical_stack_2"
    // 3 Windows
    case leftMainRightStack = "left_main_right_stack"
    case leftStackRightMain = "left_stack_right_main"
    case thirds = "thirds"
    case ultrawideFocus = "ultrawide_focus"
    case verticalStack3 = "vertical_stack_3"
    // 4 & 6 Windows
    case quarters = "quarters"
    case fourColumns = "four_columns"
    case sixths = "sixths"
    // Custom
    case custom = "custom"

    var id: String { rawValue }

    static var builtInTemplates: [DisplayPresetKind] {
        [
            .maximized,
            .halves, .asymmetric, .asymmetricRight, .verticalStack2,
            .leftMainRightStack, .leftStackRightMain, .thirds, .ultrawideFocus, .verticalStack3,
            .quarters, .fourColumns, .sixths
        ]
    }

    static var topEdgeSlotTemplates: [DisplayPresetKind] {
        builtInTemplates.filter { $0 != .maximized }
    }

    var zoneCount: Int {
        switch self {
        case .maximized:
            return 1
        case .halves, .asymmetric, .asymmetricRight, .verticalStack2:
            return 2
        case .leftMainRightStack, .leftStackRightMain, .thirds, .ultrawideFocus, .verticalStack3:
            return 3
        case .quarters, .fourColumns:
            return 4
        case .sixths:
            return 6
        case .custom:
            return 2
        }
    }

    var label: String {
        switch self {
        case .maximized: return "Maximized"
        case .halves: return "Side by Side"
        case .asymmetric: return "Focus Left"
        case .asymmetricRight: return "Focus Right"
        case .verticalStack2: return "Top & Bottom"
        case .leftMainRightStack: return "Left + 2 Right"
        case .leftStackRightMain: return "2 Left + Right"
        case .thirds: return "3 Columns"
        case .ultrawideFocus: return "Center Focus"
        case .verticalStack3: return "3 Rows"
        case .quarters: return "4 Quarters"
        case .fourColumns: return "4 Columns"
        case .sixths: return "6 Grid"
        case .custom: return "Custom"
        }
    }

    var shortBadge: String {
        switch self {
        case .maximized: return "Full Screen"
        case .halves: return "50 / 50"
        case .asymmetric: return "67 / 33"
        case .asymmetricRight: return "33 / 67"
        case .verticalStack2: return "50 / 50"
        case .leftMainRightStack: return "1 + 2 Stack"
        case .leftStackRightMain: return "2 Stack + 1"
        case .thirds: return "33 / 33 / 33"
        case .ultrawideFocus: return "25 / 50 / 25"
        case .verticalStack3: return "1 × 3"
        case .quarters: return "2 × 2"
        case .fourColumns: return "4 × 1"
        case .sixths: return "3 × 2"
        case .custom: return "Custom"
        }
    }

    var defaultDivision: DisplayDivision {
        switch self {
        case .maximized: return DisplayDivision(columnWeights: [1.0], rowWeights: [1.0])
        case .halves: return DisplayDivision(columnWeights: [1.0, 1.0], rowWeights: [1.0])
        case .asymmetric: return DisplayDivision(columnWeights: [2.0, 1.0], rowWeights: [1.0])
        case .asymmetricRight: return DisplayDivision(columnWeights: [1.0, 2.0], rowWeights: [1.0])
        case .verticalStack2: return DisplayDivision(columnWeights: [1.0], rowWeights: [1.0, 1.0])
        case .leftMainRightStack, .leftStackRightMain:
            return DisplayDivision(columnWeights: [1.0, 1.0], rowWeights: [1.0, 1.0])
        case .thirds: return DisplayDivision(columnWeights: [1.0, 1.0, 1.0], rowWeights: [1.0])
        case .ultrawideFocus: return DisplayDivision(columnWeights: [1.0, 2.0, 1.0], rowWeights: [1.0])
        case .verticalStack3: return DisplayDivision(columnWeights: [1.0], rowWeights: [1.0, 1.0, 1.0])
        case .quarters: return DisplayDivision(columnWeights: [1.0, 1.0], rowWeights: [1.0, 1.0])
        case .fourColumns: return DisplayDivision(columnWeights: [1.0, 1.0, 1.0, 1.0], rowWeights: [1.0])
        case .sixths: return DisplayDivision(columnWeights: [1.0, 1.0, 1.0], rowWeights: [1.0, 1.0])
        case .custom: return DisplayDivision(columnWeights: [1.0, 1.0], rowWeights: [1.0])
        }
    }

    var templatePreviewRects: [NormalizedRect] {
        switch self {
        case .maximized:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0)
            ]
        case .halves:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 0.5, height: 1.0),
                NormalizedRect(x: 0.5, y: 0.0, width: 0.5, height: 1.0)
            ]
        case .asymmetric:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 2.0 / 3.0, height: 1.0),
                NormalizedRect(x: 2.0 / 3.0, y: 0.0, width: 1.0 / 3.0, height: 1.0)
            ]
        case .asymmetricRight:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 1.0 / 3.0, height: 1.0),
                NormalizedRect(x: 1.0 / 3.0, y: 0.0, width: 2.0 / 3.0, height: 1.0)
            ]
        case .verticalStack2:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 1.0, height: 0.5),
                NormalizedRect(x: 0.0, y: 0.5, width: 1.0, height: 0.5)
            ]
        case .leftMainRightStack:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 0.5, height: 1.0),
                NormalizedRect(x: 0.5, y: 0.0, width: 0.5, height: 0.5),
                NormalizedRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
            ]
        case .leftStackRightMain:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 0.5, height: 0.5),
                NormalizedRect(x: 0.0, y: 0.5, width: 0.5, height: 0.5),
                NormalizedRect(x: 0.5, y: 0.0, width: 0.5, height: 1.0)
            ]
        case .thirds:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 1.0 / 3.0, height: 1.0),
                NormalizedRect(x: 1.0 / 3.0, y: 0.0, width: 1.0 / 3.0, height: 1.0),
                NormalizedRect(x: 2.0 / 3.0, y: 0.0, width: 1.0 / 3.0, height: 1.0)
            ]
        case .ultrawideFocus:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 0.25, height: 1.0),
                NormalizedRect(x: 0.25, y: 0.0, width: 0.5, height: 1.0),
                NormalizedRect(x: 0.75, y: 0.0, width: 0.25, height: 1.0)
            ]
        case .verticalStack3:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0 / 3.0),
                NormalizedRect(x: 0.0, y: 1.0 / 3.0, width: 1.0, height: 1.0 / 3.0),
                NormalizedRect(x: 0.0, y: 2.0 / 3.0, width: 1.0, height: 1.0 / 3.0)
            ]
        case .quarters:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 0.5, height: 0.5),
                NormalizedRect(x: 0.5, y: 0.0, width: 0.5, height: 0.5),
                NormalizedRect(x: 0.0, y: 0.5, width: 0.5, height: 0.5),
                NormalizedRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
            ]
        case .fourColumns:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 0.25, height: 1.0),
                NormalizedRect(x: 0.25, y: 0.0, width: 0.25, height: 1.0),
                NormalizedRect(x: 0.5, y: 0.0, width: 0.25, height: 1.0),
                NormalizedRect(x: 0.75, y: 0.0, width: 0.25, height: 1.0)
            ]
        case .sixths:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 1.0 / 3.0, height: 0.5),
                NormalizedRect(x: 1.0 / 3.0, y: 0.0, width: 1.0 / 3.0, height: 0.5),
                NormalizedRect(x: 2.0 / 3.0, y: 0.0, width: 1.0 / 3.0, height: 0.5),
                NormalizedRect(x: 0.0, y: 0.5, width: 1.0 / 3.0, height: 0.5),
                NormalizedRect(x: 1.0 / 3.0, y: 0.5, width: 1.0 / 3.0, height: 0.5),
                NormalizedRect(x: 2.0 / 3.0, y: 0.5, width: 1.0 / 3.0, height: 0.5)
            ]
        case .custom:
            return [
                NormalizedRect(x: 0.0, y: 0.0, width: 0.5, height: 1.0),
                NormalizedRect(x: 0.5, y: 0.0, width: 0.5, height: 1.0)
            ]
        }
    }
}

struct DisplaySignature: Codable, Equatable, Hashable, Sendable {
    var uuidString: String
    var vendorNumber: UInt32
    var modelNumber: UInt32
    var serialNumber: UInt32
    var localizedName: String
    var arrangementIndex: Int

    init(
        uuidString: String = "",
        vendorNumber: UInt32 = 0,
        modelNumber: UInt32 = 0,
        serialNumber: UInt32 = 0,
        localizedName: String = "Display",
        arrangementIndex: Int = 0
    ) {
        self.uuidString = uuidString
        self.vendorNumber = vendorNumber
        self.modelNumber = modelNumber
        self.serialNumber = serialNumber
        self.localizedName = localizedName
        self.arrangementIndex = arrangementIndex
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uuidString = try c.decodeIfPresent(String.self, forKey: .uuidString) ?? ""
        vendorNumber = try c.decodeIfPresent(UInt32.self, forKey: .vendorNumber) ?? 0
        modelNumber = try c.decodeIfPresent(UInt32.self, forKey: .modelNumber) ?? 0
        serialNumber = try c.decodeIfPresent(UInt32.self, forKey: .serialNumber) ?? 0
        localizedName = try c.decodeIfPresent(String.self, forKey: .localizedName) ?? "Display"
        arrangementIndex = try c.decodeIfPresent(Int.self, forKey: .arrangementIndex) ?? 0
    }

    var stableStorageKey: String {
        if !uuidString.isEmpty {
            return uuidString
        }
        return "\(vendorNumber):\(modelNumber):\(serialNumber):\(arrangementIndex)"
    }
}

struct DisplayLayoutConfig: Codable, Equatable, Identifiable, Hashable, Sendable {
    var id: String = UUID().uuidString
    var display: DisplaySignature
    var presetID: String = DisplayPresetKind.halves.rawValue
    var division: DisplayDivision = DisplayDivision()
    var customZones: [ZoneDefinition] = []
    var outerMarginPoints: Double? = nil
    var innerGapPoints: Double? = nil

    init(
        id: String = UUID().uuidString,
        display: DisplaySignature,
        presetID: String = DisplayPresetKind.halves.rawValue,
        division: DisplayDivision = DisplayDivision(),
        customZones: [ZoneDefinition] = [],
        outerMarginPoints: Double? = nil,
        innerGapPoints: Double? = nil
    ) {
        self.id = id
        self.display = display
        self.presetID = presetID
        self.division = division
        self.customZones = customZones
        self.outerMarginPoints = outerMarginPoints
        self.innerGapPoints = innerGapPoints
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        display = try c.decodeIfPresent(DisplaySignature.self, forKey: .display) ?? DisplaySignature()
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

struct GapConfig: Codable, Equatable, Sendable {
    var outerMarginPoints: Double = 0
    var innerGapPoints: Double = 0
    var respectStageManagerStrip: Bool = true
    var stageManagerReservePoints: Double = 78

    init(
        outerMarginPoints: Double = 0,
        innerGapPoints: Double = 0,
        respectStageManagerStrip: Bool = true,
        stageManagerReservePoints: Double = 78
    ) {
        self.outerMarginPoints = Self.clampedGap(outerMarginPoints)
        self.innerGapPoints = Self.clampedGap(innerGapPoints)
        self.respectStageManagerStrip = respectStageManagerStrip
        self.stageManagerReservePoints = Self.clampedStageManagerReserve(stageManagerReservePoints)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let outer = try c.decodeIfPresent(Double.self, forKey: .outerMarginPoints) ?? 0
        let inner = try c.decodeIfPresent(Double.self, forKey: .innerGapPoints) ?? 0
        let respectSM = try c.decodeIfPresent(Bool.self, forKey: .respectStageManagerStrip) ?? true
        let reserve = try c.decodeIfPresent(Double.self, forKey: .stageManagerReservePoints) ?? 78
        self.init(
            outerMarginPoints: outer,
            innerGapPoints: inner,
            respectStageManagerStrip: respectSM,
            stageManagerReservePoints: reserve
        )
    }

    static func clampedGap(_ value: Double) -> Double {
        min(max(value, 0), 32)
    }

    static func clampedStageManagerReserve(_ value: Double) -> Double {
        min(max(value, 48), 140)
    }

    static func spacingPresetLabel(for points: Double) -> String {
        if points <= 0.5 { return "Flush" }
        if points <= 5 { return "Tight" }
        if points <= 9 { return "Cozy" }
        if points <= 13 { return "Relaxed" }
        return "Spacious"
    }
}

enum OverlayTintColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case indigo = "indigo"
    case blue = "blue"
    case teal = "teal"
    case purple = "purple"
    case pink = "pink"
    case neutral = "neutral"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .indigo: return "Indigo"
        case .blue: return "Blue"
        case .teal: return "Teal"
        case .purple: return "Purple"
        case .pink: return "Pink"
        case .neutral: return "Neutral"
        }
    }
}

struct OverlayStyleConfig: Codable, Equatable, Sendable {
    var tintColor: OverlayTintColor = .indigo
    var fillOpacity: Double = 0.16
    var borderWidthPoints: Double = 2.0
    var cornerRadiusPoints: Double = 10.0
    var showZoneLabelsAndDimensions: Bool = true

    var useAccentTint: Bool {
        get { tintColor != .neutral }
        set { tintColor = newValue ? .indigo : .neutral }
    }

    private enum CodingKeys: String, CodingKey {
        case tintColor
        case useAccentTint
        case fillOpacity
        case borderWidthPoints
        case cornerRadiusPoints
        case showZoneLabelsAndDimensions
    }

    init(
        tintColor: OverlayTintColor = .indigo,
        fillOpacity: Double = 0.16,
        borderWidthPoints: Double = 2.0,
        cornerRadiusPoints: Double = 10.0,
        showZoneLabelsAndDimensions: Bool = true
    ) {
        self.tintColor = tintColor
        self.fillOpacity = min(max(fillOpacity, 0.0), 0.35)
        self.borderWidthPoints = min(max(borderWidthPoints, 1.0), 8.0)
        self.cornerRadiusPoints = min(max(cornerRadiusPoints, 0.0), 20.0)
        self.showZoneLabelsAndDimensions = showZoneLabelsAndDimensions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedTint: OverlayTintColor
        if let explicit = try c.decodeIfPresent(OverlayTintColor.self, forKey: .tintColor) {
            decodedTint = explicit
        } else if let legacyAccent = try c.decodeIfPresent(Bool.self, forKey: .useAccentTint) {
            decodedTint = legacyAccent ? .indigo : .neutral
        } else {
            decodedTint = .indigo
        }
        self.init(
            tintColor: decodedTint,
            fillOpacity: try c.decodeIfPresent(Double.self, forKey: .fillOpacity) ?? 0.16,
            borderWidthPoints: try c.decodeIfPresent(Double.self, forKey: .borderWidthPoints) ?? 2.0,
            cornerRadiusPoints: try c.decodeIfPresent(Double.self, forKey: .cornerRadiusPoints) ?? 10.0,
            showZoneLabelsAndDimensions: try c.decodeIfPresent(Bool.self, forKey: .showZoneLabelsAndDimensions) ?? true
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(tintColor, forKey: .tintColor)
        try c.encode(tintColor != .neutral, forKey: .useAccentTint)
        try c.encode(fillOpacity, forKey: .fillOpacity)
        try c.encode(borderWidthPoints, forKey: .borderWidthPoints)
        try c.encode(cornerRadiusPoints, forKey: .cornerRadiusPoints)
        try c.encode(showZoneLabelsAndDimensions, forKey: .showZoneLabelsAndDimensions)
    }

    static func borderThicknessLabel(for points: Double) -> String {
        if points <= 1.5 { return "Thin" }
        if points <= 3.0 { return "Medium" }
        if points <= 5.5 { return "Thick" }
        return "Bold"
    }
}

enum DragModifierChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case none = "none"
    case shift = "shift"
    case option = "option"
    case controlOption = "control_option"
    case optionCommand = "option_command"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Off"
        case .shift: return "⇧ Shift"
        case .option: return "⌥ Option"
        case .controlOption: return "⌃ ⌥ Ctrl+Opt"
        case .optionCommand: return "⌥ ⌘ Opt+Cmd"
        }
    }

    var shortSymbol: String {
        switch self {
        case .none: return "Off"
        case .shift: return "⇧"
        case .option: return "⌥"
        case .controlOption: return "⌃⌥"
        case .optionCommand: return "⌥⌘"
        }
    }
}

struct DragSnapConfig: Codable, Equatable, Sendable {
    var enabled: Bool = true
    var edgeProximityPoints: Double = 12
    var cornerBandPoints: Double = 48
    var gridModifier: DragModifierChoice = .shift
    var restoreSizeOnDragAway: Bool = true

    private enum CodingKeys: String, CodingKey {
        case enabled
        case edgeProximityPoints
        case cornerBandPoints
        case gridModifier
        case restoreSizeOnDragAway
    }

    init(
        enabled: Bool = true,
        edgeProximityPoints: Double = 12,
        cornerBandPoints: Double = 48,
        gridModifier: DragModifierChoice = .shift,
        restoreSizeOnDragAway: Bool = true
    ) {
        self.enabled = enabled
        self.edgeProximityPoints = min(max(edgeProximityPoints, 0), 32)
        self.cornerBandPoints = min(max(cornerBandPoints, 24), 96)
        self.gridModifier = gridModifier
        self.restoreSizeOnDragAway = restoreSizeOnDragAway
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            enabled: try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            edgeProximityPoints: try c.decodeIfPresent(Double.self, forKey: .edgeProximityPoints) ?? 12,
            cornerBandPoints: try c.decodeIfPresent(Double.self, forKey: .cornerBandPoints) ?? 48,
            gridModifier: try c.decodeIfPresent(DragModifierChoice.self, forKey: .gridModifier) ?? .shift,
            restoreSizeOnDragAway: try c.decodeIfPresent(Bool.self, forKey: .restoreSizeOnDragAway) ?? true
        )
    }

    static func edgeProximityLabel(for points: Double) -> String {
        if points <= 0.5 { return "Touch Edge" }
        if points <= 9 { return "Tight" }
        if points <= 15 { return "Medium" }
        return "Wide"
    }

    static func cornerBandLabel(for points: Double) -> String {
        if points <= 36 { return "Small" }
        if points <= 54 { return "Medium" }
        if points <= 70 { return "Large" }
        return "Extra Large"
    }
}

enum TopEdgeTriggerWidth: String, Codable, CaseIterable, Identifiable, Sendable {
    case compact = "compact"
    case matchPanel = "match_panel"
    case wide = "wide"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .compact: return "Compact"
        case .matchPanel: return "Match Panel"
        case .wide: return "Wide"
        }
    }
}

struct TopEdgePanelConfig: Codable, Equatable, Sendable {
    static let slotCount = 6
    static let defaultSlots: [DisplayPresetKind?] = [
        .halves,
        .asymmetric,
        .asymmetricRight,
        .leftMainRightStack,
        .leftStackRightMain,
        .quarters
    ]

    var enabled: Bool = true
    var triggerDistancePoints: Double = 24
    var triggerWidth: TopEdgeTriggerWidth = .matchPanel
    var slots: [DisplayPresetKind?] = TopEdgePanelConfig.defaultSlots
    var showAppCards: Bool = true
    var showWindowThumbnails: Bool = true

    private enum CodingKeys: String, CodingKey {
        case enabled
        case triggerDistancePoints
        case triggerWidth
        case slots
        case showAppCards
        case showWindowThumbnails
    }

    init(
        enabled: Bool = true,
        triggerDistancePoints: Double = 24,
        triggerWidth: TopEdgeTriggerWidth = .matchPanel,
        slots: [DisplayPresetKind?] = TopEdgePanelConfig.defaultSlots,
        showAppCards: Bool = true,
        showWindowThumbnails: Bool = true
    ) {
        self.enabled = enabled
        self.triggerDistancePoints = Self.clampedTriggerDistance(triggerDistancePoints)
        self.triggerWidth = triggerWidth
        self.slots = Self.normalizedSlots(slots)
        self.showAppCards = showAppCards
        self.showWindowThumbnails = showWindowThumbnails
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedEnabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        let decodedDistance = try c.decodeIfPresent(Double.self, forKey: .triggerDistancePoints) ?? 24
        let decodedWidth = try c.decodeIfPresent(TopEdgeTriggerWidth.self, forKey: .triggerWidth) ?? .matchPanel
        let decodedShowCards = try c.decodeIfPresent(Bool.self, forKey: .showAppCards) ?? true
        let decodedThumbnails = try c.decodeIfPresent(Bool.self, forKey: .showWindowThumbnails) ?? true

        let decodedSlots: [DisplayPresetKind?]
        if let rawSlotStrings = try c.decodeIfPresent([String?].self, forKey: .slots) {
            decodedSlots = rawSlotStrings.map { raw in
                guard let raw, let preset = DisplayPresetKind(rawValue: raw), preset != .custom else {
                    return nil
                }
                return preset
            }
        } else {
            decodedSlots = Self.defaultSlots
        }

        self.init(
            enabled: decodedEnabled,
            triggerDistancePoints: decodedDistance,
            triggerWidth: decodedWidth,
            slots: decodedSlots,
            showAppCards: decodedShowCards,
            showWindowThumbnails: decodedThumbnails
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(triggerDistancePoints, forKey: .triggerDistancePoints)
        try c.encode(triggerWidth, forKey: .triggerWidth)
        try c.encode(Self.normalizedSlots(slots), forKey: .slots)
        try c.encode(showAppCards, forKey: .showAppCards)
        try c.encode(showWindowThumbnails, forKey: .showWindowThumbnails)
    }

    static func triggerDistanceLabel(for points: Double) -> String {
        if points <= 0.5 { return "Edge Only" }
        if points <= 16 { return "Close" }
        if points <= 32 { return "Medium" }
        return "Generous"
    }

    static func clampedTriggerDistance(_ value: Double) -> Double {
        min(max(value, 0), 64)
    }

    static func normalizedSlots(_ raw: [DisplayPresetKind?]) -> [DisplayPresetKind?] {
        var result: [DisplayPresetKind?] = Array(repeating: nil, count: slotCount)
        var seen: Set<DisplayPresetKind> = []
        for idx in 0..<slotCount {
            guard idx < raw.count, let candidate = raw[idx], candidate != .custom else {
                continue
            }
            if !seen.contains(candidate) {
                seen.insert(candidate)
                result[idx] = candidate
            }
        }
        return result
    }

    func slotIndex(for template: DisplayPresetKind) -> Int? {
        guard template != .custom else { return nil }
        return Self.normalizedSlots(slots).firstIndex(where: { $0 == template })
    }

    @discardableResult
    mutating func setSlot(_ template: DisplayPresetKind?, at index: Int) -> Bool {
        var normalized = Self.normalizedSlots(slots)
        guard index >= 0, index < Self.slotCount else { return false }
        if let template {
            guard template != .custom else { return false }
            if let existingIdx = normalized.firstIndex(where: { $0 == template }), existingIdx != index {
                return false
            }
        }
        normalized[index] = template
        slots = normalized
        return true
    }

    @discardableResult
    mutating func assignOrSwapSlot(_ template: DisplayPresetKind?, at index: Int) -> Bool {
        var normalized = Self.normalizedSlots(slots)
        guard index >= 0, index < Self.slotCount else { return false }
        if let template {
            guard template != .custom else { return false }
            if let existingIdx = normalized.firstIndex(where: { $0 == template }), existingIdx != index {
                let displaced = normalized[index]
                normalized[index] = template
                normalized[existingIdx] = displaced
                slots = normalized
                return true
            }
        }
        normalized[index] = template
        slots = normalized
        return true
    }

    @discardableResult
    mutating func swapSlots(_ lhs: Int, _ rhs: Int) -> Bool {
        var normalized = Self.normalizedSlots(slots)
        guard lhs >= 0, lhs < Self.slotCount, rhs >= 0, rhs < Self.slotCount else { return false }
        if lhs == rhs { return true }
        normalized.swapAt(lhs, rhs)
        slots = normalized
        return true
    }

    mutating func resetSlotsToDefault() {
        slots = Self.defaultSlots
    }
}

enum WindowSnapperShortcutPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case toolboxSafe = "toolbox_safe"
    case rectangleStyle = "rectangle_style"
    case manual = "manual"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .toolboxSafe: return "Toolbox Safe (⌃⌥⌘)"
        case .rectangleStyle: return "Rectangle Style (⌃⌥)"
        case .manual: return "Unbind All"
        }
    }
}

enum WindowSnapperHotKeyAction: String, CaseIterable, Identifiable, Sendable {
    case leftHalf = "left_half"
    case rightHalf = "right_half"
    case topHalf = "top_half"
    case bottomHalf = "bottom_half"
    case topLeft = "top_left"
    case topRight = "top_right"
    case bottomLeft = "bottom_left"
    case bottomRight = "bottom_right"
    case maximize = "maximize"
    case center = "center"
    case previousDisplay = "previous_display"
    case nextDisplay = "next_display"
    case restorePreSnap = "restore_pre_snap"

    var id: String { rawValue }
    var sourceID: String { "window_snapper.\(rawValue)" }
    var registrationName: String { sourceID }

    var label: String {
        switch self {
        case .leftHalf: return "Left Half"
        case .rightHalf: return "Right Half"
        case .topHalf: return "Top Half"
        case .bottomHalf: return "Bottom Half"
        case .topLeft: return "Top Left Quarter"
        case .topRight: return "Top Right Quarter"
        case .bottomLeft: return "Bottom Left Quarter"
        case .bottomRight: return "Bottom Right Quarter"
        case .maximize: return "Maximize"
        case .center: return "Center"
        case .previousDisplay: return "Previous Display"
        case .nextDisplay: return "Next Display"
        case .restorePreSnap: return "Restore Window Size"
        }
    }

    var symbolName: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.inset.filled"
        case .rightHalf: return "rectangle.righthalf.inset.filled"
        case .topHalf: return "rectangle.tophalf.inset.filled"
        case .bottomHalf: return "rectangle.bottomhalf.inset.filled"
        case .topLeft: return "rectangle.inset.topleft.filled"
        case .topRight: return "rectangle.inset.topright.filled"
        case .bottomLeft: return "rectangle.inset.bottomleft.filled"
        case .bottomRight: return "rectangle.inset.bottomright.filled"
        case .maximize: return "rectangle.inset.filled"
        case .center: return "rectangle.center.inset.filled"
        case .previousDisplay: return "display.and.arrow.down"
        case .nextDisplay: return "display.2"
        case .restorePreSnap: return "arrow.down.right.and.arrow.up.left"
        }
    }
}

struct WindowSnapperHotKeys: Codable, Equatable, Sendable {
    var leftHalf: ShortcutSpec = ShortcutSpec(key: "left", modifiers: [.control, .option, .command])
    var rightHalf: ShortcutSpec = ShortcutSpec(key: "right", modifiers: [.control, .option, .command])
    var topHalf: ShortcutSpec = ShortcutSpec(key: "up", modifiers: [.control, .option, .command])
    var bottomHalf: ShortcutSpec = ShortcutSpec(key: "down", modifiers: [.control, .option, .command])
    var topLeft: ShortcutSpec = ShortcutSpec(key: "1", modifiers: [.control, .option, .command])
    var topRight: ShortcutSpec = ShortcutSpec(key: "2", modifiers: [.control, .option, .command])
    var bottomLeft: ShortcutSpec = ShortcutSpec(key: "3", modifiers: [.control, .option, .command])
    var bottomRight: ShortcutSpec = ShortcutSpec(key: "4", modifiers: [.control, .option, .command])
    var maximize: ShortcutSpec = ShortcutSpec(key: "return", modifiers: [.control, .option, .command])
    var center: ShortcutSpec = ShortcutSpec(key: "c", modifiers: [.control, .option, .command])
    var previousDisplay: ShortcutSpec = ShortcutSpec(key: "[", modifiers: [.control, .option, .command])
    var nextDisplay: ShortcutSpec = ShortcutSpec(key: "]", modifiers: [.control, .option, .command])
    var undo: ShortcutSpec = ShortcutSpec(key: "z", modifiers: [.control, .option, .command])
    var restorePreSnap: ShortcutSpec = ShortcutSpec(key: "delete", modifiers: [.control, .option, .command])

    static let toolboxSafe = WindowSnapperHotKeys()

    static let rectangleStyle = WindowSnapperHotKeys(
        leftHalf: ShortcutSpec(key: "left", modifiers: [.control, .option]),
        rightHalf: ShortcutSpec(key: "right", modifiers: [.control, .option]),
        topHalf: ShortcutSpec(key: "up", modifiers: [.control, .option]),
        bottomHalf: ShortcutSpec(key: "down", modifiers: [.control, .option]),
        topLeft: ShortcutSpec(key: "u", modifiers: [.control, .option]),
        topRight: ShortcutSpec(key: "i", modifiers: [.control, .option]),
        bottomLeft: ShortcutSpec(key: "j", modifiers: [.control, .option]),
        bottomRight: ShortcutSpec(key: "k", modifiers: [.control, .option]),
        maximize: ShortcutSpec(key: "return", modifiers: [.control, .option]),
        center: ShortcutSpec(key: "c", modifiers: [.control, .option]),
        previousDisplay: ShortcutSpec(key: "left", modifiers: [.control, .option, .command]),
        nextDisplay: ShortcutSpec(key: "right", modifiers: [.control, .option, .command]),
        undo: ShortcutSpec(key: "z", modifiers: [.control, .option, .command]),
        restorePreSnap: ShortcutSpec(key: "delete", modifiers: [.control, .option])
    )

    static let unbound = WindowSnapperHotKeys(
        leftHalf: .none,
        rightHalf: .none,
        topHalf: .none,
        bottomHalf: .none,
        topLeft: .none,
        topRight: .none,
        bottomLeft: .none,
        bottomRight: .none,
        maximize: .none,
        center: .none,
        previousDisplay: .none,
        nextDisplay: .none,
        undo: .none,
        restorePreSnap: .none
    )

    init(
        leftHalf: ShortcutSpec = ShortcutSpec(key: "left", modifiers: [.control, .option, .command]),
        rightHalf: ShortcutSpec = ShortcutSpec(key: "right", modifiers: [.control, .option, .command]),
        topHalf: ShortcutSpec = ShortcutSpec(key: "up", modifiers: [.control, .option, .command]),
        bottomHalf: ShortcutSpec = ShortcutSpec(key: "down", modifiers: [.control, .option, .command]),
        topLeft: ShortcutSpec = ShortcutSpec(key: "1", modifiers: [.control, .option, .command]),
        topRight: ShortcutSpec = ShortcutSpec(key: "2", modifiers: [.control, .option, .command]),
        bottomLeft: ShortcutSpec = ShortcutSpec(key: "3", modifiers: [.control, .option, .command]),
        bottomRight: ShortcutSpec = ShortcutSpec(key: "4", modifiers: [.control, .option, .command]),
        maximize: ShortcutSpec = ShortcutSpec(key: "return", modifiers: [.control, .option, .command]),
        center: ShortcutSpec = ShortcutSpec(key: "c", modifiers: [.control, .option, .command]),
        previousDisplay: ShortcutSpec = ShortcutSpec(key: "[", modifiers: [.control, .option, .command]),
        nextDisplay: ShortcutSpec = ShortcutSpec(key: "]", modifiers: [.control, .option, .command]),
        undo: ShortcutSpec = ShortcutSpec(key: "z", modifiers: [.control, .option, .command]),
        restorePreSnap: ShortcutSpec = ShortcutSpec(key: "delete", modifiers: [.control, .option, .command])
    ) {
        self.leftHalf = leftHalf
        self.rightHalf = rightHalf
        self.topHalf = topHalf
        self.bottomHalf = bottomHalf
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomLeft = bottomLeft
        self.bottomRight = bottomRight
        self.maximize = maximize
        self.center = center
        self.previousDisplay = previousDisplay
        self.nextDisplay = nextDisplay
        self.undo = undo
        self.restorePreSnap = restorePreSnap
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WindowSnapperHotKeys.toolboxSafe
        leftHalf = try c.decodeIfPresent(ShortcutSpec.self, forKey: .leftHalf) ?? d.leftHalf
        rightHalf = try c.decodeIfPresent(ShortcutSpec.self, forKey: .rightHalf) ?? d.rightHalf
        topHalf = try c.decodeIfPresent(ShortcutSpec.self, forKey: .topHalf) ?? d.topHalf
        bottomHalf = try c.decodeIfPresent(ShortcutSpec.self, forKey: .bottomHalf) ?? d.bottomHalf
        topLeft = try c.decodeIfPresent(ShortcutSpec.self, forKey: .topLeft) ?? d.topLeft
        topRight = try c.decodeIfPresent(ShortcutSpec.self, forKey: .topRight) ?? d.topRight
        bottomLeft = try c.decodeIfPresent(ShortcutSpec.self, forKey: .bottomLeft) ?? d.bottomLeft
        bottomRight = try c.decodeIfPresent(ShortcutSpec.self, forKey: .bottomRight) ?? d.bottomRight
        maximize = try c.decodeIfPresent(ShortcutSpec.self, forKey: .maximize) ?? d.maximize
        center = try c.decodeIfPresent(ShortcutSpec.self, forKey: .center) ?? d.center
        previousDisplay = try c.decodeIfPresent(ShortcutSpec.self, forKey: .previousDisplay) ?? d.previousDisplay
        nextDisplay = try c.decodeIfPresent(ShortcutSpec.self, forKey: .nextDisplay) ?? d.nextDisplay
        undo = try c.decodeIfPresent(ShortcutSpec.self, forKey: .undo) ?? d.undo
        restorePreSnap = try c.decodeIfPresent(ShortcutSpec.self, forKey: .restorePreSnap) ?? d.restorePreSnap
    }

    func shortcut(for action: WindowSnapperHotKeyAction) -> ShortcutSpec {
        switch action {
        case .leftHalf: return leftHalf
        case .rightHalf: return rightHalf
        case .topHalf: return topHalf
        case .bottomHalf: return bottomHalf
        case .topLeft: return topLeft
        case .topRight: return topRight
        case .bottomLeft: return bottomLeft
        case .bottomRight: return bottomRight
        case .maximize: return maximize
        case .center: return center
        case .previousDisplay: return previousDisplay
        case .nextDisplay: return nextDisplay
        case .restorePreSnap: return restorePreSnap
        }
    }

    mutating func setShortcut(_ spec: ShortcutSpec, for action: WindowSnapperHotKeyAction) {
        switch action {
        case .leftHalf: leftHalf = spec
        case .rightHalf: rightHalf = spec
        case .topHalf: topHalf = spec
        case .bottomHalf: bottomHalf = spec
        case .topLeft: topLeft = spec
        case .topRight: topRight = spec
        case .bottomLeft: bottomLeft = spec
        case .bottomRight: bottomRight = spec
        case .maximize: maximize = spec
        case .center: center = spec
        case .previousDisplay: previousDisplay = spec
        case .nextDisplay: nextDisplay = spec
        case .restorePreSnap: restorePreSnap = spec
        }
    }

    static func forPreset(_ preset: WindowSnapperShortcutPreset) -> WindowSnapperHotKeys {
        switch preset {
        case .toolboxSafe: return .toolboxSafe
        case .rectangleStyle: return .rectangleStyle
        case .manual: return .unbound
        }
    }
}
