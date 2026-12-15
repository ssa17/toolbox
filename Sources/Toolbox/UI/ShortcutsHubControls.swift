import SwiftUI

/// The rounded, bordered surface every Shortcuts page toolbar control sits on.
/// Active controls take the tint, like "Press Key to Find" while it listens.
struct HubControlSurface: ViewModifier {
    var isActive = false
    var tint: Color = .indigo

    func body(content: Content) -> some View {
        content
            .background(
                isActive ? tint.opacity(0.22) : Color.primary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isActive ? tint : Color.primary.opacity(0.12), lineWidth: 1)
            )
    }
}

extension View {
    func hubControlSurface(isActive: Bool = false, tint: Color = .indigo) -> some View {
        modifier(HubControlSurface(isActive: isActive, tint: tint))
    }
}

/// Opacity for the label of a control that can't be used right now. The bordered surface stays
/// at full strength so the control is still easy to find.
private let hubDisabledOpacity = 0.45

/// One bordered toolbar button (icon + title).
struct HubToolbarButton: View {
    let title: String
    let systemImage: String
    var isEnabled = true
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .toolboxFont(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .contentShape(Rectangle())
                .menuRowHover(cornerRadius: 8, fillOpacity: 0.06, borderOpacity: 0)
                .opacity(isEnabled ? 1 : hubDisabledOpacity)
                .hubControlSurface()
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(!isEnabled)
        .help(help)
        .pointerCursor(isEnabled)
    }
}

/// Side-by-side actions sharing one bordered group, e.g. Expand All | Collapse All.
struct HubButtonGroup: View {
    struct Item: Identifiable {
        let id: String
        let title: String
        let systemImage: String
        let isEnabled: Bool
        let help: String
        let action: () -> Void
    }

    let items: [Item]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.12))
                        .frame(width: 1, height: 16)
                }
                Button(action: item.action) {
                    Label(item.title, systemImage: item.systemImage)
                        .toolboxFont(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6.5)
                        .contentShape(Rectangle())
                        .menuRowHover(cornerRadius: 0, fillOpacity: 0.06, borderOpacity: 0)
                        .opacity(item.isEnabled ? 1 : hubDisabledOpacity)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .disabled(!item.isEnabled)
                .help(item.help)
                .pointerCursor(item.isEnabled)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .hubControlSurface()
    }
}

/// An on/off chip with a check mark, tinted while on (e.g. Hide Disabled).
struct HubToggleChip: View {
    let title: String
    @Binding var isOn: Bool
    var isEnabled = true
    var tint: Color = .indigo
    let help: String

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                isOn.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                Text(title)
            }
            .toolboxFont(.caption.weight(.semibold))
            .foregroundStyle(isOn ? ToolboxTheme.readableAccentText(for: tint) : .primary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .contentShape(Rectangle())
            .menuRowHover(cornerRadius: 8, fillOpacity: 0.06, borderOpacity: 0)
            .opacity(isEnabled ? 1 : hubDisabledOpacity)
            .hubControlSurface(isActive: isOn, tint: tint)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(!isEnabled)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(help)
        .pointerCursor(isEnabled)
    }
}
