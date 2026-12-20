import AppKit
import SwiftUI

@MainActor
private final class FeatureCardHoverState: ObservableObject {
    @Published var isHovered = false
}

/// Overview card for a settings General tab: icon, title, one line of description and the
/// feature's main control on top, then a full-width footer that shows the current
/// setup and opens the place where the feature is customized.
struct ToolboxFeatureCard<Control: View, Extra: View, Status: View>: View {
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

    @StateObject private var footerHover = FeatureCardHoverState()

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

extension ToolboxFeatureCard where Extra == EmptyView {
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

/// Neutral one-line notice shown at the top of a settings tab whose feature is turned off
/// (and, with `symbol: "pause.fill"` and `buttonTitle: "Resume"`, on feature pages while
/// Toolbox is paused). Deliberately not orange, so it never reads as a permission prompt.
struct ToolboxOffNotice: View {
    let title: String
    let detail: String
    let accentColor: Color
    var symbol: String = "power"
    var buttonTitle: String = "Turn On"
    let onTurnOn: () -> Void

    init(
        title: String,
        detail: String,
        accentColor: Color,
        symbol: String = "power",
        buttonTitle: String = "Turn On",
        onTurnOn: @escaping () -> Void
    ) {
        self.title = title
        self.detail = detail
        self.accentColor = accentColor
        self.symbol = symbol
        self.buttonTitle = buttonTitle
        self.onTurnOn = onTurnOn
    }

    var body: some View {
        let label = HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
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

        let button = Button(buttonTitle, action: onTurnOn)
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
/// "Fine-tuning" options so a General tab stays short by default.
struct ToolboxDisclosureCard<Content: View>: View {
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

/// Color of a `ToolboxCardQuickRow` status line.
enum ToolboxCardQuickRowTone: Equatable {
    /// Secondary text.
    case normal
    /// Dimmer text, for "off" or "nothing set yet".
    case muted
    /// Readable accent text, for "do this next" (e.g. pick a profile).
    case attention
    /// Readable orange text, for a missing permission.
    case permission
}

/// Icon and border colors of a `ToolboxCardQuickRow`. `standard` covers on and off; pages
/// with more states pass their own.
struct ToolboxCardQuickRowAppearance {
    var iconTint: Color
    var iconFill: Color
    var border: Color

    static func standard(isOn: Bool, accentColor: Color) -> ToolboxCardQuickRowAppearance {
        isOn
            ? ToolboxCardQuickRowAppearance(
                iconTint: ToolboxTheme.readableAccentText(for: accentColor),
                iconFill: accentColor.opacity(0.16),
                border: accentColor.opacity(0.30)
            )
            : ToolboxCardQuickRowAppearance(
                iconTint: .secondary,
                iconFill: Color.primary.opacity(0.07),
                border: Color.primary.opacity(0.08)
            )
    }
}

/// Quick setting inside a `ToolboxFeatureCard`'s `extra` slot (feature pages upgrade, S4):
/// round icon, title, one-line status, and a trailing control (usually a `ToolboxSwitch`).
/// Optional content (a picker, a shortcut) appears under a divider while `revealsContent`
/// is true.
struct ToolboxCardQuickRow<Trailing: View, Revealed: View>: View {
    typealias Tone = ToolboxCardQuickRowTone
    typealias Appearance = ToolboxCardQuickRowAppearance

    let title: String
    let status: String
    let symbol: String
    let accentColor: Color
    let isOn: Bool
    let tone: Tone
    let appearance: Appearance
    let revealsContent: Bool
    let trailing: Trailing
    let revealed: Revealed

    init(
        title: String,
        status: String,
        symbol: String,
        accentColor: Color,
        isOn: Bool,
        tone: Tone = .normal,
        appearance: Appearance? = nil,
        revealsContent: Bool,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder revealed: () -> Revealed
    ) {
        self.title = title
        self.status = status
        self.symbol = symbol
        self.accentColor = accentColor
        self.isOn = isOn
        self.tone = tone
        self.appearance = appearance ?? .standard(isOn: isOn, accentColor: accentColor)
        self.revealsContent = revealsContent
        self.trailing = trailing()
        self.revealed = revealed()
    }

    static func statusColor(for tone: Tone, accentColor: Color) -> Color {
        switch tone {
        case .normal: return .secondary
        case .muted: return Color.secondary.opacity(0.72)
        case .attention: return ToolboxTheme.readableAccentText(for: accentColor)
        case .permission: return ToolboxTheme.readableAccentText(for: .toolboxPermission)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .toolboxFont(.system(size: 11, weight: .bold))
                    .foregroundStyle(appearance.iconTint)
                    .frame(width: 26, height: 26)
                    .background(appearance.iconFill, in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .toolboxFont(.callout.weight(.medium))
                    Text(status)
                        .toolboxFont(.caption)
                        .foregroundStyle(Self.statusColor(for: tone, accentColor: accentColor))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                trailing
            }

            if revealsContent {
                Divider()
                    .opacity(0.55)

                revealed
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(appearance.border, lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.16), value: isOn)
    }
}

extension ToolboxCardQuickRow where Revealed == EmptyView {
    init(
        title: String,
        status: String,
        symbol: String,
        accentColor: Color,
        isOn: Bool,
        tone: Tone = .normal,
        appearance: Appearance? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(
            title: title,
            status: status,
            symbol: symbol,
            accentColor: accentColor,
            isOn: isOn,
            tone: tone,
            appearance: appearance,
            revealsContent: false,
            trailing: trailing,
            revealed: { EmptyView() }
        )
    }
}
