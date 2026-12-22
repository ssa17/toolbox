import SwiftUI

/// Drives the one long-lived toast panel: the words, and the shape that `HUDToast` morphs
/// underneath them.
@MainActor
final class HUDToastStageModel: ObservableObject {
    @Published private(set) var content: HUDToastContent?
    /// The island's hover card is open.
    @Published private(set) var isExpanded = false
    /// False while the shape opens (circle or notch), so the words arrive once there's room.
    @Published private(set) var contentVisible = true
    /// The curve of the latest `contentVisible` change. The stage scopes it to the words'
    /// opacity, so a fade started alongside the shape's spring can't take the spring over.
    private(set) var contentFade: Animation?
    /// Animated toast shape geometry inside the static transparent panel canvas.
    @Published private(set) var stageSize: CGSize = .zero
    @Published private(set) var stageOffsetX: CGFloat = 0
    @Published private(set) var stageOffsetY: CGFloat = 0
    @Published private(set) var stageScale: CGFloat = 1
    @Published private(set) var stageOpacity: Double = 1
    @Published private(set) var islandBottomRadius: CGFloat = 13
    /// Where the island's words sit in its shape (`HUDToastIslandPose`).
    @Published private(set) var islandWingInset: CGFloat = 0
    @Published private(set) var islandContentScale: CGFloat = 1
    @Published private(set) var islandContentDrop: CGFloat = 0
    @Published private(set) var islandShadow: Double = 1
    /// How far the panel has moved from the canvas the stage was laid out in. Never animated.
    @Published private(set) var canvasShift: CGSize = .zero

    var onAction: () -> Void = {}
    var onClose: () -> Void = {}
    var onHoverChanged: (Bool) -> Void = { _ in }

    func present(_ content: HUDToastContent) {
        isExpanded = false
        self.content = content
    }

    /// Keeps the shape where it is on screen when the panel around it changes size.
    func setCanvasShift(_ shift: CGSize) {
        canvasShift = shift
    }

    func clear() {
        isExpanded = false
        contentVisible = true
        stageSize = .zero
        stageOffsetX = 0
        stageOffsetY = 0
        stageScale = 1
        stageOpacity = 1
        islandBottomRadius = 13
        islandWingInset = 0
        islandContentScale = 1
        islandContentDrop = 0
        islandShadow = 1
        canvasShift = .zero
        content = nil
    }

    func setExpanded(_ expanded: Bool, animation: Animation?) {
        if let animation {
            withAnimation(animation) { isExpanded = expanded }
        } else {
            // Inherit any surrounding transaction (e.g. `applyStage`), instead of
            // starting a nested `withAnimation(nil)` that would cancel it.
            isExpanded = expanded
        }
    }

    func setContentVisible(_ visible: Bool, animation: Animation?) {
        contentFade = animation
        if let animation {
            withAnimation(animation) { contentVisible = visible }
        } else {
            contentVisible = visible
        }
    }

    /// Fades the words on their own curve inside the shape's transaction.
    func setContentVisible(_ visible: Bool, fade: Animation) {
        contentFade = fade
        contentVisible = visible
    }

    func applyStage(animation: Animation?, _ updates: () -> Void) {
        if let animation {
            withAnimation(animation) { updates() }
        } else {
            updates()
        }
    }

    /// Places the island's shape and words inside a panel canvas, as one piece.
    func setIslandPose(_ pose: HUDToastIslandPose, in canvas: NSRect) {
        setStageGeometry(
            size: pose.frame.size,
            offsetX: pose.frame.midX - canvas.midX,
            offsetY: canvas.maxY - pose.frame.maxY,
            islandBottomRadius: pose.bottomRadius
        )
        islandWingInset = pose.wingInset
        islandContentScale = pose.contentScale
        islandContentDrop = pose.contentDrop
        islandShadow = pose.shadow
    }

    func setStageGeometry(
        size: CGSize,
        offsetX: CGFloat = 0,
        offsetY: CGFloat = 0,
        scale: CGFloat = 1,
        opacity: Double = 1,
        islandBottomRadius: CGFloat? = nil
    ) {
        stageSize = size
        stageOffsetX = offsetX
        stageOffsetY = offsetY
        stageScale = scale
        stageOpacity = opacity
        if let islandBottomRadius {
            self.islandBottomRadius = islandBottomRadius
        }
    }
}

/// The panel's root view: chrome that fills the animated shape inside a fixed transparent canvas.
struct HUDToastStage: View {
    @ObservedObject var model: HUDToastStageModel

    var body: some View {
        Group {
            if let content = model.content, let island = content.island, content.style == .island {
                let size = model.stageSize != .zero ? model.stageSize : content.size
                // Outer clear frame fills the static panel canvas; the island animates inside it
                // without resizing the NSPanel.
                let castsShadow = island.floating || model.isExpanded
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .overlay(alignment: .top) {
                        Color.clear
                            .frame(width: size.width, height: size.height, alignment: .top)
                            .overlay(alignment: .top) {
                                HUDToastIslandBody(
                                    content: content,
                                    metrics: island,
                                    expanded: model.isExpanded,
                                    wingInset: model.islandWingInset,
                                    onAction: model.onAction,
                                    onClose: model.onClose
                                )
                                .fixedSize()
                                .scaleEffect(model.islandContentScale, anchor: .bottom)
                                .offset(y: model.islandContentDrop)
                                .animation(model.contentFade) { $0.opacity(model.contentVisible ? 1 : 0) }
                                .id(content.id)
                                .transition(.identity)
                            }
                            .hudToastIslandChrome(
                                bottomRadius: model.islandBottomRadius,
                                floating: island.floating
                            )
                            .shadow(
                                color: Color.black.opacity(castsShadow ? 0.30 * model.islandShadow : 0),
                                radius: castsShadow ? 14 : 0,
                                y: castsShadow ? 6 : 0
                            )
                            .contentShape(Rectangle())
                            .onHover { model.onHoverChanged($0) }
                            .offset(x: model.stageOffsetX, y: model.stageOffsetY)
                            .animation(nil) { $0.offset(model.canvasShift) }
                    }
                    .clipped()
            } else if let content = model.content {
                let size = model.stageSize != .zero ? model.stageSize : content.size
                let radius = content.style.cornerRadius(layout: content.layout, size: size)
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay {
                        Color.clear
                            .frame(width: size.width, height: size.height)
                            .overlay {
                                item(content)
                            }
                            .hudToastChrome(
                                content.layout,
                                style: content.style,
                                tone: content.tone,
                                since: content.shownAt,
                                cornerRadius: radius
                            )
                            .scaleEffect(model.stageScale)
                            .opacity(model.stageOpacity)
                            .shadow(color: Color.black.opacity(0.28 * model.stageOpacity), radius: 14, y: 6)
                            .contentShape(Rectangle())
                            .onHover { model.onHoverChanged($0) }
                            .offset(x: model.stageOffsetX, y: model.stageOffsetY)
                            .animation(nil) { $0.offset(model.canvasShift) }
                    }
            }
        }
    }

    private func item(_ content: HUDToastContent) -> some View {
        HUDToastBody(content: content, onAction: model.onAction, onClose: model.onClose)
            .frame(width: content.size.width, height: content.size.height)
            .animation(model.contentFade) {
                $0.scaleEffect(model.contentVisible ? 1 : 0.94)
                    .opacity(model.contentVisible ? 1 : 0)
            }
            .id(content.id)
            .transition(.identity)
    }

    /// A new toast replaces the old one rather than cross-fading over it: the old words take
    /// this long to go, and only then are they swapped for the new ones (`HUDToast.present`).
    nonisolated static let replaceGap: TimeInterval = 0.1
}

/// One toast's content without its chrome.
struct HUDToastBody: View {
    let content: HUDToastContent
    var onAction: () -> Void = {}
    var onClose: () -> Void = {}

    @Environment(\.toolboxTextSize) private var textSize

    private func scaled(_ value: CGFloat) -> CGFloat {
        textSize == .standard ? value : max(value, ceil(value * textSize.scaleFactor))
    }

    var body: some View {
        switch content.layout {
        case .pill: pill
        case .card: card
        }
    }

    private var style: HUDToastStyle { content.style }

    private var pill: some View {
        HStack(spacing: style == .minimal ? 8 : 10) {
            icon(box: scaled(style == .minimal ? 20 : 28))
            VStack(alignment: .leading, spacing: 1) {
                Text(content.title)
                    .toolboxFont(.callout.weight(style.titleWeight))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let subtitle = content.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .toolboxFont(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .padding(.horizontal, style.horizontalPadding)
        .frame(height: scaled(content.hasSubtitle ? style.subtitlePillHeight : style.pillHeight))
    }

    private var card: some View {
        HStack(alignment: .center, spacing: 12) {
            icon(box: scaled(30))
            VStack(alignment: .leading, spacing: 2) {
                Text(content.title)
                    .toolboxFont(.callout.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle = content.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let action = content.action {
                actionButton(action)
            }
            ToolboxCloseButton(help: "Dismiss", action: onClose)
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func actionButton(_ action: HUDToastAction) -> some View {
        let button = Button(action.title, action: onAction)
            .controlSize(.small)
            .fixedSize()
            .help(action.title)
            .pointerCursor()
        // Orange stays reserved for permissions (G8).
        if content.tone == .permission {
            button.buttonStyle(.toolboxProminent(.orange))
        } else {
            button.buttonStyle(.toolboxSecondary)
        }
    }

    private func icon(box: CGFloat) -> some View {
        HUDToastIcon(content: content, box: box)
    }

    static func bareSymbol(_ symbol: String) -> String {
        for suffix in [".circle.fill", ".octagon.fill", ".triangle.fill", ".circle"] where symbol.hasSuffix(suffix) {
            return String(symbol.dropLast(suffix.count))
        }
        return symbol
    }
}

/// A toast's icon in the style's treatment: a soft circle, a plain glyph, a filled circle,
/// or a dot. Shows a spinner while loading.
struct HUDToastIcon: View {
    let content: HUDToastContent
    let box: CGFloat

    private var style: HUDToastStyle { content.style }

    var body: some View {
        let color = content.tone.color
        let glyphSize: CGFloat = content.layout == .card ? 15 : (box < 26 ? 12 : 14)
        Group {
            switch style.iconTreatment {
            case .softCircle:
                ZStack {
                    Circle().fill(color.opacity(0.16))
                    glyph(size: glyphSize, color: color)
                }
                .frame(width: box, height: box)
            case .plain:
                glyph(size: glyphSize + 1, color: color)
                    .frame(width: box - 6, height: box)
            case .filledCircle:
                ZStack {
                    Circle().fill(color)
                    // Yellow is too light for a white glyph.
                    glyph(size: glyphSize - 2, color: content.tone == .warning ? Color.black.opacity(0.78) : .white, bare: true)
                }
                .frame(width: box - 4, height: box - 4)
            case .dot:
                if content.isLoading {
                    ProgressView().controlSize(.mini).tint(color)
                } else {
                    Circle().fill(color).frame(width: 8, height: 8)
                        .frame(width: 10, height: box)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// The tone's symbol, or a spinner. `bare` drops a ".circle.fill" container so a glyph
    /// can sit on a filled circle without a ring inside it.
    @ViewBuilder
    private func glyph(size: CGFloat, color: Color, bare: Bool = false) -> some View {
        if content.isLoading {
            ProgressView().controlSize(.small).tint(color)
        } else {
            Image(systemName: bare ? HUDToastBody.bareSymbol(content.symbol) : content.symbol)
                .toolboxFont(.system(size: size, weight: bare ? .bold : .semibold))
                .foregroundStyle(color)
        }
    }
}

/// A toast measured and drawn on its own, as it looks once settled. Used to size the panel,
/// and by tests and snapshots.
struct HUDToastStandalone: View {
    let content: HUDToastContent
    let fixedWidth: CGFloat?
    /// For the island: measure or draw its hover card.
    var expandedIsland = false

    var body: some View {
        if content.style == .island {
            HUDToastIslandBody(content: content, metrics: content.island ?? .sampleNotch, expanded: expandedIsland)
                .fixedSize()
                .hudToastIslandChrome(
                    expanded: expandedIsland && HUDToastIslandBody.canExpand(content),
                    floating: content.island?.floating ?? false
                )
        } else {
            plain
        }
    }

    @ViewBuilder
    private var plain: some View {
        switch content.layout {
        case .pill:
            HUDToastBody(content: content)
                .frame(minWidth: fixedWidth ?? HUDToast.minWidth, maxWidth: fixedWidth)
                .fixedSize(horizontal: fixedWidth == nil, vertical: true)
                .hudToastChrome(.pill, style: content.style, tone: content.tone, since: content.shownAt)
        case .card:
            HUDToastBody(content: content)
                .frame(width: fixedWidth.map { min($0, HUDToast.cardWidth) } ?? HUDToast.cardWidth)
                .fixedSize(horizontal: false, vertical: true)
                .hudToastChrome(.card, style: content.style, tone: content.tone, since: content.shownAt)
        }
    }
}
