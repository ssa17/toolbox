import AppKit
import SwiftUI

/// The notch, or where one would be: the island toast grows out of it. On a MacBook with a
/// notch the toast wraps it (icon on the left, words on the right); elsewhere it hangs from
/// the top centre of the screen like one.
struct HUDToastIslandMetrics: Equatable, Sendable {
    /// 0 on screens without a notch.
    var notchWidth: CGFloat
    /// The notch's height (the menu bar's height on notched screens), or the band we draw.
    var bandHeight: CGFloat
    /// A free-standing pill under the menu bar instead of a bar hanging from the top edge
    /// (screens without a notch, when chosen in Settings).
    var floating = false

    var hasNotch: Bool { notchWidth > 0 }

    /// The resting row: hangs a few points below a notch so the words sit clear of it.
    var rowHeight: CGFloat { hasNotch ? bandHeight + 6 : bandHeight }

    /// The concave corners where the island meets the top edge, like the notch's own.
    nonisolated static let ear: CGFloat = 8
    static let noNotch = HUDToastIslandMetrics(notchWidth: 0, bandHeight: 32)
    static let floatingPill = HUDToastIslandMetrics(notchWidth: 0, bandHeight: 32, floating: true)
    /// A 14-inch MacBook Pro's notch, for previews.
    static let sampleNotch = HUDToastIslandMetrics(notchWidth: 186, bandHeight: 32)
}

/// What the island does on a screen without a notch (Settings › Toasts).
enum HUDToastIslandFallback: String, Codable, CaseIterable, Identifiable, Sendable {
    /// A black bar hanging from the top edge, where a notch would be.
    case topOfScreen = "top_of_screen"
    /// A pill floating just under the menu bar.
    case floating
    /// The Glass toast, at the chosen position.
    case glass

    nonisolated static let defaultFallback = HUDToastIslandFallback.topOfScreen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .topOfScreen: "Top of screen"
        case .floating: "Floating"
        case .glass: "Glass toast"
        }
    }

    var summary: String {
        switch self {
        case .topOfScreen: "Hangs from the top edge like a notch."
        case .floating: "A pill just under the menu bar."
        case .glass: "Uses Glass at your chosen position."
        }
    }
}

/// Where the island sits on one screen.
struct HUDToastIslandAnchor: Equatable, Sendable {
    var metrics: HUDToastIslandMetrics
    /// The notch's centre, and the screen's top edge, in screen coordinates.
    var midX: CGFloat
    var top: CGFloat
    var screenFrame: CGRect

    /// `leftAreaWidth` / `rightAreaWidth` are the menu bar areas beside the notch
    /// (`NSScreen.auxiliaryTopLeftArea` / `auxiliaryTopRightArea`).
    static func make(
        screenFrame: CGRect,
        safeAreaTop: CGFloat,
        leftAreaWidth: CGFloat?,
        rightAreaWidth: CGFloat?,
        visibleFrame: CGRect? = nil,
        withoutNotch: HUDToastIslandFallback = .topOfScreen
    ) -> HUDToastIslandAnchor {
        if safeAreaTop > 0, let left = leftAreaWidth, let right = rightAreaWidth {
            let notch = screenFrame.width - left - right
            if notch > 40, notch < screenFrame.width / 2 {
                return HUDToastIslandAnchor(
                    metrics: HUDToastIslandMetrics(notchWidth: notch, bandHeight: safeAreaTop),
                    midX: screenFrame.minX + left + notch / 2,
                    top: screenFrame.maxY,
                    screenFrame: screenFrame
                )
            }
        }
        if withoutNotch == .floating {
            let menuBarBottom = visibleFrame.map { min($0.maxY, screenFrame.maxY) } ?? screenFrame.maxY - 24
            return HUDToastIslandAnchor(
                metrics: .floatingPill,
                midX: screenFrame.midX,
                top: menuBarBottom - floatingGap,
                screenFrame: screenFrame
            )
        }
        return HUDToastIslandAnchor(
            metrics: .noNotch,
            midX: screenFrame.midX,
            top: screenFrame.maxY,
            screenFrame: screenFrame
        )
    }

    /// The floating pill's gap below the menu bar.
    nonisolated static let floatingGap: CGFloat = 6

    /// `pretendNoNotch` treats a notched screen as plain (Developer › Toasts), ending just
    /// below its menu bar so the real notch doesn't hide the middle of the island.
    @MainActor
    static func make(
        for screen: NSScreen,
        withoutNotch: HUDToastIslandFallback = .topOfScreen,
        pretendNoNotch: Bool = false
    ) -> HUDToastIslandAnchor {
        make(
            screenFrame: pretendNoNotch
                ? frameBelowNotch(screenFrame: screen.frame, safeAreaTop: screen.safeAreaInsets.top, visibleFrame: screen.visibleFrame)
                : screen.frame,
            safeAreaTop: pretendNoNotch ? 0 : screen.safeAreaInsets.top,
            leftAreaWidth: screen.auxiliaryTopLeftArea?.width,
            rightAreaWidth: screen.auxiliaryTopRightArea?.width,
            visibleFrame: screen.visibleFrame,
            withoutNotch: withoutNotch
        )
    }

    /// The part of a notched screen below its notch and menu bar; other screens whole.
    static func frameBelowNotch(screenFrame: CGRect, safeAreaTop: CGFloat, visibleFrame: CGRect) -> CGRect {
        guard safeAreaTop > 0 else { return screenFrame }
        let top = min(visibleFrame.maxY, screenFrame.maxY - safeAreaTop)
        return CGRect(x: screenFrame.minX, y: screenFrame.minY, width: screenFrame.width, height: top - screenFrame.minY)
    }

    /// Flush with the top of the screen, centred on the notch (or aligned so the left wing
    /// clears the physical notch when `leftWingWidth` is supplied), kept on screen.
    func frame(forSize size: NSSize, leftWingWidth: CGFloat? = nil) -> NSRect {
        let rawX: CGFloat
        if metrics.hasNotch, let leftWingWidth {
            rawX = (midX - metrics.notchWidth / 2 - leftWingWidth).rounded()
        } else {
            rawX = (midX - size.width / 2).rounded()
        }
        let x = min(max(rawX, screenFrame.minX), screenFrame.maxX - size.width)
        return NSRect(x: x, y: top - size.height, width: size.width, height: size.height)
    }

    /// The island out of sight before it opens to `target`: tucked entirely behind the notch,
    /// flat against the top edge, or up behind the menu bar for the floating pill.
    func hiddenFrame(for target: NSRect) -> NSRect {
        if metrics.hasNotch {
            // A little shorter than the notch, so nothing peeks out below it.
            return frame(forSize: NSSize(width: min(target.width, metrics.notchWidth), height: metrics.bandHeight - 4))
        }
        let width = (target.width * HUDToastIslandPose.hiddenWidthRatio).rounded()
        let x = (target.midX - width / 2).rounded()
        if metrics.floating {
            return NSRect(x: x, y: top + Self.floatingGap + HUDToastIslandPose.hiddenOvershoot, width: width, height: target.height)
        }
        return NSRect(x: x, y: top + HUDToastIslandPose.hiddenOvershoot, width: width, height: 0)
    }

    /// Other apps' floating windows already in the island's spot (another app's island,
    /// say): touching the top it hangs from and crossing its centre line. Wide strips like
    /// the menu bar and big windows don't count. Frames in AppKit coordinates.
    func occupants(in frames: [CGRect]) -> CGRect? {
        let hits = frames.filter { frame in
            frame.maxY >= top - 2 && frame.minY < top - 1
                && frame.minX < midX && frame.maxX > midX
                && frame.width <= screenFrame.width * 0.6
                && frame.height <= screenFrame.height / 3
        }
        return hits.dropFirst().reduce(hits.first) { $0?.union($1) }
    }

    /// Where the island opens from: out of sight, or, when something already sits there, a
    /// shape that covers it straight away so it never shows through while the island
    /// grows. Never bigger than `target`, and centred like it.
    func openingFrame(covering occupied: CGRect?, target: NSRect) -> NSRect {
        let collapsed = hiddenFrame(for: target)
        guard let occupied, !metrics.floating else { return collapsed }
        let clipped = occupied.intersection(target)
        guard !clipped.isNull, !clipped.isEmpty else { return collapsed }
        let halfWidth = max(midX - clipped.minX, clipped.maxX - midX)
        let width = min(target.width, max(collapsed.width, (halfWidth * 2).rounded(.up)))
        let height = min(target.height, max(collapsed.height, (top - clipped.minY).rounded(.up)))
        return frame(forSize: NSSize(width: width, height: height))
    }
}

/// The island's content. At rest it is one row: icon and title on the left of the notch,
/// a status chip on the right (the action's button when there is one), each side the same
/// width so it stays centred. Hovering a toast with more to say opens it into a card that
/// takes the row's place: details and buttons, below the notch.
struct HUDToastIslandBody: View {
    let content: HUDToastContent
    let metrics: HUDToastIslandMetrics
    var expanded = false
    /// How far each wing is tucked in while the island opens or closes (`HUDToastIslandPose`).
    var wingInset: CGFloat = 0
    var onAction: () -> Void = {}
    var onClose: () -> Void = {}

    /// Only toasts with a subtitle or a button have more to show.
    static func canExpand(_ content: HUDToastContent) -> Bool {
        content.layout == .card || content.hasSubtitle
    }

    /// The longest a title gets before it truncates, and the narrowest a wing gets (for the expanded card).
    static let maxWingWidth: CGFloat = 200
    static let minWingWidth: CGFloat = 96
    static let expandedWidth: CGFloat = 400
    /// The gap between wings on screens without a notch.
    static let barGap: CGFloat = 14
    static let leadingWingPadding = EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 10)
    static let trailingWingPadding = EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10)

    var body: some View {
        // The card replaces the row: the row is gone before the card's words arrive, so the
        // two never show at once while the shape grows between them.
        ZStack(alignment: .top) {
            if expanded && Self.canExpand(content) {
                expandedCard.transition(cardTransition)
            } else {
                row.transition(Self.swapTransition)
            }
        }
        .padding(.horizontal, HUDToastIslandMetrics.ear)
    }

    static let swapTransition = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.22).delay(swapGap)),
        removal: .opacity.animation(.easeOut(duration: swapGap))
    )
    nonisolated static let swapGap: TimeInterval = 0.09

    /// The card arrives scaled to the row's width and grows on the shape's own spring, so its
    /// buttons stay inside the shape's edges.
    private var cardTransition: AnyTransition {
        let fullWidth = cardWidth + HUDToastIslandMetrics.ear * 2
        let start = content.size.width > 0 ? min(1, content.size.width / fullWidth) : 1
        return .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.22).delay(Self.swapGap))
                .combined(with: .scale(scale: start, anchor: .topLeading)),
            removal: .opacity.animation(.easeOut(duration: Self.swapGap))
        )
    }

    private var expandedCard: some View {
        VStack(spacing: 0) {
            // The notch's own row stays clear.
            Color.clear.frame(height: metrics.hasNotch ? metrics.bandHeight : 0)
            details
        }
    }

    /// The open card's width: card-wide, and wider than the notch plus its wings.
    private var cardWidth: CGFloat {
        max(Self.expandedWidth, metrics.notchWidth + 2 * Self.minWingWidth + 48)
    }

    /// The resting left wing view, shared so `HUDToast` can measure its exact width.
    static func leadingWingView(content: HUDToastContent) -> some View {
        HStack(spacing: 8) {
            HUDToastIcon(content: content, box: 20)
            Text(content.title)
                .toolboxFont(.callout.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: maxWingWidth, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .padding(leadingWingPadding)
    }

    // MARK: The row

    private var row: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                HUDToastIcon(content: content, box: 20)
                Text(content.title)
                    .toolboxFont(.callout.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: Self.maxWingWidth, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            .padding(Self.leadingWingPadding)
            .offset(x: wingInset)
            Color.clear.frame(width: metrics.hasNotch ? metrics.notchWidth : Self.barGap)
            trailing
                .padding(Self.trailingWingPadding)
                .offset(x: -wingInset)
        }
        .frame(height: metrics.rowHeight)
    }

    @ViewBuilder
    private var trailing: some View {
        if let action = content.action {
            Button(action: onAction) { chip(label: action.title, showsGlyph: false) }
                .buttonStyle(.plain)
                .help(action.title)
                .pointerCursor()
        } else {
            chip(label: content.isLoading ? "Working" : content.tone.islandStatus, showsGlyph: true)
        }
    }

    /// A small tinted capsule: a spinner or the tone's glyph, and a word.
    private func chip(label: String?, showsGlyph: Bool) -> some View {
        let color = content.tone.color
        return HStack(spacing: 5) {
            if content.isLoading {
                ProgressView().controlSize(.mini).tint(color)
            } else if showsGlyph || label == nil {
                Image(systemName: HUDToastBody.bareSymbol(content.tone.defaultSymbol))
                    .toolboxFont(.system(size: 10, weight: .bold))
            }
            if let label {
                Text(label).toolboxFont(.caption.weight(.semibold))
            }
        }
        .foregroundStyle(color)
        .padding(.horizontal, label == nil ? 7 : 9)
        .frame(height: 22)
        .background(Capsule().fill(color.opacity(0.18)))
        .fixedSize()
    }

    // MARK: Expanded

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            detailText
            detailButtons
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .frame(width: cardWidth)
    }

    private var detailText: some View {
        HStack(alignment: .top, spacing: 10) {
            HUDToastIcon(content: content, box: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(content.title)
                    .toolboxFont(.callout.weight(.semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle = content.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .toolboxFont(.caption)
                        .foregroundStyle(Color.white.opacity(0.65))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var detailButtons: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            Button("Dismiss", action: onClose)
                .buttonStyle(.toolboxSecondary)
                .controlSize(.small)
                .help("Dismiss")
                .pointerCursor()
            if let action = content.action {
                actionButton(action)
            }
        }
    }

    @ViewBuilder
    private func actionButton(_ action: HUDToastAction) -> some View {
        let button = Button(action.title, action: onAction)
            .controlSize(.small)
            .help(action.title)
            .pointerCursor()
        // Orange stays reserved for permissions (G8).
        if content.tone == .permission {
            button.buttonStyle(.toolboxProminent(.orange))
        } else {
            button.buttonStyle(.toolboxProminent(.accent))
        }
    }
}

/// Black, flush with the top edge, with concave ears into the top edge and rounded bottom
/// corners, like the notch.
struct HUDToastIslandShape: Shape {
    var bottomRadius: CGFloat

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard rect.width > 0.5, rect.height > 0.5 else { return Path() }
        let ear = min(HUDToastIslandMetrics.ear, rect.width / 4, rect.height / 2)
        let left = rect.minX + ear
        let right = rect.maxX - ear
        let radius = max(0, min(bottomRadius, rect.height - ear, (right - left) / 2))
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: left, y: rect.minY + ear), control: CGPoint(x: left, y: rect.minY))
        path.addLine(to: CGPoint(x: left, y: rect.maxY - radius))
        path.addArc(
            tangent1End: CGPoint(x: left, y: rect.maxY),
            tangent2End: CGPoint(x: left + radius, y: rect.maxY),
            radius: radius
        )
        path.addLine(to: CGPoint(x: right - radius, y: rect.maxY))
        path.addArc(
            tangent1End: CGPoint(x: right, y: rect.maxY),
            tangent2End: CGPoint(x: right, y: rect.maxY - radius),
            radius: radius
        )
        path.addLine(to: CGPoint(x: right, y: rect.minY + ear))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: right, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

extension View {
    /// The island's black chrome using an explicit animatable bottom corner radius.
    @ViewBuilder
    func hudToastIslandChrome(bottomRadius: CGFloat, floating: Bool = false) -> some View {
        if floating {
            let shape = HUDToastRoundedShape(cornerRadius: bottomRadius)
            background {
                shape.fill(Color.black)
                    .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            }
            .clipShape(shape)
        } else {
            let shape = HUDToastIslandShape(bottomRadius: bottomRadius)
            background { shape.fill(Color.black) }
                .clipShape(shape)
        }
    }

    /// The island's black chrome: a slim bar at rest, a card's corners when expanded. The
    /// floating pill is fully rounded with a faint edge, since it sits over windows.
    func hudToastIslandChrome(expanded: Bool, floating: Bool = false) -> some View {
        hudToastIslandChrome(
            bottomRadius: HUDToastIslandPose.bottomRadius(expanded: expanded, floating: floating),
            floating: floating
        )
    }
}

/// An island as it looks at the top of a screen, for Settings, the gallery and snapshots.
struct HUDToastIslandPreview: View {
    let content: HUDToastContent
    var metrics: HUDToastIslandMetrics = .sampleNotch
    var expanded = false

    var body: some View {
        HUDToastIslandBody(content: content, metrics: metrics, expanded: expanded)
            .fixedSize()
            .hudToastIslandChrome(
                expanded: expanded && HUDToastIslandBody.canExpand(content),
                floating: metrics.floating
            )
            .toolboxDarkAppearance()
    }
}
