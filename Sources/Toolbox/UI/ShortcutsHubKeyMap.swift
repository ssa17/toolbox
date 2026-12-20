import SwiftUI

/// Static pieces of the Shortcuts page's Visual Key Map: the keyboard layout, keycaps, and legend.
@MainActor
enum ShortcutsHubKeyMap {
    static let rows: [[(key: String, label: String, weight: CGFloat)]] = [
        [
            ("1", "1", 1), ("2", "2", 1), ("3", "3", 1), ("4", "4", 1), ("5", "5", 1),
            ("6", "6", 1), ("7", "7", 1), ("8", "8", 1), ("9", "9", 1), ("0", "0", 1),
            ("-", "-", 1), ("=", "=", 1), ("delete", "⌫", 1.35)
        ],
        [
            ("q", "Q", 1), ("w", "W", 1), ("e", "E", 1), ("r", "R", 1), ("t", "T", 1),
            ("y", "Y", 1), ("u", "U", 1), ("i", "I", 1), ("o", "O", 1), ("p", "P", 1),
            ("[", "[", 1), ("]", "]", 1)
        ],
        [
            ("a", "A", 1), ("s", "S", 1), ("d", "D", 1), ("f", "F", 1), ("g", "G", 1),
            ("h", "H", 1), ("j", "J", 1), ("k", "K", 1), ("l", "L", 1), (";", ";", 1),
            ("'", "'", 1), ("return", "↩", 1.4)
        ],
        [
            ("z", "Z", 1), ("x", "X", 1), ("c", "C", 1), ("v", "V", 1), ("b", "B", 1),
            ("n", "N", 1), ("m", "M", 1), (",", ",", 1), (".", ".", 1), ("/", "/", 1),
            ("up", "↑", 1)
        ],
        [
            ("space", "Space", 4.5), ("left", "←", 1), ("down", "↓", 1), ("right", "→", 1)
        ]
    ]

    static var legend: some View {
        HStack(spacing: 10) {
            legendItem(color: .indigo, label: "Assigned")
            legendItem(color: .toolboxWarning, label: "System")
            legendItem(color: .secondary, label: "Available")
        }
    }

    private static func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color.opacity(0.28))
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(color.opacity(0.65), lineWidth: 0.75)
                )
                .frame(width: 10, height: 10)
            Text(label)
                .toolboxFont(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    static func keycap(
        label: String,
        weight: CGFloat,
        fill: Color,
        border: Color,
        textColor: Color
    ) -> some View {
        Text(label)
            .toolboxFont(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(textColor)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .layoutPriority(Double(weight))
            .background(fill, in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(border, lineWidth: 0.75)
            )
    }
}
