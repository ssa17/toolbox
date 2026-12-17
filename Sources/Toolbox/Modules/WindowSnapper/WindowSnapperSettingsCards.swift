import AppKit
import SwiftUI

@MainActor
final class TemplateCardHoverState: ObservableObject {
    @Published var isHovered = false
}

/// Small layout chooser tile: a mini diagram with the layout name underneath.
/// Used for the Zones and Top Panel layout pickers so all choices fit on screen at once.
struct LayoutPresetTile: View {
    let preset: DisplayPresetKind
    let isSelected: Bool
    let accentColor: Color
    var caption: String? = nil
    var reservesCaptionLine: Bool = false
    var helpText: String? = nil
    let action: () -> Void

    @StateObject private var hoverState = TemplateCardHoverState()

    var body: some View {
        let readableAccent = ToolboxTheme.readableAccentText(for: accentColor)
        let isHovered = hoverState.isHovered
        let radius: CGFloat = 8

        Button(action: action) {
            VStack(spacing: 5) {
                TemplateMiniThumbnailView(
                    preset: preset,
                    cellFill: isSelected
                        ? accentColor.opacity(0.50)
                        : Color.white.opacity(isHovered ? 0.30 : 0.20),
                    cellStroke: isSelected
                        ? readableAccent.opacity(0.95)
                        : Color.white.opacity(isHovered ? 0.52 : 0.34),
                    padding: 4,
                    cellGap: 1.5
                )
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
                .background(
                    Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.14, alpha: 1.0)),
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                )
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .toolboxFont(.system(size: 11, weight: .bold))
                            .foregroundStyle(readableAccent)
                            .background(Circle().fill(Color.black.opacity(0.72)))
                            .padding(3)
                    }
                }

                Text(preset.label)
                    .toolboxFont(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.82))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                if caption != nil || reservesCaptionLine {
                    Text(caption ?? " ")
                        .toolboxFont(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        isSelected
                            ? accentColor.opacity(isHovered ? 0.16 : 0.12)
                            : Color.primary.opacity(isHovered ? 0.06 : 0.025)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? readableAccent.opacity(0.70)
                            : Color.primary.opacity(isHovered ? 0.22 : 0.08),
                        lineWidth: isSelected ? 1.25 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        .buttonStyle(ToolboxPressFeedbackButtonStyle(pressScale: 0.97, pressOpacity: 0.9))
        .focusEffectDisabled()
        .onHover { hoverState.isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isSelected)
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .help(helpText ?? preset.label)
        .accessibilityLabel(preset.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .pointerCursor()
    }
}
