import SwiftUI

// MARK: - Shortcut rows (feature pages upgrade, S3 + S9)

/// A feature page's main shortcut: title, optional one-line subtitle, the compact key-cap
/// recorder, and an optional on/off switch for features whose shortcut can be turned off
/// (Screen OCR, Port Killer, Quick Screenshot, Image Studio).
///
/// It is the deep-link target for "Edit" on the Keyboard Shortcuts hub: it carries
/// `.id(ModuleFocusAnchor.shortcuts)` and flashes when the module detail container scrolls
/// to it. Use one per page (the first shortcut); set `isFocusAnchor: false` on any others.
/// `showsHyperKeyTip` adds the short, dismissible Caps Lock tip under the row.
struct ToolboxShortcutRow: View {
    let moduleID: String
    let title: String
    var subtitle: String?
    let shortcut: ShortcutSpec
    var defaultShortcut: ShortcutSpec?
    var sourceID: String?
    var registrationKey: String?
    let accentColor: Color
    var isOn: Binding<Bool>?
    var isFocusAnchor: Bool
    var showsHyperKeyTip: Bool
    let onChange: (ShortcutSpec) -> Void

    init(
        moduleID: String,
        title: String,
        subtitle: String? = nil,
        shortcut: ShortcutSpec,
        defaultShortcut: ShortcutSpec? = nil,
        sourceID: String? = nil,
        registrationKey: String? = nil,
        accentColor: Color,
        isOn: Binding<Bool>? = nil,
        isFocusAnchor: Bool = true,
        showsHyperKeyTip: Bool = false,
        onChange: @escaping (ShortcutSpec) -> Void
    ) {
        self.moduleID = moduleID
        self.title = title
        self.subtitle = subtitle
        self.shortcut = shortcut
        self.defaultShortcut = defaultShortcut
        self.sourceID = sourceID
        self.registrationKey = registrationKey
        self.accentColor = accentColor
        self.isOn = isOn
        self.isFocusAnchor = isFocusAnchor
        self.showsHyperKeyTip = showsHyperKeyTip
        self.onChange = onChange
    }

    /// Highlight key the module detail container flashes after a deep link.
    static func highlightKey(moduleID: String) -> String {
        AnchorHighlightState.moduleKey(moduleID: moduleID, anchor: .shortcuts)
    }

    var body: some View {
        let row = VStack(alignment: .leading, spacing: 10) {
            SettingRow(title, subtitle: subtitle) {
                HStack(spacing: 10) {
                    ShortcutRecorderView(
                        shortcut: shortcut,
                        defaultShortcut: defaultShortcut,
                        sourceID: sourceID,
                        registrationKey: registrationKey,
                        accentColor: accentColor,
                        prefersCompactLayout: true,
                        onChange: onChange
                    )
                    if let isOn {
                        ToolboxSwitch(title, isOn: isOn, accentColor: accentColor)
                    }
                }
            }
            .toolboxRowAnchorHighlight(key: Self.highlightKey(moduleID: moduleID), color: accentColor)

            if showsHyperKeyTip {
                HyperKeyHintStrip()
            }
        }

        if isFocusAnchor {
            row.id(ModuleFocusAnchor.shortcuts.rawValue)
        } else {
            row
        }
    }
}

/// Shortcut inside a `ToolboxFeatureCard`'s `extra` slot, styled as a `ToolboxCardQuickRow`
/// with the compact recorder as its control. Not a deep-link anchor: pages keep their main
/// `ToolboxShortcutRow` for that.
struct ToolboxShortcutQuickRow: View {
    let title: String
    let status: String
    var symbol: String
    let shortcut: ShortcutSpec
    var defaultShortcut: ShortcutSpec?
    var sourceID: String?
    var registrationKey: String?
    let accentColor: Color
    let onChange: (ShortcutSpec) -> Void

    init(
        title: String,
        status: String,
        symbol: String = "keyboard",
        shortcut: ShortcutSpec,
        defaultShortcut: ShortcutSpec? = nil,
        sourceID: String? = nil,
        registrationKey: String? = nil,
        accentColor: Color,
        onChange: @escaping (ShortcutSpec) -> Void
    ) {
        self.title = title
        self.status = status
        self.symbol = symbol
        self.shortcut = shortcut
        self.defaultShortcut = defaultShortcut
        self.sourceID = sourceID
        self.registrationKey = registrationKey
        self.accentColor = accentColor
        self.onChange = onChange
    }

    var body: some View {
        ToolboxCardQuickRow(
            title: title,
            status: status,
            symbol: symbol,
            accentColor: accentColor,
            isOn: !shortcut.isEmpty,
            tone: shortcut.isEmpty ? .muted : .normal
        ) {
            ShortcutRecorderView(
                shortcut: shortcut,
                defaultShortcut: defaultShortcut,
                sourceID: sourceID,
                registrationKey: registrationKey,
                accentColor: accentColor,
                prefersCompactLayout: true,
                onChange: onChange
            )
        }
    }
}
