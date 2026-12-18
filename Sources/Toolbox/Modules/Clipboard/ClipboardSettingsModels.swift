import Foundation

/// Clipboard History settings tabs: the overview first, then what gets saved, then the dropdown.
enum ClipboardSettingsTab: String, CaseIterable, Identifiable {
    case general = "general"
    case history = "history"
    case images = "images"
    case dropdown = "dropdown"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .general: return "General"
        case .history: return "History"
        case .images: return "Images"
        case .dropdown: return "Dropdown"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .history: return "clock.arrow.circlepath"
        case .images: return "photo.on.rectangle"
        case .dropdown: return "list.bullet.rectangle"
        }
    }

    /// Tab that owns a deep-link anchor (e.g. "Edit in Clipboard History" from the Keyboard Shortcuts hub).
    static func tab(focusing anchor: ModuleFocusAnchor) -> ClipboardSettingsTab? {
        switch anchor {
        case .shortcuts: return .general
        case .floatingPill: return nil
        }
    }
}

/// How often the clipboard change counter is polled (Fine-tuning on the General tab).
enum ClipboardPollSpeedPreset: String, CaseIterable, Identifiable {
    case instant = "Instant"
    case balanced = "Balanced"
    case batterySaver = "Battery Saver"
    case custom = "Custom"

    var id: String { rawValue }

    var intervalMs: Int? {
        switch self {
        case .instant: return 150
        case .balanced: return 300
        case .batterySaver: return 750
        case .custom: return nil
        }
    }

    var help: String {
        switch self {
        case .instant: return "Checks every 150 ms"
        case .balanced: return "Checks every 300 ms (default)"
        case .batterySaver: return "Checks every 750 ms"
        case .custom: return "Pick your own interval"
        }
    }

    /// Visible chip title: names stay plain, intervals stay in view.
    var chipLabel: String {
        guard let intervalMs else { return rawValue }
        return "\(rawValue) · \(intervalMs) ms"
    }

    static func matching(ms: Int) -> ClipboardPollSpeedPreset {
        allCases.first { $0.intervalMs == ms } ?? .custom
    }
}

/// Size the floating dropdown opens at (Dropdown tab).
enum ClipboardDropdownSizePreset: String, CaseIterable, Identifiable {
    case compact = "Compact"
    case standard = "Default"
    case large = "Large"
    case custom = "Custom"

    var id: String { rawValue }

    var dimensions: (width: Int, height: Int)? {
        switch self {
        case .compact: return (360, 380)
        case .standard: return (420, 460)
        case .large: return (520, 580)
        case .custom: return nil
        }
    }

    static func matching(width: Int, height: Int) -> ClipboardDropdownSizePreset {
        allCases.first { preset in
            guard let dims = preset.dimensions else { return false }
            return dims.width == width && dims.height == height
        } ?? .custom
    }
}

/// Quick picks for how many recent clips to keep (History tab). Any other value shows as Custom.
enum ClipboardHistorySizePresets {
    static let values = [25, 50, 100, 500]
    static let range = 1...5000

    static func isPreset(_ maxItems: Int) -> Bool {
        values.contains(maxItems)
    }
}

/// One line of the Dropdown tab's key reference.
struct ClipboardDropdownKey: Identifiable, Equatable {
    let label: String
    let keys: [String]

    var id: String { label }

    init(_ label: String, _ keys: [String]) {
        self.label = label
        self.keys = keys
    }
}

/// Keys that work inside the open dropdown, grouped for the Dropdown tab's reference card.
enum ClipboardDropdownKeyGroup: String, CaseIterable, Identifiable {
    case pickAndPaste = "pick_and_paste"
    case organize = "organize"
    case lookCloser = "look_closer"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pickAndPaste: return "Pick & Paste"
        case .organize: return "Organize"
        case .lookCloser: return "Look Closer"
        }
    }

    var items: [ClipboardDropdownKey] {
        switch self {
        case .pickAndPaste:
            return [
                ClipboardDropdownKey("Move selection", ["↑", "↓"]),
                ClipboardDropdownKey("Paste selected", ["⏎"]),
                ClipboardDropdownKey("Paste item 1–9", ["⌘ 1…9"]),
                ClipboardDropdownKey("Close", ["Esc"])
            ]
        case .organize:
            return [
                ClipboardDropdownKey("Pin or unpin", ["⌘ P"]),
                ClipboardDropdownKey("Reorder pinned", ["⌘ ↑↓", "Drag"]),
                ClipboardDropdownKey("Rename", ["⌘ R"]),
                ClipboardDropdownKey("Delete", ["⌫", "⌘ ⌫"])
            ]
        case .lookCloser:
            return [
                ClipboardDropdownKey("Preview", ["→", "Space", "⌘ I"]),
                ClipboardDropdownKey("Actions menu", ["Right-click"])
            ]
        }
    }
}

/// One-line footers for the General tab's overview cards.
enum ClipboardSettingsSummary {
    static func history(_ config: ClipboardConfig) -> String {
        "Up to \(config.maxItems) clips · \(config.persistHistory ? "Kept after quitting" : "Not saved after quitting")"
    }

    static func images(_ config: ClipboardConfig) -> String {
        guard config.captureImages else { return "Off" }
        return "Up to \(config.maxImageItems) · \(config.maxImageSizeMB) MB each"
    }

    static func dropdown(_ config: ClipboardConfig) -> String {
        let preset = ClipboardDropdownSizePreset.matching(width: config.popoverWidth, height: config.popoverHeight)
        return "\(preset.rawValue) · \(config.popoverWidth) × \(config.popoverHeight) px"
    }
}
