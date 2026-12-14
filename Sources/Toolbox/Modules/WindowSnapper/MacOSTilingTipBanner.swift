import SwiftUI

/// Wording for the "turn off macOS window tiling" recommendation. The banner and the
/// one-time HUD toast both read it, so the dashboard, the Window Snapper page and the toast
/// can't drift apart again.
enum MacOSTilingTip {
    static let title = "Turn off macOS window tiling"
    static let reason = "macOS also snaps windows when you drag them, so you'd see two previews."
    static let settingsButtonTitle = "Desktop & Dock Settings…"
    static let disclosureTitle = "Which settings?"
    static let settingsLocation = "In Desktop & Dock › Windows:"

    /// How often the banner re-reads the tiling settings while it's on screen, so it
    /// disappears as soon as they're turned off in System Settings.
    static let refreshInterval: Duration = .seconds(2)
}

/// Recommends turning off macOS's own drag tiling while Window Snapper snaps drags. Shown
/// on the dashboard and the Window Snapper page.
///
/// Deliberately styled as a Window Snapper tip, not a permission banner: neutral card,
/// Window Snapper's own icon in indigo, and a bordered button. The orange card, warning
/// triangle and orange prominent button belong to the permission banners (Accessibility,
/// Screen Recording), and reusing them made people read this as a "Dock permission".
/// Window Snapper still works with macOS tiling on; both just react to the same drag.
struct MacOSTilingTipBanner: View {
    /// Disclosure state. An `ObservableObject` rather than `@State`, which is a macro that
    /// CommandLineTools-only builds can't expand (see AGENTS.md).
    final class UIState: ObservableObject {
        @Published var showsSettingNames: Bool

        init(showsSettingNames: Bool) {
            self.showsSettingNames = showsSettingNames
        }
    }

    @ObservedObject var module: WindowSnapperModule
    @StateObject private var uiState: UIState

    init(module: WindowSnapperModule, showsSettingNames: Bool = false) {
        self.module = module
        _uiState = StateObject(wrappedValue: UIState(showsSettingNames: showsSettingNames))
    }

    var body: some View {
        let labels = module.sequoiaConflictStatus.activeSettingLabels
        SectionCard {
            HStack(alignment: .top, spacing: 12) {
                icon

                VStack(alignment: .leading, spacing: 3) {
                    Text(MacOSTilingTip.title)
                        .toolboxFont(.headline)
                    Text(MacOSTilingTip.reason)
                        .toolboxFont(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    // "Which settings?" on the left, the button bottom-right like the other
                    // dashboard cards; stacked when the card is too narrow for one row.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .center, spacing: 12) {
                            if !labels.isEmpty {
                                disclosureToggle
                            }
                            Spacer(minLength: 12)
                            settingsButton
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            if !labels.isEmpty {
                                disclosureToggle
                            }
                            settingsButton
                        }
                    }
                    .padding(.top, 6)

                    if uiState.showsSettingNames && !labels.isEmpty {
                        settingNames(labels)
                            .padding(.top, 6)
                    }
                }
                .textSelection(.enabled)
            }
        }
        .task {
            // Re-read while visible so the tip goes away as soon as tiling is turned off,
            // without a manual Re-check button.
            while !Task.isCancelled {
                try? await Task.sleep(for: MacOSTilingTip.refreshInterval)
                guard !Task.isCancelled else { return }
                module.refreshSequoiaConflictStatus()
            }
        }
    }

    private var icon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(module.accentColor.opacity(0.14))
                .frame(width: 32, height: 32)
            Image(systemName: module.symbolName)
                .toolboxFont(.callout.weight(.semibold))
                .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
        }
    }

    private var disclosureToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                uiState.showsSettingNames.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.right")
                    .toolboxFont(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(uiState.showsSettingNames ? 90 : 0))
                Text(MacOSTilingTip.disclosureTitle)
                    .toolboxFont(.caption.weight(.medium))
            }
            .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .fixedSize()
        .pointerCursor()
        .accessibilityValue(uiState.showsSettingNames ? "Expanded" : "Collapsed")
    }

    private func settingNames(_ labels: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(MacOSTilingTip.settingsLocation)
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
            ForEach(labels, id: \.self) { label in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•")
                        .foregroundStyle(.secondary)
                    Text(label)
                        .foregroundStyle(.primary.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .toolboxFont(.caption)
            }
        }
        .padding(.leading, 14)
    }

    private var settingsButton: some View {
        Button(MacOSTilingTip.settingsButtonTitle) {
            WindowSnapperModule.openDesktopAndDockSettings()
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .fixedSize()
        .pointerCursor()
    }
}
