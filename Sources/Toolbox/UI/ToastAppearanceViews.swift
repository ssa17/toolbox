import SwiftUI

/// One toast style as a selectable tile: a real mini toast on a wallpaper-like backdrop.
struct ToastStyleTile: View {
    let style: HUDToastStyle
    let isSelected: Bool
    var accentColor: Color = ToolboxTheme.accentBlue
    /// Position in the reveal cascade (diagonal wave across the grid).
    var revealOrder: Int = 0
    var isRevealed: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    ToastBackdrop()
                    if style == .island {
                        // At the top of a small screen, wrapping a notch.
                        VStack(spacing: 0) {
                            Rectangle().fill(Color.black.opacity(0.45)).frame(height: 19)
                            Spacer(minLength: 0)
                        }
                        HUDToastIslandPreview(
                            content: HUDToast.content(title: "Copied", symbol: "doc.on.clipboard", tone: .success, style: .island),
                            metrics: HUDToastIslandMetrics(notchWidth: 56, bandHeight: 30)
                        )
                        .scaleEffect(0.47, anchor: .top)
                        .frame(maxHeight: .infinity, alignment: .top)
                    } else {
                        VStack(spacing: 6) {
                            HUDToast.makeToastView(title: "Copied", symbol: "doc.on.clipboard", tone: .success, style: style)
                            HUDToast.makeToastView(title: "Shortcut in use", tone: .warning, style: style)
                        }
                        .scaleEffect(0.62)
                    }
                }
                .frame(width: 150, height: 92)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(isSelected ? accentColor : Color.primary.opacity(0.12), lineWidth: isSelected ? 2 : 1)
                )
                .allowsHitTesting(false)

                Text(style.title)
                    .toolboxFont(.caption.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(style.summary)
        .accessibilityLabel("\(style.title) toast style")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .pointerCursor()
        .disclosureReveal(isRevealed, order: revealOrder, scale: 0.86, lift: 8)
    }
}

/// A small 36pt preview of the current toast style for the Settings summary row.
struct ToastSummaryBadge: View {
    let style: HUDToastStyle

    var body: some View {
        ZStack {
            ToastBackdrop()
            if style == .island {
                VStack(spacing: 0) {
                    HStack(spacing: 2) {
                        Circle()
                            .fill(Color.toolboxSuccess)
                            .frame(width: 4, height: 4)
                        Capsule()
                            .fill(Color.white.opacity(0.92))
                            .frame(width: 9, height: 1.5)
                        Spacer(minLength: 0)
                        Capsule()
                            .fill(Color.white.opacity(0.55))
                            .frame(width: 4, height: 1.5)
                    }
                    .padding(.horizontal, 4)
                    .frame(width: 28, height: 12)
                    .background(Capsule().fill(Color.black))
                    .padding(.top, 3)
                    Spacer(minLength: 0)
                }
            } else {
                HUDToast.makeToastView(title: "Copied", symbol: "doc.on.clipboard", tone: .success, style: style)
                    .scaleEffect(0.28)
            }
        }
        .frame(width: 36, height: 36)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .accessibilityHidden(true)
    }
}

/// Overlapping chips of toast tones, used as the compact preview inside Customize.
struct ToastToneStack: View {
    let spread: Bool
    private let tones: [HUDToastTone] = [.success, .warning, .info]
    private let symbols: [String] = ["checkmark", "exclamationmark", "info"]

    var body: some View {
        HStack(spacing: spread ? -2 : -7) {
            ForEach(Array(tones.enumerated()), id: \.offset) { index, tone in
                Image(systemName: symbols[index])
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: tone.color))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(tone.color.opacity(0.2)).padding(1.5))
                    .background(Circle().fill(Color(nsColor: .windowBackgroundColor)))
                    .zIndex(Double(tones.count - index))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: spread)
        .accessibilityHidden(true)
    }
}

/// A muted wallpaper-like backdrop so frosted and tinted styles show what they do.
struct ToastBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.16, green: 0.20, blue: 0.33),
                    Color(red: 0.28, green: 0.18, blue: 0.30),
                    Color(red: 0.12, green: 0.22, blue: 0.24)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(Color(red: 0.95, green: 0.55, blue: 0.35).opacity(0.35))
                .frame(width: 160)
                .blur(radius: 40)
                .offset(x: 140, y: -30)
            Circle()
                .fill(Color(red: 0.35, green: 0.65, blue: 0.95).opacity(0.3))
                .frame(width: 200)
                .blur(radius: 50)
                .offset(x: -120, y: 40)
        }
    }
}

/// A small screen showing where toasts land for a placement, with menu bar and Dock.
struct ToastPlacementDiagram: View {
    let placement: HUDToastPlacement
    let style: HUDToastStyle

    static let screen = CGSize(width: 240, height: 150)
    /// The diagram's scale: a 1512 × 944 pt display.
    private static let scale: CGFloat = 240 / 1512
    private static let menuBar: CGFloat = 6
    private static let dock: CGFloat = 10

    var body: some View {
        let visible = NSRect(
            x: 0, y: Self.dock / Self.scale,
            width: 1512, height: (Self.screen.height - Self.menuBar - Self.dock) / Self.scale
        )
        let toast = placement.frame(forSize: NSSize(width: 260, height: style.pillHeight), inVisibleFrame: visible)
        // AppKit y grows upward; flip into the diagram.
        let x = toast.minX * Self.scale
        let y = Self.screen.height - (toast.maxY * Self.scale)
        let w = toast.width * Self.scale
        let h = max(5, toast.height * Self.scale)

        return ZStack(alignment: .topLeading) {
            ToastBackdrop()
            Rectangle().fill(Color.black.opacity(0.45)).frame(height: Self.menuBar)
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.white.opacity(0.18))
                .frame(width: 110, height: Self.dock - 3)
                .offset(x: (Self.screen.width - 110) / 2, y: Self.screen.height - Self.dock + 1)
            if style.ignoresPlacement {
                // The island wraps the notch at the very top.
                HUDToastIslandShape(bottomRadius: 3)
                    .fill(Color.black)
                    .frame(width: 76, height: 8)
                    .offset(x: (Self.screen.width - 76) / 2, y: 0)
            } else {
                RoundedRectangle(cornerRadius: style.cornerRadius(layout: .pill, height: h), style: .circular)
                    .fill(Color.white.opacity(0.9))
                    .overlay(
                        RoundedRectangle(cornerRadius: style.cornerRadius(layout: .pill, height: h), style: .circular)
                            .strokeBorder(Color.white.opacity(0.5), lineWidth: 0.5)
                    )
                    .frame(width: w, height: h)
                    .offset(x: x, y: y)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            }
        }
        .frame(width: Self.screen.width, height: Self.screen.height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
        .animation(ToolboxMotion.easeOut(ToolboxMotion.normal), value: placement)
        .accessibilityLabel(style.ignoresPlacement ? "Toasts wrap the notch" : "Toast placement: \(placement.title)")
    }
}
