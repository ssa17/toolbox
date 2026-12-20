import AppKit
import SwiftUI

/// State shared by the panel controller and the card view.
@MainActor
final class PermissionHelperModel: ObservableObject {
    @Published var kind: ModulePermissionNeed.Kind
    @Published var phase: PermissionHelperPhase
    /// True while the panel is on screen; looping motion pauses otherwise.
    @Published var isOnScreen = false

    let appName: String
    let appIcon: NSImage
    let bundleURL: URL

    var onClose: () -> Void = {}
    var onDragBegan: () -> Void = {}
    var onDragEnded: () -> Void = {}
    var onRevealInFinder: () -> Void = {}

    init(
        kind: ModulePermissionNeed.Kind,
        phase: PermissionHelperPhase = .waitingForSettings,
        bundleURL: URL = Bundle.main.bundleURL
    ) {
        self.kind = kind
        self.phase = phase
        self.bundleURL = bundleURL
        self.appName = PermissionHelperSummary.appName
        self.appIcon = NSWorkspace.shared.icon(forFile: bundleURL.path)
    }

    var isGranted: Bool { phase == .granted }
}

/// The floating card under System Settings' app list. Same grammar as the app's feature
/// cards: icon tile, title with a status badge, one line of detail, the main element, and
/// a footer with the live status on the left and a link on the right.
struct PermissionHelperView: View {
    @ObservedObject var model: PermissionHelperModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 340
    static let mainRowHeight: CGFloat = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                header
                ZStack {
                    if model.isGranted {
                        PermissionHelperSuccessRow(kind: model.kind, motionEnabled: motionEnabled)
                            .transition(swapTransition)
                    } else {
                        PermissionHelperDragWell(model: model, motionEnabled: motionEnabled)
                            .transition(swapTransition)
                    }
                }
                .frame(height: Self.mainRowHeight)
            }
            .padding(14)

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)

            footer
        }
        .frame(width: Self.width, alignment: .leading)
        .toolboxSurface(tint: tint)
        .animation(stateAnimation, value: model.isGranted)
        .toolboxDarkAppearance()
    }

    private var tint: Color { model.isGranted ? .toolboxSuccess : .toolboxPermission }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            ToolboxIconTile(symbol: PermissionHelperSummary.symbol(for: model.kind), tint: tint)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(PermissionHelperSummary.title(for: model.kind))
                        .toolboxFont(.callout.weight(.semibold))
                        .lineLimit(1)
                    StatusBadge(text: PermissionHelperSummary.badge(granted: model.isGranted), color: tint)
                }
                Text(PermissionHelperSummary.detail(appName: model.appName, granted: model.isGranted))
                    .toolboxFont(.system(size: 12))
                    .foregroundStyle(Color.primary.opacity(0.66))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ToolboxCloseButton(help: PermissionHelperSummary.closeHelp, action: model.onClose)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                PermissionHelperStatusDot(
                    color: tint,
                    isPulsing: !model.isGranted && motionEnabled && model.isOnScreen
                )
                Text(model.isGranted ? PermissionHelperSummary.grantedStatus : PermissionHelperSummary.waitingStatus)
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            PermissionHelperFooterLink(
                title: model.isGranted ? PermissionHelperSummary.doneLink : PermissionHelperSummary.finderLink,
                tint: tint,
                action: model.isGranted ? model.onClose : model.onRevealInFinder
            )
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 36)
        .background(Color.primary.opacity(0.02))
    }

    // MARK: Motion

    private var motionEnabled: Bool { !reduceMotion && !ToolboxMotion.isAutomatedRun }

    private var stateAnimation: Animation? {
        guard !ToolboxMotion.isAutomatedRun else { return nil }
        return ToolboxMotion.animation(ToolboxMotion.slow, reduceMotion: reduceMotion)
    }

    private var swapTransition: AnyTransition {
        motionEnabled
            ? .asymmetric(
                insertion: .scale(scale: 0.94).combined(with: .opacity),
                removal: .opacity
            )
            : .opacity
    }
}

// MARK: - Drag well

/// Hover and press state for the drag well (`@State` is a macro and unavailable under
/// CommandLineTools builds).
@MainActor
private final class PermissionHelperPointerState: ObservableObject {
    @Published var isHovered = false
    @Published var isPressed = false
}

/// The thing to drag: Toolbox's icon and name in a dashed drop-style well, with an arrow
/// that drifts up toward the list. The drag and click handling sit on top in
/// `AppBundleDragSource`.
private struct PermissionHelperDragWell: View {
    @ObservedObject var model: PermissionHelperModel
    let motionEnabled: Bool
    @StateObject private var pointer = PermissionHelperPointerState()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let isHovered = pointer.isHovered
        let isPressed = pointer.isPressed

        HStack(spacing: 12) {
            Image(nsImage: model.appIcon)
                .resizable()
                .interpolation(.high)
                .frame(width: 38, height: 38)
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1.5)

            VStack(alignment: .leading, spacing: 2) {
                Text(model.appName)
                    .toolboxFont(.callout.weight(.semibold))
                    .lineLimit(1)
                Text(PermissionHelperSummary.wellCaption)
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            PermissionHelperDragHint(isAnimating: motionEnabled && model.isOnScreen, isHovered: isHovered)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(Color.toolboxPermission.opacity(isHovered ? 0.12 : 0.065)))
        .overlay(
            shape.strokeBorder(
                Color.toolboxPermission.opacity(isHovered ? 0.62 : 0.38),
                style: StrokeStyle(lineWidth: 1, dash: [4, 3])
            )
        )
        .offset(y: isHovered && !isPressed && motionEnabled ? -2 : 0)
        .scaleEffect(isPressed && motionEnabled ? 0.97 : 1)
        .animation(motionEnabled ? ToolboxMotion.easeOut(ToolboxMotion.fast) : nil, value: isHovered)
        .animation(motionEnabled ? ToolboxMotion.easeOut(ToolboxMotion.fast) : nil, value: isPressed)
        .overlay(
            AppBundleDragSource(
                bundleURL: model.bundleURL,
                onHoverChanged: { pointer.isHovered = $0 },
                onPressChanged: { pointer.isPressed = $0 },
                onDragBegan: { model.onDragBegan() },
                onDragEnded: { model.onDragEnded() },
                onClick: { model.onRevealInFinder() }
            )
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Drag \(model.appName) into System Settings")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.onRevealInFinder() }
    }
}

/// Small orange disc with an arrow that drifts up and fades, pointing at the list above.
private struct PermissionHelperDragHint: View {
    let isAnimating: Bool
    let isHovered: Bool

    static let period: Double = 1.6

    var body: some View {
        PermissionHelperClock(isRunning: isAnimating) { time in
            let progress = (time.truncatingRemainder(dividingBy: Self.period)) / Self.period
            // Rise for the first 70 %, then rest: a calm "this way" rather than a bounce.
            let rise = min(progress / 0.7, 1)
            let eased = 1 - pow(1 - rise, 3)
            ZStack {
                Circle()
                    .fill(Color.toolboxPermission.opacity(isHovered ? 0.24 : 0.16))
                Image(systemName: "arrow.up")
                    .toolboxFont(.system(size: 12, weight: .bold))
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: .toolboxPermission))
                    .offset(y: isAnimating ? 4 - eased * 8 : 0)
                    .opacity(isAnimating ? (progress < 0.7 ? 0.35 + 0.65 * sin(eased * .pi) : 0.35) : 1)
            }
            .frame(width: 28, height: 28)
            .clipShape(Circle())
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Granted row

@MainActor
private final class PermissionHelperDrawState: ObservableObject {
    @Published var drawn = false
}

private struct PermissionHelperSuccessRow: View {
    let kind: ModulePermissionNeed.Kind
    let motionEnabled: Bool
    @StateObject private var draw = PermissionHelperDrawState()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.toolboxSuccess.opacity(0.18))
                Circle().strokeBorder(Color.toolboxSuccess.opacity(0.4), lineWidth: 1)
                PermissionHelperCheckShape()
                    .trim(from: 0, to: draw.drawn ? 1 : 0)
                    .stroke(
                        ToolboxTheme.readableAccentText(for: .toolboxSuccess),
                        style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 15, height: 12)
            }
            .frame(width: 38, height: 38)
            .scaleEffect(draw.drawn ? 1 : 0.82)

            VStack(alignment: .leading, spacing: 2) {
                Text(PermissionHelperSummary.successTitle(for: kind))
                    .toolboxFont(.callout.weight(.semibold))
                    .lineLimit(1)
                Text(PermissionHelperSummary.successCaption)
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(Color.toolboxSuccess.opacity(0.08)))
        .overlay(shape.strokeBorder(Color.toolboxSuccess.opacity(0.3), lineWidth: 1))
        .onAppear {
            guard motionEnabled else {
                draw.drawn = true
                return
            }
            withAnimation(ToolboxMotion.easeOut(ToolboxMotion.slow).delay(0.08)) {
                draw.drawn = true
            }
        }
    }
}

/// A check mark drawn as one stroke, so `trim` can draw it on.
struct PermissionHelperCheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.05))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}

// MARK: - Footer parts

private struct PermissionHelperStatusDot: View {
    let color: Color
    let isPulsing: Bool

    static let period: Double = 1.4

    var body: some View {
        PermissionHelperClock(isRunning: isPulsing) { time in
            let progress = (time.truncatingRemainder(dividingBy: Self.period)) / Self.period
            ZStack {
                Circle()
                    .fill(color.opacity(isPulsing ? 0.45 * (1 - progress) : 0))
                    .frame(width: 6 + 8 * progress, height: 6 + 8 * progress)
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
            }
            .frame(width: 14, height: 14)
        }
        .accessibilityHidden(true)
    }
}

@MainActor
private final class PermissionHelperLinkHover: ObservableObject {
    @Published var isHovered = false
}

private struct PermissionHelperFooterLink: View {
    let title: String
    let tint: Color
    let action: () -> Void
    @StateObject private var hover = PermissionHelperLinkHover()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                    .toolboxFont(.caption.weight(.semibold))
                Image(systemName: "chevron.right")
                    .toolboxFont(.system(size: 9, weight: .bold))
                    .offset(x: hover.isHovered && !reduceMotion ? 2 : 0)
            }
            .foregroundStyle(ToolboxTheme.readableAccentText(for: tint))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(tint.opacity(hover.isHovered ? 0.12 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hover.isHovered = $0 }
        .animation(ToolboxMotion.animation(ToolboxMotion.fast, reduceMotion: reduceMotion), value: hover.isHovered)
        .pointerCursor()
    }
}

/// Drives looping motion from one clock; renders a still frame (time 0) when stopped, so
/// Reduce Motion, snapshots and a hidden panel cost nothing.
private struct PermissionHelperClock<Content: View>: View {
    let isRunning: Bool
    @ViewBuilder let content: (Double) -> Content

    var body: some View {
        if isRunning {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                content(context.date.timeIntervalSinceReferenceDate)
            }
        } else {
            content(0)
        }
    }
}
