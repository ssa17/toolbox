import AppKit
import SwiftUI

@MainActor
private final class ToolboxControlHoverState: ObservableObject {
    @Published var isHovered = false
}

internal struct ToolboxButtonMetrics {
    let font: ToolboxFont
    let hPad: CGFloat
    let minHeight: CGFloat
    let radius: CGFloat

    static func forControlSize(_ controlSize: ControlSize, weight: Font.Weight = .semibold) -> ToolboxButtonMetrics {
        switch controlSize {
        case .mini:
            return ToolboxButtonMetrics(font: .system(size: 11, weight: weight), hPad: 8, minHeight: 20, radius: 5.5)
        case .small:
            return ToolboxButtonMetrics(font: .caption.weight(weight), hPad: 10, minHeight: 24, radius: 6.5)
        case .regular:
            return ToolboxButtonMetrics(font: .callout.weight(weight), hPad: 12, minHeight: 28, radius: 7.5)
        case .large:
            return ToolboxButtonMetrics(font: .callout.weight(weight), hPad: 14, minHeight: 34, radius: 8.5)
        case .extraLarge:
            return ToolboxButtonMetrics(font: .callout.weight(weight), hPad: 16, minHeight: 38, radius: 9.5)
        @unknown default:
            return ToolboxButtonMetrics(font: .callout.weight(weight), hPad: 12, minHeight: 28, radius: 7.5)
        }
    }
}

/// Modern dark-mode secondary button style matching the height, corner radius, and polish
/// of `ToolboxProminentButtonStyle` and `ToolboxDestructiveButtonStyle`.
struct ToolboxSecondaryButtonStyle: ButtonStyle {
    var tint: Color? = nil
    var isSquare: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        ToolboxSecondaryButtonBody(configuration: configuration, tint: tint, isSquare: isSquare)
    }
}

private struct ToolboxSecondaryButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let tint: Color?
    let isSquare: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @StateObject private var hoverState = ToolboxControlHoverState()

    var body: some View {
        let m = ToolboxButtonMetrics.forControlSize(controlSize, weight: tint != nil ? .semibold : .medium)
        let shape = RoundedRectangle(cornerRadius: m.radius, style: .continuous)
        let isHovered = isEnabled && hoverState.isHovered
        let isPressed = isEnabled && configuration.isPressed
        let readableTint = tint.map { ToolboxTheme.readableAccentText(for: $0) }

        configuration.label
            .toolboxFont(m.font)
            .foregroundStyle(
                readableTint.map { isEnabled ? $0 : $0.opacity(0.42) }
                    ?? (isEnabled ? Color.primary.opacity(0.92) : Color.primary.opacity(0.38))
            )
            .padding(.horizontal, isSquare ? 0 : m.hPad)
            .frame(minWidth: isSquare ? m.minHeight : nil, minHeight: m.minHeight)
            .background {
                ZStack {
                    if let tint {
                        shape.fill(
                            tint.opacity(isEnabled ? (isPressed ? 0.28 : (isHovered ? 0.21 : 0.14)) : 0.05)
                        )
                    } else {
                        shape.fill(
                            Color.primary.opacity(isEnabled ? (isPressed ? 0.15 : (isHovered ? 0.11 : 0.065)) : 0.03)
                        )
                        if isEnabled {
                            shape.fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.045), Color.clear],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    readableTint.map {
                        $0.opacity(isEnabled ? (isHovered ? 0.56 : 0.36) : 0.14)
                    } ?? Color.primary.opacity(isEnabled ? (isHovered ? 0.25 : 0.14) : 0.07),
                    lineWidth: 0.75
                )
            )
            .contentShape(shape)
            .scaleEffect(isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.10), value: isPressed)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { hoverState.isHovered = isEnabled && $0 }
            .onChange(of: isEnabled) { _, enabled in
                if !enabled { hoverState.isHovered = false }
            }
            .onReceive(NotificationCenter.default.publisher(for: .toolboxMenuBarPopoverDidClose)) { _ in
                hoverState.isHovered = false
            }
    }
}

extension ButtonStyle where Self == ToolboxSecondaryButtonStyle {
    static var toolboxSecondary: ToolboxSecondaryButtonStyle {
        ToolboxSecondaryButtonStyle()
    }

    static var toolboxSecondaryIcon: ToolboxSecondaryButtonStyle {
        ToolboxSecondaryButtonStyle(isSquare: true)
    }

    static func toolboxSecondary(tint: Color, isSquare: Bool = false) -> ToolboxSecondaryButtonStyle {
        ToolboxSecondaryButtonStyle(tint: tint, isSquare: isSquare)
    }
}

// MARK: - Native Dark NSMenu Backing for Custom-Styled Menu & Dropdown Buttons

/// Declarative item for `ToolboxMenuButton`, `ToolboxIconMenuButton`, and `ToolboxDropdownMenu`.
enum ToolboxMenuItem {
    case action(
        title: String,
        symbolName: String? = nil,
        isSelected: Bool = false,
        isDisabled: Bool = false,
        isDestructive: Bool = false,
        handler: @MainActor () -> Void
    )
    case divider
}

@MainActor
private final class ToolboxMenuCallbackTarget: NSObject {
    let handler: @MainActor () -> Void

    init(handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    @objc func invoke(_ sender: Any?) {
        handler()
    }
}

@MainActor
private final class ToolboxMenuAnchorState: ObservableObject {
    @Published var isHovered = false
    weak var anchorView: NSView?
    var activeTargets: [ToolboxMenuCallbackTarget] = []

    func present(items: [ToolboxMenuItem], matchAnchorWidth: Bool) {
        guard let view = anchorView, !items.isEmpty else { return }

        let menu = NSMenu(title: "")
        menu.appearance = ToolboxTheme.darkAppearance
        menu.autoenablesItems = false
        if matchAnchorWidth {
            menu.minimumWidth = max(view.bounds.width, 160)
        }
        activeTargets.removeAll()

        for entry in items {
            switch entry {
            case .divider:
                menu.addItem(.separator())
            case .action(let title, let symbolName, let isSelected, let isDisabled, let isDestructive, let handler):
                let target = ToolboxMenuCallbackTarget(handler: handler)
                activeTargets.append(target)

                let item = NSMenuItem(
                    title: title,
                    action: isDisabled ? nil : #selector(ToolboxMenuCallbackTarget.invoke(_:)),
                    keyEquivalent: ""
                )
                item.target = isDisabled ? nil : target
                item.isEnabled = !isDisabled
                item.state = isSelected ? .on : .off

                if isDestructive {
                    let red = NSColor.systemRed
                    item.attributedTitle = NSAttributedString(
                        string: title,
                        attributes: [.foregroundColor: isDisabled ? red.withAlphaComponent(0.45) : red]
                    )
                }

                if let symbolName,
                   let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title) {
                    let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
                    if isDestructive {
                        let colorConfig = config.applying(NSImage.SymbolConfiguration(paletteColors: [.systemRed]))
                        item.image = image.withSymbolConfiguration(colorConfig) ?? image
                    } else {
                        item.image = image.withSymbolConfiguration(config) ?? image
                    }
                }
                menu.addItem(item)
            }
        }

        let origin = NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 4 : -4)
        menu.popUp(positioning: nil, at: origin, in: view)
    }
}

/// Hands the menu an AppKit view to pop up from. `anchorView` isn't published, so setting it
/// during a view update is safe and needs no deferred task; updates only touch it when the
/// view actually changed.
private struct ToolboxMenuAnchorView: NSViewRepresentable {
    let state: ToolboxMenuAnchorState

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        state.anchorView = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if state.anchorView !== nsView {
            state.anchorView = nsView
        }
    }
}

/// Modern dark-mode action menu button with full SwiftUI glass chrome and a single chevron.
struct ToolboxMenuButton: View {
    let title: String
    var symbolName: String? = nil
    var tint: Color? = nil
    let items: () -> [ToolboxMenuItem]

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @StateObject private var anchor = ToolboxMenuAnchorState()

    var body: some View {
        Button {
            anchor.present(items: items(), matchAnchorWidth: false)
        } label: {
            HStack(spacing: 5) {
                if let symbolName {
                    Image(systemName: symbolName)
                        .toolboxFont(.system(size: controlSize == .small ? 10.5 : 11.5, weight: .semibold))
                        .foregroundStyle(
                            tint.map { ToolboxTheme.readableAccentText(for: $0) }
                                ?? Color.primary.opacity(0.76)
                        )
                }
                Text(title)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .toolboxFont(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(ToolboxSecondaryButtonStyle(tint: tint))
        .focusEffectDisabled()
        .fixedSize()
        .accessibilityHint("Opens a menu")
        .background(ToolboxMenuAnchorView(state: anchor))
        .pointerCursor(isEnabled)
    }
}

/// Modern square icon-only menu button (e.g. `⋯` overflow menus) without duplicate chevron indicators.
struct ToolboxIconMenuButton: View {
    var symbolName: String = "ellipsis"
    var accessibilityTitle: String = "More options"
    let items: () -> [ToolboxMenuItem]

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @StateObject private var anchor = ToolboxMenuAnchorState()

    var body: some View {
        Button {
            anchor.present(items: items(), matchAnchorWidth: false)
        } label: {
            Image(systemName: symbolName)
                .toolboxFont(.system(size: controlSize == .small ? 11.5 : 13, weight: .semibold))
        }
        .buttonStyle(.toolboxSecondaryIcon)
        .focusEffectDisabled()
        .fixedSize()
        .accessibilityLabel(accessibilityTitle)
        .accessibilityHint("Opens a menu")
        .background(ToolboxMenuAnchorView(state: anchor))
        .pointerCursor(isEnabled)
    }
}

/// Modern dark-mode dropdown picker replacing stock AppKit popup bezels.
struct ToolboxDropdownMenu: View {
    let title: String
    var isPlaceholder: Bool = false
    var symbolName: String? = nil
    var accentColor: Color = ToolboxTheme.accentBlue
    var isEmphasized: Bool = false
    var width: CGFloat? = nil
    let items: () -> [ToolboxMenuItem]

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @StateObject private var anchor = ToolboxMenuAnchorState()

    var body: some View {
        let m = ToolboxButtonMetrics.forControlSize(controlSize, weight: .medium)
        let shape = RoundedRectangle(cornerRadius: m.radius, style: .continuous)
        let isHovered = isEnabled && anchor.isHovered
        let readableAccent = ToolboxTheme.readableAccentText(for: accentColor)

        Button {
            anchor.present(items: items(), matchAnchorWidth: true)
        } label: {
            HStack(spacing: 6) {
                if let symbolName {
                    Image(systemName: symbolName)
                        .toolboxFont(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(
                            !isEnabled
                                ? Color.secondary.opacity(0.45)
                                : (isEmphasized ? readableAccent : Color.secondary)
                        )
                }

                Text(title)
                    .toolboxFont(m.font)
                    .foregroundStyle(
                        !isEnabled
                            ? Color.primary.opacity(0.38)
                            : (isPlaceholder
                                ? (isEmphasized ? readableAccent : Color.secondary)
                                : Color.primary.opacity(0.92))
                    )
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 6)

                Image(systemName: "chevron.up.chevron.down")
                    .toolboxFont(.system(size: 9, weight: .semibold))
                    .foregroundStyle(
                        !isEnabled
                            ? Color.secondary.opacity(0.4)
                            : (isEmphasized ? readableAccent.opacity(0.85) : Color.secondary)
                    )
            }
            .padding(.horizontal, 10)
            .frame(width: width, height: m.minHeight)
            .background {
                if isEmphasized && isEnabled {
                    shape.fill(accentColor.opacity(isHovered ? 0.18 : 0.12))
                } else {
                    ZStack {
                        shape.fill(Color.primary.opacity(isEnabled ? (isHovered ? 0.11 : 0.065) : 0.03))
                        if isEnabled {
                            shape.fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.045), Color.clear],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    !isEnabled
                        ? Color.primary.opacity(0.07)
                        : (isEmphasized
                            ? readableAccent.opacity(isHovered ? 0.80 : 0.58)
                            : Color.primary.opacity(isHovered ? 0.25 : 0.14)),
                    lineWidth: isEmphasized ? 1.0 : 0.75
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(ToolboxPressFeedbackButtonStyle(pressScale: 0.985, pressOpacity: 0.92))
        .focusEffectDisabled()
        .accessibilityValue(isPlaceholder ? "None selected" : title)
        .accessibilityHint("Opens a pop-up menu")
        .background(ToolboxMenuAnchorView(state: anchor))
        .onHover { anchor.isHovered = isEnabled && $0 }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled { anchor.isHovered = false }
        }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isEmphasized)
        .pointerCursor(isEnabled)
    }
}

/// Modern dark-mode recessed text field with subtle focus ring, replacing default AppKit `.roundedBorder`.
struct ToolboxTextField: View {
    let placeholder: String
    @Binding var text: String
    var symbolName: String? = nil
    var accentColor: Color = ToolboxTheme.accentBlue

    @FocusState private var isFocused: Bool
    @StateObject private var hoverState = ToolboxControlHoverState()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)
        let readableAccent = ToolboxTheme.readableAccentText(for: accentColor)

        HStack(spacing: 7) {
            if let symbolName {
                Image(systemName: symbolName)
                    .toolboxFont(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isFocused ? readableAccent : .secondary)
            }

            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .toolboxFont(.callout.weight(.medium))
                .focused($isFocused)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 28)
        .background(
            shape
                .fill(Color.black.opacity(0.26))
                .overlay(shape.fill(Color.primary.opacity(isFocused ? 0.045 : 0.025)))
        )
        .overlay(
            shape.strokeBorder(
                isFocused
                    ? readableAccent.opacity(0.75)
                    : Color.primary.opacity(hoverState.isHovered ? 0.24 : 0.14),
                lineWidth: isFocused ? 1.25 : 0.75
            )
        )
        .onHover { hoverState.isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isFocused)
        .animation(.easeOut(duration: 0.12), value: hoverState.isHovered)
    }
}
