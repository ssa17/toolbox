import AppKit
import Foundation

/// Which rows the "Caps Lock as Hyper Key" section shows, in order, plus whether the
/// "Not working?" disclosure appears under it. Kept in model code so self-tests can check
/// the layout for every state (page grammar G10).
struct HyperKeySectionLayout: Equatable {
    enum Row: String, Equatable, Identifiable {
        /// On/off switch with the one-line "how to use it".
        case toggle
        /// Shared `ModulePermissionBanner` (Accessibility or Input Monitoring missing).
        case permissionBanner
        /// Neutral notice: something else remaps Caps Lock.
        case externalWarning
        /// Tap speed chips plus Custom.
        case tapSpeed
        /// Live key tester strip.
        case tryIt

        var id: String { rawValue }
    }

    let rows: [Row]
    let showsTroubleshooting: Bool

    /// Off: the switch and tap speed (still editable). On: permission banner and external
    /// remap notice when they apply, tap speed, the live tester, and "Not working?".
    static func resolve(isEnabled: Bool, needsPermission: Bool, hasExternalWarning: Bool) -> HyperKeySectionLayout {
        guard isEnabled else {
            return HyperKeySectionLayout(rows: [.toggle, .tapSpeed], showsTroubleshooting: false)
        }
        var rows: [Row] = [.toggle]
        if needsPermission { rows.append(.permissionBanner) }
        if hasExternalWarning { rows.append(.externalWarning) }
        rows += [.tapSpeed, .tryIt]
        return HyperKeySectionLayout(rows: rows, showsTroubleshooting: true)
    }
}

/// One tap speed chip.
struct HyperKeyTapSpeedPreset: Equatable {
    let label: String
    let milliseconds: Int
}

/// Copy, tap speed presets and one-line summaries for the Hyper Key section on the
/// Keyboard Shortcuts hub (page grammar G10).
enum HyperKeySettingsSummary {
    /// Deep link target: `HyperKeyHintStrip` "Set Up" and the shortcut picker navigate to
    /// `ShortcutsHubAnchor.hyperKey`, which flashes this key on the section card.
    @MainActor static var highlightKey: String { AnchorHighlightState.shortcutsKey(.hyperKey) }

    // MARK: Section

    static let sectionTitle = "Caps Lock as Hyper Key"
    static let switchTitle = "Use Caps Lock as Hyper Key"

    static func switchSubtitle(isEnabled: Bool) -> String {
        isEnabled
            ? "Hold Caps Lock for ⌃ ⌥ ⌘. Tap it for Caps Lock."
            : "Off. Caps Lock works as usual."
    }

    // MARK: Tap speed

    static let tapSpeedTitle = "Tap speed"

    static let tapSpeedPresets: [HyperKeyTapSpeedPreset] = [
        HyperKeyTapSpeedPreset(label: "Quick", milliseconds: 180),
        HyperKeyTapSpeedPreset(label: "Normal", milliseconds: HyperKeyConfig.defaultTapThresholdMs),
        HyperKeyTapSpeedPreset(label: "Relaxed", milliseconds: 350)
    ]

    /// Custom keeps the full range the old slider offered.
    static let customTapRange: ClosedRange<Int> = HyperKeyConfig.minTapThresholdMs...HyperKeyConfig.maxTapThresholdMs
    static let customTapStep = 10
    static var customTapHelp: String {
        "Enter \(customTapRange.lowerBound) to \(customTapRange.upperBound) ms"
    }

    /// Chip name for a saved value: a preset name, or "Custom".
    static func tapSpeedLabel(_ milliseconds: Int) -> String {
        tapSpeedPresets.first { $0.milliseconds == milliseconds }?.label ?? "Custom"
    }

    static func tapSpeedSubtitle(_ milliseconds: Int) -> String {
        "Presses under \(milliseconds) ms toggle Caps Lock."
    }

    static func tapSpeedHelp(_ preset: HyperKeyTapSpeedPreset) -> String {
        "Presses under \(preset.milliseconds) ms count as a tap"
    }

    /// What a chip or the Custom field writes to `hyperKey.tapThresholdMs`.
    static func committedTapThreshold(_ milliseconds: Int) -> Int {
        HyperKeyConfig.clampedTapThresholdMs(milliseconds)
    }

    // MARK: External remap notice

    static let externalWarningTitle = "Caps Lock is remapped elsewhere"

    // MARK: Try it

    static let tryItTitle = "Try it"
    static let tryItIdle = "Press Caps Lock alone, or with another key."

    static func tryItStatus(isRunning: Bool) -> String {
        isRunning ? "Listening" : "Standby"
    }

    // MARK: Not working?

    static let troubleshootingTitle = "Not working?"

    /// Disclosure summary: what needs a look first, else what it holds.
    static func troubleshootingSummary(missing: [ModulePermissionNeed.Kind], hasExternalWarning: Bool) -> String {
        if hasExternalWarning { return "Caps Lock is mapped to another key." }
        if !missing.isEmpty { return permissionsStatus(missing: missing) }
        return "Modifier keys, permissions, and Shift shortcuts."
    }

    static let modifierKeysTitle = "Modifier keys"
    static let modifierKeysHint = "In Keyboard settings, keep Caps Lock set to Caps Lock."
    static let openKeyboardSettingsTitle = "Open Keyboard Settings"
    static let openKeyboardSettingsHelp = "Open System Settings at Keyboard."

    static let permissionsTitle = "Permissions"
    static let permissionsMenuTitle = "Manage"
    static let permissionsMenuHelp = "Open permission settings or reset a permission."

    /// One line for the permissions row, from the kinds that are missing.
    static func permissionsStatus(missing: [ModulePermissionNeed.Kind]) -> String {
        let names = missing.map(\.title)
        switch names.count {
        case 0: return "Accessibility and Input Monitoring are allowed."
        case 1: return "\(names[0]) is not allowed yet."
        default: return "Accessibility and Input Monitoring are not allowed yet."
        }
    }

    static func openPermissionTitle(_ kind: ModulePermissionNeed.Kind) -> String {
        "Open \(kind.title) Settings"
    }

    static func resetPermissionTitle(_ kind: ModulePermissionNeed.Kind) -> String {
        "Reset \(kind.title)"
    }

    /// Resetting a permission that is still allowed turns Hyper Key off until it is
    /// allowed again, so only that case asks first.
    static func needsResetConfirmation(isGranted: Bool) -> Bool { isGranted }

    static func resetConfirmTitle(_ kind: ModulePermissionNeed.Kind) -> String {
        "Reset \(kind.title)?"
    }

    static func resetConfirmMessage(_ kind: ModulePermissionNeed.Kind) -> String {
        "Hyper Key stops until you allow \(kind.title) again."
    }

    static let resetConfirmButton = "Reset"

    static let shiftTitle = "Shortcuts with Shift"
    static let shiftHint = "Advanced shortcuts use Caps Lock plus ⇧ Shift."

    /// The two permissions Hyper Key needs, in the order the section lists them.
    static let permissionKinds: [ModulePermissionNeed.Kind] = [.accessibility, .inputMonitoring]

    // MARK: Keyboard Shortcuts link (module page)

    static let hubSectionTitle = "Keyboard shortcuts"
    static let hubRowTitle = "All feature shortcuts"
    static let hubRowSubtitle = "Search, test, and change every shortcut."
    static let hubButtonTitle = "Open Keyboard Shortcuts"

    // MARK: Actions

    /// Opens System Settings > Keyboard, where Modifier Keys lives.
    @MainActor
    static func openKeyboardSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Keyboard-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.keyboard"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    /// Every fixed string in the section, for the copy self-test.
    static var allStaticCopy: [String] {
        [
            sectionTitle, switchTitle, switchSubtitle(isEnabled: true), switchSubtitle(isEnabled: false),
            tapSpeedTitle, customTapHelp, externalWarningTitle, tryItTitle, tryItIdle,
            tryItStatus(isRunning: true), tryItStatus(isRunning: false),
            troubleshootingTitle, modifierKeysTitle, modifierKeysHint, openKeyboardSettingsTitle,
            openKeyboardSettingsHelp, permissionsTitle, permissionsMenuTitle, permissionsMenuHelp,
            resetConfirmButton, shiftTitle, shiftHint,
            hubSectionTitle, hubRowTitle, hubRowSubtitle, hubButtonTitle
        ]
    }
}
