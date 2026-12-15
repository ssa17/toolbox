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

/// Overview card on the General tab: icon, title, one line of description and the
/// feature's main control on top, then a full-width footer that shows the current
/// setup and opens the place where the feature is customized.
struct WindowSnapperFeatureCard<Control: View, Extra: View, Status: View>: View {
    let title: String
    let detail: String
    let symbol: String
    let accentColor: Color
    let isOn: Bool
    let linkTitle: String
    let onOpen: () -> Void
    let control: Control
    let extra: Extra
    let status: Status

    @StateObject private var footerHover = TemplateCardHoverState()

    init(
        title: String,
        detail: String,
        symbol: String,
        accentColor: Color,
        isOn: Bool = true,
        linkTitle: String = "Customize",
        onOpen: @escaping () -> Void,
        @ViewBuilder control: () -> Control,
        @ViewBuilder extra: () -> Extra,
        @ViewBuilder status: () -> Status
    ) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.accentColor = accentColor
        self.isOn = isOn
        self.linkTitle = linkTitle
        self.onOpen = onOpen
        self.control = control()
        self.extra = extra()
        self.status = status()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius, style: .continuous)
        let readableAccent = ToolboxTheme.readableAccentText(for: accentColor)
        let isHovered = footerHover.isHovered

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isOn ? accentColor.opacity(0.17) : Color.primary.opacity(0.065))
                            .frame(width: 32, height: 32)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(
                                        isOn ? accentColor.opacity(0.28) : Color.primary.opacity(0.08),
                                        lineWidth: 0.75
                                    )
                            )
                        Image(systemName: symbol)
                            .toolboxFont(.system(size: 14, weight: .semibold))
                            .foregroundStyle(isOn ? readableAccent : Color.secondary)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .toolboxFont(.callout.weight(.semibold))
                            .foregroundStyle(isOn ? Color.primary : Color.primary.opacity(0.76))
                        Text(detail)
                            .toolboxFont(.system(size: 12))
                            .foregroundStyle(Color.primary.opacity(isOn ? 0.66 : 0.54))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    control
                }

                extra
            }
            .padding(14)
            .frame(maxHeight: .infinity, alignment: .top)

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)

            Button(action: onOpen) {
                HStack(spacing: 8) {
                    status
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    HStack(spacing: 4) {
                        Text(linkTitle)
                            .toolboxFont(.caption.weight(.semibold))
                        Image(systemName: "chevron.right")
                            .toolboxFont(.system(size: 9, weight: .bold))
                            .offset(x: isHovered ? 2 : 0)
                    }
                    .foregroundStyle(readableAccent)
                    .fixedSize()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(isHovered ? accentColor.opacity(0.10) : Color.primary.opacity(0.02))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .onHover { footerHover.isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .accessibilityLabel("\(linkTitle) \(title)")
            .pointerCursor()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            shape
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.58))
                .overlay(shape.fill(Color.primary.opacity(0.03)))
                .overlay {
                    if isOn {
                        shape.fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.045), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
        )
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                isHovered
                    ? readableAccent.opacity(0.32)
                    : (isOn ? accentColor.opacity(0.18) : Color.primary.opacity(0.10)),
                lineWidth: 1
            )
        )
        .animation(.easeOut(duration: 0.14), value: isOn)
    }
}

extension WindowSnapperFeatureCard where Extra == EmptyView {
    init(
        title: String,
        detail: String,
        symbol: String,
        accentColor: Color,
        isOn: Bool = true,
        linkTitle: String = "Customize",
        onOpen: @escaping () -> Void,
        @ViewBuilder control: () -> Control,
        @ViewBuilder status: () -> Status
    ) {
        self.init(
            title: title,
            detail: detail,
            symbol: symbol,
            accentColor: accentColor,
            isOn: isOn,
            linkTitle: linkTitle,
            onOpen: onOpen,
            control: control,
            extra: { EmptyView() },
            status: status
        )
    }
}

/// Neutral one-line notice shown at the top of a tab whose snapping method is turned off.
/// Deliberately not orange, so it never reads as a permission prompt.
struct WindowSnapperOffNotice: View {
    let title: String
    let detail: String
    let accentColor: Color
    let onTurnOn: () -> Void

    var body: some View {
        let label = HStack(alignment: .center, spacing: 10) {
            Image(systemName: "power")
                .toolboxFont(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(Color.primary.opacity(0.07), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .toolboxFont(.callout.weight(.semibold))
                Text(detail)
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        let button = Button("Turn On", action: onTurnOn)
            .buttonStyle(.toolboxSecondary(tint: accentColor))
            .controlSize(.regular)
            .pointerCursor()

        SectionCard {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    label
                    Spacer(minLength: 8)
                    button
                }
                VStack(alignment: .leading, spacing: 10) {
                    label
                    button
                }
            }
        }
    }
}

/// Card whose body stays hidden until its header is clicked. Used for the
/// "Fine-tuning" options so the General tab stays short by default.
struct WindowSnapperDisclosureCard<Content: View>: View {
    let title: String
    let summary: String
    let symbol: String
    let accentColor: Color
    var highlightKey: String? = nil
    @Binding var isExpanded: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)

        let card = VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 11) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(accentColor.opacity(0.14))
                            .frame(width: 28, height: 28)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(accentColor.opacity(0.24), lineWidth: 0.75)
                            )
                        Image(systemName: symbol)
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(ToolboxTheme.readableAccentText(for: accentColor))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .toolboxFont(.callout.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(summary)
                            .toolboxFont(.system(size: 12))
                            .foregroundStyle(Color.primary.opacity(0.68))
                    }
                    Spacer(minLength: 8)
                    Text(isExpanded ? "Hide" : "Show")
                        .toolboxFont(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .toolboxFont(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .menuRowHover(cornerRadius: 0, fillOpacity: 0.065, borderOpacity: 0)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityLabel("\(title), \(isExpanded ? "expanded" : "collapsed")")
            .pointerCursor()

            if isExpanded {
                Divider()
                    .opacity(0.55)
                VStack(alignment: .leading, spacing: 12) {
                    content()
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(
            shape
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.58))
                .overlay(shape.fill(Color.primary.opacity(0.03)))
        )
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.11), lineWidth: 1))

        if let highlightKey {
            card.toolboxSectionAnchorHighlight(key: highlightKey, color: accentColor)
        } else {
            card
        }
    }
}
