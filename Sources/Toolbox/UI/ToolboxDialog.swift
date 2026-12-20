import SwiftUI

// One look and one motion for every Toolbox dialog: the same raised surface as the app's
// cards, a header with an icon tile, title and status badge, the dialog's own content, and
// a footer with at most one prominent button. `ToolboxDialogHost` shows them over the main
// window with a dimmed backdrop.

extension ToolboxTheme {
    static let dialogCornerRadius: CGFloat = 14
    /// Default dialog width; content that needs more room passes its own.
    static let dialogWidth: CGFloat = 440
}

// MARK: - Surface

/// The app's raised surface: window colour, the card layers, an optional tint wash, and a
/// hairline stroke. Shared by dialogs, the permission drag card and the update window.
struct ToolboxSurface: ViewModifier {
    var tint: Color?
    var cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                shape
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .overlay(shape.fill(Color(nsColor: .controlBackgroundColor).opacity(0.58)))
                    .overlay(shape.fill(Color.primary.opacity(0.03)))
                    .overlay {
                        if let tint {
                            shape.fill(
                                LinearGradient(
                                    colors: [tint.opacity(0.07), .clear],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        }
                    }
            )
            .overlay(shape.strokeBorder(tint?.opacity(0.26) ?? Color.primary.opacity(0.12), lineWidth: 1))
            .clipShape(shape)
    }
}

extension View {
    func toolboxSurface(tint: Color? = nil, cornerRadius: CGFloat = ToolboxTheme.cardCornerRadius) -> some View {
        modifier(ToolboxSurface(tint: tint, cornerRadius: cornerRadius))
    }
}

// MARK: - Pieces

/// The small round × used by dialogs and floating cards.
struct ToolboxCloseButton: View {
    var help: String = "Close"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .toolboxFont(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .background(Color.primary.opacity(0.07), in: Circle())
                .menuRowHover(cornerRadius: 11)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityLabel(help)
        .help(help)
        .pointerCursor()
    }
}

/// A tinted rounded tile with a symbol, as on feature cards.
struct ToolboxIconTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 32

    var body: some View {
        let radius = size * 0.25
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(tint.opacity(0.17))
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(tint.opacity(0.28), lineWidth: 0.75)
            Image(systemName: symbol)
                .toolboxFont(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(ToolboxTheme.readableAccentText(for: tint))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A row inside a dialog's content: icon tile, title, one line of detail.
struct ToolboxDialogRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ToolboxIconTile(symbol: symbol, tint: tint, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .toolboxFont(.callout.weight(.semibold))
                Text(detail)
                    .toolboxFont(.system(size: 12))
                    .foregroundStyle(Color.primary.opacity(0.66))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A grouped list of rows, drawn like a section card.
struct ToolboxDialogGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

// MARK: - Dialog

enum ToolboxDialogIcon {
    case symbol(String)
    case appIcon
}

struct ToolboxDialogBadge {
    let text: String
    let color: Color
}

/// Header, content and footer in the app's dialog layout.
struct ToolboxDialog<Content: View, Footer: View>: View {
    var icon: ToolboxDialogIcon
    var tint: Color
    var title: String
    var subtitle: String?
    var badge: ToolboxDialogBadge?
    var width: CGFloat
    var onClose: (() -> Void)?
    let content: () -> Content
    let footer: () -> Footer

    init(
        icon: ToolboxDialogIcon,
        tint: Color,
        title: String,
        subtitle: String? = nil,
        badge: ToolboxDialogBadge? = nil,
        width: CGFloat = ToolboxTheme.dialogWidth,
        onClose: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.icon = icon
        self.tint = tint
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.width = width
        self.onClose = onClose
        self.content = content
        self.footer = footer
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                header
                content()
            }
            .padding(20)

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)

            HStack(spacing: 8) {
                footer()
            }
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .background(Color.primary.opacity(0.02))
        }
        .frame(width: width)
        .toolboxSurface(tint: tint, cornerRadius: ToolboxTheme.dialogCornerRadius)
        .toolboxDarkAppearance()
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            iconView

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title)
                        .toolboxFont(.system(size: 16, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let badge {
                        StatusBadge(text: badge.text, color: badge.color)
                    }
                }
                if let subtitle {
                    Text(subtitle)
                        .toolboxFont(.system(size: 12.5))
                        .foregroundStyle(Color.primary.opacity(0.66))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onClose {
                ToolboxCloseButton(action: onClose)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var iconView: some View {
        switch icon {
        case .symbol(let name):
            ToolboxIconTile(symbol: name, tint: tint, size: 40)
        case .appIcon:
            Image(nsImage: NSApp.applicationIconImage ?? NSImage(named: NSImage.applicationIconName) ?? NSImage())
                .resizable()
                .interpolation(.high)
                .frame(width: 44, height: 44)
                .shadow(color: .black.opacity(0.3), radius: 3, y: 1.5)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Host

/// The dialogs the main window can show. One at a time; the host picks the first active.
enum ToolboxDialogID: Hashable, CaseIterable {
    case accessibilityOnboarding
    case developerPIN
    case supporterThanks
}

/// Dims the window and brings the active dialog in: the backdrop fades, the dialog rises a
/// few points while growing from 97 %. Closing is quicker and shrinks it slightly.
struct ToolboxDialogHost<Dialog: View>: View {
    let active: ToolboxDialogID?
    let onBackdropTap: () -> Void
    @ViewBuilder let dialog: (ToolboxDialogID) -> Dialog
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static var backdropOpacity: Double { 0.45 }
    static var entranceRise: CGFloat { 8 }
    static var entranceScale: CGFloat { 0.97 }

    var body: some View {
        ZStack {
            if let active {
                Color.black.opacity(Self.backdropOpacity)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onBackdropTap)
                    .transition(backdropTransition)

                dialog(active)
                    .environment(\.toolboxInsideModal, true)
                    .accessibilityAddTraits(.isModal)
                    .shadow(color: .black.opacity(0.35), radius: 24, x: 0, y: 10)
                    .padding(24)
                    .id(active)
                    .transition(cardTransition)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { PointerCursorNSView.modalSuppressionActive = active != nil }
        .onDisappear { PointerCursorNSView.modalSuppressionActive = false }
        .onChange(of: active) { _, newValue in
            PointerCursorNSView.modalSuppressionActive = newValue != nil
        }
    }

    private var backdropTransition: AnyTransition {
        guard !ToolboxMotion.isAutomatedRun else { return .identity }
        return .asymmetric(
            insertion: .opacity.animation(ToolboxMotion.animation(ToolboxMotion.normal, reduceMotion: reduceMotion)),
            removal: .opacity.animation(ToolboxMotion.animation(ToolboxMotion.fast, reduceMotion: reduceMotion))
        )
    }

    private var cardTransition: AnyTransition {
        guard !ToolboxMotion.isAutomatedRun else { return .identity }
        if reduceMotion {
            return .opacity.animation(.easeOut(duration: ToolboxMotion.fast))
        }
        return .asymmetric(
            insertion: .scale(scale: Self.entranceScale)
                .combined(with: .offset(y: Self.entranceRise))
                .combined(with: .opacity)
                .animation(ToolboxMotion.easeOut(ToolboxMotion.slow)),
            removal: .scale(scale: Self.entranceScale)
                .combined(with: .opacity)
                .animation(ToolboxMotion.easeOut(ToolboxMotion.fast))
        )
    }
}

/// Snapshot helper: a dialog on the window colour, padded like the host draws it.
struct ToolboxDialogSnapshotFrame<Dialog: View>: View {
    @ViewBuilder let dialog: () -> Dialog

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            Color.black.opacity(ToolboxDialogHost<EmptyView>.backdropOpacity)
            dialog()
                .shadow(color: .black.opacity(0.35), radius: 24, x: 0, y: 10)
                .padding(24)
        }
        .toolboxDarkAppearance()
    }
}
