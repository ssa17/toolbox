import SwiftUI

// Permission rows for the Settings page and the small feature-icon stack shared with the
// Displayed features disclosure. A granted permission is a slim, quiet row; a missing one
// is tinted orange (orange is reserved for permissions) with the single prominent action.

/// One permission: icon, title, status badge, one-line summary, the features that use it,
/// and its actions.
struct PermissionStatusCard<Actions: View>: View {
    let title: String
    let symbol: String
    let isGranted: Bool
    let isWaiting: Bool
    let summary: String
    let features: [any ToolboxModule]
    @ViewBuilder let actions: () -> Actions

    @StateObject private var hover = SettingsHoverState()

    var body: some View {
        let tint: Color = isGranted ? .toolboxSuccess : .toolboxPermission
        let shape = RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius, style: .continuous)

        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ToolboxTheme.readableAccentText(for: tint))
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.15)))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(tint.opacity(0.28), lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title)
                        .toolboxFont(.callout.weight(.semibold))
                    StatusBadge(
                        text: isGranted ? "Granted" : (isWaiting ? "Waiting…" : "Not granted"),
                        color: tint
                    )
                }
                Text(summary)
                    .toolboxFont(.caption)
                    .foregroundStyle(Color.primary.opacity(0.66))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            if !features.isEmpty {
                FeatureSymbolStack(modules: features, spread: hover.isHovered, maxShown: 5)
                    .help("Used by " + features.map(\.name).joined(separator: ", "))
            }

            HStack(spacing: 8) {
                actions()
            }
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isGranted ? 10 : 14)
        .background(
            shape.fill(
                isGranted
                    ? AnyShapeStyle(Color.primary.opacity(0.03))
                    : AnyShapeStyle(
                        LinearGradient(
                            colors: [Color.toolboxPermission.opacity(0.12), Color.toolboxPermission.opacity(0.04)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            )
        )
        .overlay(shape.strokeBorder(isGranted ? Color.primary.opacity(0.08) : Color.toolboxPermission.opacity(0.32), lineWidth: 1))
        .onHover { hover.isHovered = $0 }
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: isGranted)
    }
}

/// Quiet capsule button for secondary actions (Open Settings, Reset).
struct ToolboxQuietPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .toolboxFont(.callout.weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.06)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.11), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Overlapping chips of feature symbols, used as a compact "which features" preview.
struct FeatureSymbolStack: View {
    let modules: [any ToolboxModule]
    let spread: Bool
    var maxShown = 4

    var body: some View {
        let shown = Array(modules.prefix(maxShown))
        let extra = modules.count - shown.count

        HStack(spacing: spread ? -2 : -7) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, module in
                chip(fill: module.accentColor.opacity(0.2)) {
                    Image(systemName: module.symbolName)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: module.accentColor))
                }
                .zIndex(Double(shown.count - index))
            }
            if extra > 0 {
                chip(fill: Color.primary.opacity(0.1)) {
                    Text("+\(extra)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            if shown.isEmpty {
                chip(fill: Color.primary.opacity(0.06)) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: spread)
        .accessibilityHidden(true)
    }

    /// Tinted disc on a window-colored rim, so overlapping chips stay separated.
    private func chip<Label: View>(fill: Color, @ViewBuilder _ label: () -> Label) -> some View {
        label()
            .frame(width: 22, height: 22)
            .background(Circle().fill(fill).padding(1.5))
            .background(Circle().fill(Color(nsColor: .windowBackgroundColor)))
    }
}
