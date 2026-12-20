import SwiftUI

/// Short tip that Caps Lock Hyper Key can press ⌃ ⌥ ⌘ (feature pages upgrade, S8).
/// **Set Up** opens the Hyper Key section of Keyboard Shortcuts; ✕ hides the tip on every
/// page for good (`general.hyperKeyTipDismissed`, which never restarts features). It is
/// also hidden while the Hyper Key is on. Upgraded pages show it only inside their first
/// `ToolboxShortcutRow` (`showsHyperKeyTip: true`).
struct HyperKeyHintStrip: View {
    static let defaultMessage = "Tip: Caps Lock can press ⌃ ⌥ ⌘ for you."

    var message: String = HyperKeyHintStrip.defaultMessage

    @ObservedObject private var configManager = ConfigManager.shared

    /// Whether the tip shows for `config`: Hyper Key off and the tip not dismissed.
    static func isVisible(in config: ToolboxConfig) -> Bool {
        !config.hyperKey.enabled && !config.general.hyperKeyTipDismissed
    }

    private var indigoText: Color {
        ToolboxTheme.readableAccentText(for: .indigo)
    }

    var body: some View {
        if Self.isVisible(in: configManager.config) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    hintLabel
                    Spacer(minLength: 8)
                    actions
                }

                VStack(alignment: .leading, spacing: 8) {
                    hintLabel
                    HStack {
                        Spacer(minLength: 0)
                        actions
                    }
                }
            }
            .padding(.leading, 11)
            .padding(.trailing, 7)
            .padding(.vertical, 6)
            .background(Color.indigo.opacity(0.075), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.indigo.opacity(0.20), lineWidth: 0.75)
            )
        }
    }

    private var hintLabel: some View {
        HStack(spacing: 7) {
            Image(systemName: "capslock.fill")
                .toolboxFont(.system(size: 11, weight: .semibold))
                .foregroundStyle(indigoText)
            Text(message)
                .toolboxFont(.caption)
                .foregroundStyle(Color.primary.opacity(0.80))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actions: some View {
        HStack(spacing: 4) {
            Button {
                MainWindowController.shared.navState.navigate(toShortcutsAnchor: .hyperKey)
            } label: {
                Text("Set Up")
                    .toolboxFont(.caption.weight(.semibold))
                    .foregroundStyle(indigoText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Color.indigo.opacity(0.16), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.indigo.opacity(0.30), lineWidth: 0.75)
                    )
                    .menuRowHover(cornerRadius: 999, color: .indigo, fillOpacity: 0.08, borderOpacity: 0.25)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .fixedSize(horizontal: true, vertical: false)
            .help("Set up Caps Lock Hyper Key")
            .pointerCursor()

            Button {
                configManager.config.general.hyperKeyTipDismissed = true
            } label: {
                Image(systemName: "xmark")
                    .toolboxFont(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Circle())
                    .menuRowHover(cornerRadius: 999, fillOpacity: 0.08, borderOpacity: 0)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityLabel("Dismiss tip")
            .help("Hide this tip")
            .pointerCursor()
        }
    }
}
