import CoreGraphics
import Foundation

/// Quick Screenshot settings tabs: capture and the overview cards first, then the editor's
/// starting tools and styles, then file saving.
enum QuickScreenshotSettingsTab: String, ToolboxSettingsTab {
    case general = "general"
    case editor = "editor"
    case saving = "saving"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .editor: return "Editor"
        case .saving: return "Saving"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .editor: return "pencil.tip.crop.circle"
        case .saving: return "square.and.arrow.down"
        }
    }

    /// The capture shortcut sits in the capture card on General. Quick Screenshot has no
    /// floating pill.
    static func tab(focusing anchor: ModuleFocusAnchor) -> QuickScreenshotSettingsTab? {
        switch anchor {
        case .shortcuts: return .general
        case .floatingPill: return nil
        }
    }
}

/// What happens right after a capture: the two values of `openEditorAfterCapture`.
enum QuickScreenshotAfterCapture: String, CaseIterable, Identifiable {
    case openEditor
    case copyToClipboard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openEditor: return "Open the editor"
        case .copyToClipboard: return "Copy to clipboard"
        }
    }

    var symbolName: String {
        switch self {
        case .openEditor: return "pencil.and.outline"
        case .copyToClipboard: return "doc.on.clipboard"
        }
    }

    var explanation: String {
        switch self {
        case .openEditor: return "Mark up or redact before you copy."
        case .copyToClipboard: return "Copies the capture as is, with an Annotate button."
        }
    }

    init(_ cfg: QuickScreenshotConfig) {
        self = cfg.openEditorAfterCapture ? .openEditor : .copyToClipboard
    }

    var opensEditor: Bool { self == .openEditor }
}

/// Whether the settings page's "Capture Now" button can run, and why not.
enum QuickScreenshotCaptureAvailability: Equatable {
    case ready
    /// A capture is already running.
    case busy
    /// Toolbox is paused (the container shows the paused notice).
    case paused
    /// Screen Recording is missing (the container's banner or slim line asks for it).
    case needsScreenRecording

    var isEnabled: Bool { self == .ready }

    /// Tooltip for the button, so a disabled button still says why.
    var help: String {
        switch self {
        case .ready: return "Drag an area, or press Space for a window"
        case .busy: return "A capture is already running"
        case .paused: return "Resume Toolbox to capture"
        case .needsScreenRecording: return "Allow Screen Recording to capture"
        }
    }
}

/// Page-local, sentence-case names for the editor's choices (the config's own labels are
/// title case or abbreviated for the editor's toolbar).
extension ScreenshotStartingTool {
    var settingsTitle: String {
        switch self {
        case .lastUsed: return "Last used"
        case .select: return "Select"
        case .arrow: return "Arrow"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        case .highlighter: return "Highlight"
        case .text: return "Text"
        case .step: return "Number"
        case .redact: return "Redact"
        case .crop: return "Crop"
        }
    }
}

extension RedactStyle {
    var settingsTitle: String {
        switch self {
        case .pixelate: return "Pixelate"
        case .blur: return "Blur"
        case .solidBlack: return "Solid box"
        case .smartErase: return "Smart erase"
        }
    }

    /// One caption under the style control.
    var settingsCaption: String {
        switch self {
        case .pixelate: return "Covers secrets with a mosaic."
        case .blur: return "Softens secrets with a heavy blur."
        case .solidBlack: return "Paints an opaque box over secrets."
        case .smartErase: return "Fills from the surrounding background."
        }
    }

    /// Strength sets the mosaic size or blur radius, so only these two use it.
    var usesStrength: Bool { self == .pixelate || self == .blur }
    var usesBoxColor: Bool { self == .solidBlack }
}

/// Shape line widths, matching the editor's stroke strip (2, 4, 7, 11 px).
enum QuickScreenshotStrokeWidth {
    static let presets: [CGFloat] = [2, 4, 7, 11]

    /// The preset a saved width shows as, using the editor's 1.1 px tolerance, or the raw
    /// width when it matches none (then no chip is selected).
    static func displayed(_ width: CGFloat) -> CGFloat {
        presets.first { abs($0 - width) < 1.1 } ?? width
    }

    static func label(_ width: CGFloat) -> String {
        "\(Int(width)) px"
    }
}

/// Highlighter colors offered on the page (the same six the old page offered).
enum QuickScreenshotHighlighterColors {
    static let all: [AnnotationColor] = [.yellow, .green, .blue, .orange, .red, .purple]
}

/// JPEG quality chips (whole percent) and the Custom range, for `jpegQuality` (0.1–1.0).
enum QuickScreenshotJPEGQuality {
    static let presetsPercent = [70, 80, 90, 100]
    static let rangePercent = 10...100
    static let customStepPercent = 5

    static func percent(_ quality: Double) -> Int {
        Int((QuickScreenshotConfig.clampedJPEGQuality(quality) * 100).rounded())
    }

    static func quality(percent: Int) -> Double {
        QuickScreenshotConfig.clampedJPEGQuality(Double(percent) / 100)
    }
}

/// One-line summaries, disabled rules and the editor reset, kept out of the view so
/// self-tests can check them (G10).
enum QuickScreenshotSettingsSummary {
    static func captureAvailability(
        appEnabled: Bool,
        screenRecordingGranted: Bool,
        isCaptureInFlight: Bool
    ) -> QuickScreenshotCaptureAvailability {
        if !appEnabled { return .paused }
        if !screenRecordingGranted { return .needsScreenRecording }
        if isCaptureInFlight { return .busy }
        return .ready
    }

    /// Status line of the shortcut quick row in the capture card.
    static func shortcutStatus(_ cfg: QuickScreenshotConfig) -> String {
        if cfg.shortcut.isEmpty { return "No keys set. Capture Now still works." }
        return cfg.enabled ? "Works from any app." : "Off. Capture Now still works."
    }

    /// Footer of the Editor card, e.g. "Starts with Arrow · Pixelate · Beautify off".
    static func editorCard(_ cfg: QuickScreenshotConfig) -> String {
        let beautify = cfg.toolPresets.beautify.enabled
            ? "Beautify \(cfg.toolPresets.beautify.backdrop.label)"
            : "Beautify off"
        return "Starts with \(cfg.defaultTool.settingsTitle) · \(cfg.toolPresets.redact.style.settingsTitle) · \(beautify)"
    }

    /// Footer of the Saving card, e.g. "PNG · Desktop" or "JPEG 90% · Screenshots".
    static func savingCard(_ cfg: QuickScreenshotConfig) -> String {
        "\(format(cfg)) · \(folderName(cfg.defaultSaveDirectory))"
    }

    static func format(_ cfg: QuickScreenshotConfig) -> String {
        switch cfg.saveFormat {
        case .png: return "PNG"
        case .jpeg: return "JPEG \(QuickScreenshotJPEGQuality.percent(cfg.jpegQuality))%"
        }
    }

    /// Last folder name of a save path: "~/Desktop" → "Desktop", "~" → "Home".
    static func folderName(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "~" || trimmed == "~/" { return "Home" }
        let name = (trimmed as NSString).lastPathComponent
        return name.isEmpty || name == "/" ? trimmed : name
    }

    /// Summary line of the collapsed Fine-tuning card.
    static func fineTuning(_ cfg: QuickScreenshotConfig) -> String {
        let shadow = cfg.omitWindowShadow ? "Window shadow left out" : "Window shadow kept"
        let toast = cfg.showToast ? "Toast on" : "Toast off"
        return "\(shadow) · \(toast)"
    }

    // MARK: Disabled rules

    /// "Close the editor after copying" only matters when the editor opens.
    static func isCloseAfterCopyEnabled(_ cfg: QuickScreenshotConfig) -> Bool {
        cfg.openEditorAfterCapture
    }

    static func isJPEGQualityEnabled(_ cfg: QuickScreenshotConfig) -> Bool {
        cfg.saveFormat == .jpeg
    }

    static func isStrengthEnabled(_ cfg: QuickScreenshotConfig) -> Bool {
        cfg.toolPresets.redact.style.usesStrength
    }

    static func isBoxColorEnabled(_ cfg: QuickScreenshotConfig) -> Bool {
        cfg.toolPresets.redact.style.usesBoxColor
    }

    static func isBackdropEnabled(_ cfg: QuickScreenshotConfig) -> Bool {
        cfg.toolPresets.beautify.enabled
    }

    // MARK: Editor reset (unchanged from the old page)

    /// "Reset Editor Defaults" is enabled once the starting tool or any tool preset changed.
    static func canResetEditorDefaults(_ cfg: QuickScreenshotConfig) -> Bool {
        !(cfg.defaultTool == .arrow && cfg.toolPresets == ScreenshotToolPresets())
    }

    /// Restores the starting tool and every tool preset (the redaction style follows,
    /// through the config's own mirroring).
    static func resetEditorDefaults(_ cfg: inout QuickScreenshotConfig) {
        cfg.defaultTool = .arrow
        cfg.lastUsedTool = .arrow
        cfg.toolPresets = ScreenshotToolPresets()
    }
}
