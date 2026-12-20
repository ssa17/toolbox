import SwiftUI

/// One row in the main window's sidebar: icon, title, optional count or status badge, and
/// the blue selected state. `indent` nests a row under a collapsible group.
struct SidebarItemButton: View {
    let title: String
    let symbol: String
    var symbolColor: Color = .secondary
    let isSelected: Bool
    var badge: String? = nil
    var badgeColor: Color = .blue
    var indent: CGFloat = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(isSelected ? .white : symbolColor)
                    .frame(width: 16)
                Text(title)
                    .toolboxFont(.callout)
                    .lineLimit(1)
                Spacer()
                if let badge {
                    Text(badge)
                        .toolboxFont(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(isSelected ? ToolboxTheme.accentBlue : .white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(isSelected ? Color.white : badgeColor, in: Capsule())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(ToolboxTheme.accentBlue)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.12), .clear],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                        )
                }
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .menuRowHover(
                cornerRadius: 8,
                fillOpacity: isSelected ? 0 : 0.055,
                borderOpacity: isSelected ? 0 : 0.08
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .pointerCursor()
        .padding(.leading, indent)
    }
}
