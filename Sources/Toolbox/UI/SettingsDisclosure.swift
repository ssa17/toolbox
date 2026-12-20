import SwiftUI

// Shared expand/collapse building blocks for Settings sections that hide detail
// behind a summary row (App icon colorways, Displayed features). One owner for the
// open/close choreography so every disclosure on the page moves the same way.

/// Shared motion switches.
enum ToolboxMotion {
    /// True for `--self-test` and `--snapshot-ui` runs: these check or capture a page
    /// right after a change, so page-level motion (switch transitions, intro cascades)
    /// is skipped and every view lands in its final state at once.
    static let isAutomatedRun = CommandLine.arguments.contains("--self-test")
        || CommandLine.arguments.contains("--snapshot-ui")
}

/// Open/closed state plus a second, slightly later "content revealed" flag that
/// drives the staggered cascade of the items inside.
@MainActor
final class SettingsDisclosureState: ObservableObject {
    @Published private(set) var isExpanded = false
    @Published private(set) var contentRevealed = false
    private var revealWorkItem: DispatchWorkItem?

    func toggle(reduceMotion: Bool) {
        setExpanded(!isExpanded, animated: true, reduceMotion: reduceMotion)
    }

    func setExpanded(_ expanded: Bool, animated: Bool, reduceMotion: Bool) {
        revealWorkItem?.cancel()
        revealWorkItem = nil
        guard animated else {
            // Also suppress the views' implicit `.animation` modifiers so deep links and
            // snapshots land in the final state immediately.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                isExpanded = expanded
                contentRevealed = expanded
            }
            return
        }
        if expanded {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.86)) {
                isExpanded = true
            }
            // Let the panel start opening before items cascade in.
            let work = DispatchWorkItem { [weak self] in self?.contentRevealed = true }
            revealWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0 : 0.06), execute: work)
        } else {
            contentRevealed = false
            withAnimation(reduceMotion ? .easeOut(duration: 0.16) : .spring(response: 0.34, dampingFraction: 0.92)) {
                isExpanded = false
            }
        }
    }
}

@MainActor
final class SettingsHoverState: ObservableObject {
    @Published var isHovered = false
}

extension AnyTransition {
    /// Panel insertion/removal for disclosure content. Items inside cascade via `disclosureReveal`.
    static var settingsDisclosurePanel: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: -6)),
            removal: .opacity.animation(.easeOut(duration: 0.12))
        )
    }
}

private struct DisclosureRevealModifier: ViewModifier {
    let revealed: Bool
    let order: Int
    let step: Double
    let scale: CGFloat
    let lift: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(revealed ? 1 : 0)
            .scaleEffect(revealed || reduceMotion ? 1 : scale)
            .offset(y: revealed || reduceMotion ? 0 : lift)
            .animation(
                revealed
                    ? (reduceMotion
                        ? .easeOut(duration: 0.18)
                        : .spring(response: 0.44, dampingFraction: 0.72).delay(Double(order) * step))
                    : .easeOut(duration: 0.1),
                value: revealed
            )
    }
}

extension View {
    /// Staggered entrance for an item inside a disclosure panel: fades, lifts and
    /// (optionally) scales in `order * step` seconds after the panel opens.
    func disclosureReveal(
        _ revealed: Bool,
        order: Int,
        step: Double = 0.035,
        scale: CGFloat = 1,
        lift: CGFloat = 8
    ) -> some View {
        modifier(DisclosureRevealModifier(revealed: revealed, order: order, step: step, scale: scale, lift: lift))
    }
}

/// Capsule expand control: a preview of what's inside, a label, and a chevron that
/// flips. The preview folds away once open, and the pill switches to the accent tint.
struct SettingsDisclosurePill<Preview: View>: View {
    let isExpanded: Bool
    let isHovered: Bool
    var collapsedLabel: String = "Customize"
    var expandedLabel: String = "Done"
    @ViewBuilder let preview: (_ spread: Bool) -> Preview

    var body: some View {
        let accentText = ToolboxTheme.readableAccentText(for: ToolboxTheme.accentBlue)

        HStack(spacing: 10) {
            preview(isHovered && !isExpanded)
                .opacity(isExpanded ? 0 : 1)
                .scaleEffect(isExpanded ? 0.7 : 1, anchor: .trailing)
                .frame(width: isExpanded ? 0 : nil, alignment: .trailing)
                .clipped()

            Text(isExpanded ? expandedLabel : collapsedLabel)
                .toolboxFont(.callout.weight(.semibold))
                .foregroundStyle(isExpanded ? accentText : .primary)
                .contentTransition(.opacity)

            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isExpanded ? accentText : .secondary)
                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                .frame(width: 20, height: 20)
                .background(
                    Circle().fill(
                        isExpanded
                            ? ToolboxTheme.accentBlue.opacity(0.16)
                            : Color.primary.opacity(isHovered ? 0.10 : 0.06)
                    )
                )
        }
        .padding(.leading, isExpanded ? 14 : 8)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(
                    isExpanded
                        ? ToolboxTheme.accentBlue.opacity(0.10)
                        : Color.primary.opacity(isHovered ? 0.075 : 0.045)
                )
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    isExpanded
                        ? ToolboxTheme.accentBlue.opacity(0.35)
                        : Color.primary.opacity(isHovered ? 0.16 : 0.10),
                    lineWidth: 1
                )
        )
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: isHovered)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: isExpanded)
    }
}

/// Whole-row click target for a disclosure summary: hover wash, tap to toggle,
/// tooltip, button accessibility, pointer cursor. `content` gets the hover state so
/// the row's pill can react.
struct SettingsDisclosureHeader<Content: View>: View {
    @ObservedObject var state: SettingsDisclosureState
    let expandHelp: String
    let collapseHelp: String
    @ViewBuilder let content: (_ isHovered: Bool) -> Content

    @StateObject private var hover = SettingsHoverState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content(hover.isHovered)
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(hover.isHovered ? 0.04 : 0))
            )
            .padding(.horizontal, -8)
            .onHover { hover.isHovered = $0 }
            .onTapGesture { state.toggle(reduceMotion: reduceMotion) }
            .help(state.isExpanded ? collapseHelp : expandHelp)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(state.isExpanded ? "Expanded" : "Collapsed")
            .pointerCursor()
    }
}
