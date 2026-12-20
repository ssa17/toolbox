import SwiftUI

// Icon pickers for the Settings Appearance section: App icon colorway swatches,
// menu bar glyph tiles, and the overlapping colorway stack used as a preview in
// expand controls (Settings) and the supporter perks card (Support page).

/// Overlapping stack of colorway thumbnails with a window-colored rim around each.
/// `spread` fans them out slightly (hover affordance).
struct AppIconFanPreview: View {
    var presets: [AppIconPreset] = [.cobalt, .amber, .teal, .violet]
    var size: CGFloat = 22
    var inlayStyle: AppIconInlayStyle = .gold
    var spread: Bool = false
    /// Degrees of rotation between neighbors when spread.
    var fanAngle: Double = 4

    var body: some View {
        let overlap = size * (spread ? 0.14 : 0.36)
        let rim = max(1.5, size * 0.08)
        let middle = Double(presets.count - 1) / 2

        HStack(spacing: -overlap) {
            ForEach(Array(presets.enumerated()), id: \.element) { index, preset in
                ToolboxAppIconView(
                    size: size,
                    overridePreset: preset,
                    overrideSupporter: true,
                    overrideInlayStyle: inlayStyle,
                    applySupporterGating: false
                )
                .background(
                    RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .padding(-rim)
                )
                .rotationEffect(.degrees(spread ? (Double(index) - middle) * fanAngle : 0))
                .offset(y: spread ? abs(Double(index) - middle) * size * 0.04 : 0)
                .zIndex(Double(presets.count - index))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: spread)
        .accessibilityHidden(true)
    }
}

/// Selectable menu bar glyph shown on a miniature menu bar strip.
struct MenuBarIconStyleTile: View {
    let style: MenuBarIconStyle
    let isSelected: Bool
    let action: () -> Void

    @StateObject private var hoverState = SettingsHoverState()

    var body: some View {
        let isHovered = hoverState.isHovered
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        Button(action: action) {
            VStack(spacing: 6) {
                Image(nsImage: MenuBarController.makeStatusBarIcon(isActive: true, style: style))
                    .renderingMode(.template)
                    .foregroundStyle(.primary)
                    .frame(width: 78, height: 34)
                    .background(
                        shape.fill(
                            isSelected
                                ? ToolboxTheme.accentBlue.opacity(isHovered ? 0.18 : 0.12)
                                : Color.primary.opacity(isHovered ? 0.09 : 0.05)
                        )
                    )
                    .overlay(
                        shape.strokeBorder(
                            isSelected
                                ? ToolboxTheme.accentBlue.opacity(0.9)
                                : Color.primary.opacity(isHovered ? 0.18 : 0.10),
                            lineWidth: isSelected ? 1.5 : 1
                        )
                    )
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            SelectionCheckBadge(diameter: 15)
                                .offset(x: 4, y: -4)
                                .transition(.scale(scale: 0.4).combined(with: .opacity))
                        }
                    }

                Text(style.label)
                    .toolboxFont(.caption.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: isSelected)
        }
        .buttonStyle(ToolboxPressFeedbackButtonStyle(pressScale: 0.96, pressOpacity: 0.94))
        .focusEffectDisabled()
        .onHover { hoverState.isHovered = $0 }
        .help("Use the \(style.label) menu bar icon.")
        .accessibilityLabel("\(style.label) menu bar icon\(isSelected ? ", selected" : "")")
        .pointerCursor()
    }
}

/// Selectable colorway swatch used in the App icon customizer grid.
struct AppIconColorwayTile: View {
    let preset: AppIconPreset
    let isSelected: Bool
    let inlayStyle: AppIconInlayStyle
    /// Position in the reveal cascade (diagonal wave across the grid).
    let revealOrder: Int
    let isRevealed: Bool
    let action: () -> Void

    @StateObject private var hoverState = SettingsHoverState()

    var body: some View {
        let ringRadius: CGFloat = 18
        let isHovered = hoverState.isHovered

        Button(action: action) {
            VStack(spacing: 7) {
                ToolboxAppIconView(
                    size: 58,
                    overridePreset: preset,
                    overrideSupporter: true,
                    overrideInlayStyle: inlayStyle,
                    applySupporterGating: false
                )
                .padding(8)
                .background {
                    RoundedRectangle(cornerRadius: ringRadius, style: .continuous)
                        .fill(
                            isSelected
                                ? ToolboxTheme.accentBlue.opacity(isHovered ? 0.19 : 0.13)
                                : Color.primary.opacity(isHovered ? 0.06 : 0)
                        )
                }
                .overlay {
                    RoundedRectangle(cornerRadius: ringRadius, style: .continuous)
                        .strokeBorder(
                            isSelected
                                ? ToolboxTheme.accentBlue.opacity(0.9)
                                : Color.primary.opacity(isHovered ? 0.16 : 0),
                            lineWidth: 1.5
                        )
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        SelectionCheckBadge(diameter: 18)
                            .offset(x: 3, y: -3)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                }

                Text(preset.label)
                    .toolboxFont(.caption.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: isSelected)
        }
        .buttonStyle(ToolboxPressFeedbackButtonStyle(pressScale: 0.97, pressOpacity: 0.94))
        .focusEffectDisabled()
        .onHover { hoverState.isHovered = $0 }
        .help("Use \(preset.label) app icon colorway.")
        .accessibilityLabel("\(preset.label) colorway\(isSelected ? ", selected" : "")")
        .pointerCursor()
        .disclosureReveal(isRevealed, order: revealOrder, scale: 0.82, lift: 10)
    }
}

/// Small accent check used on selected picker tiles.
private struct SelectionCheckBadge: View {
    let diameter: CGFloat

    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: diameter * 0.5, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: diameter, height: diameter)
            .background(Circle().fill(ToolboxTheme.accentBlue))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.25))
    }
}
