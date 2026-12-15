import SwiftUI
import AppKit

/// Hover state for the floating "Top" button. `@State` is a macro this toolchain can't expand, so it
/// lives in a tiny observable object (same pattern as `ScrollToTopVisibility` below).
private final class ScrollToTopHoverState: ObservableObject {
    @Published var isHovered = false
}

/// Floating "Top" button that scrolls a long page back to its start.
struct ScrollToTopButton: View {
    let action: () -> Void

    @StateObject private var hover = ScrollToTopHoverState()

    var body: some View {
        Button(action: action) {
            Label("Top", systemImage: "arrow.up")
                .toolboxFont(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color.primary.opacity(0.10)))
                .background(Capsule().fill(Color(nsColor: .windowBackgroundColor)))
                .overlay(
                    Capsule().fill(Color.accentColor.opacity(hover.isHovered ? 0.16 : 0))
                )
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
                .overlay(
                    Capsule().strokeBorder(Color.accentColor.opacity(hover.isHovered ? 0.40 : 0), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help("Back to top")
        .accessibilityLabel("Back to top")
        .pointerCursor()
        .onHover { hover.isHovered = $0 }
        // Without this the accent tint can stick when the window loses key focus mid-hover
        // (onHover never fires false in that case). Known limitation: the reset is not
        // window-filtered, so an unrelated window resigning key can clear the tint while the
        // pointer is still over the button; it returns on the next hover enter/exit cycle.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            hover.isHovered = false
        }
        .animation(.easeInOut(duration: 0.15), value: hover.isHovered)
    }
}

/// `@State` is a macro this toolchain can't expand, so visibility lives in a tiny observable object.
private final class ScrollToTopVisibility: ObservableObject {
    @Published var showsButton = false
}

private struct ScrollTopOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Hysteresis band around the show threshold: the button appears once `scrolled` passes
/// `showThreshold` and only disappears again below `hideThreshold`, so nudging the scroll back
/// and forth near the boundary does not flicker the button in and out.
private func topButtonVisibility(shows: Bool, scrolled: CGFloat, showThreshold: CGFloat, hideThreshold: CGFloat) -> Bool {
    shows ? scrolled >= hideThreshold : scrolled > showThreshold
}

/// Reports how far a ScrollView is scrolled past its top marker, in points. Uses SwiftUI's own
/// scroll geometry where available (macOS 15+) and a top-marker preference on macOS 14.
private struct ScrollOffsetObserver: ViewModifier {
    let onChange: @MainActor (CGFloat) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, scrolled in
                MainActor.assumeIsolated {
                    onChange(scrolled)
                }
            }
        } else {
            // The preference path reports the raw top-marker offset while the macOS 15+ path
            // adds contentInsets.top; Toolbox scroll views use zero insets, so the effective
            // thresholds match in practice.
            content.onPreferenceChange(ScrollTopOffsetKey.self) { minY in
                MainActor.assumeIsolated {
                    onChange(-minY)
                }
            }
        }
    }
}

/// Owns the floating button so a visibility flip re-renders only this slot, and the slide
/// in/out animates locally. Keeping the button always mounted (instead of inserting/removing it
/// in an `if`) also keeps it in the accessibility tree's reach and avoids wrapping the whole
/// page diff in an animation transaction on every threshold crossing.
private struct FloatingTopButtonSlot: View {
    @ObservedObject var visibility: ScrollToTopVisibility
    let action: () -> Void

    var body: some View {
        ScrollToTopButton(action: action)
            .padding(.bottom, 20)
            .opacity(visibility.showsButton ? 1 : 0)
            // Park fully below the bottom edge while hidden so the slide-in reads as coming
            // from the bottom up (capsule ~30pt plus its 20pt inset).
            .offset(y: visibility.showsButton ? 0 : 56)
            .allowsHitTesting(visibility.showsButton)
            .accessibilityHidden(!visibility.showsButton)
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: visibility.showsButton)
    }
}

/// Action exposed via `EnvironmentValues.toolboxScrollToAnchor` so nested views inside
/// `ScrollViewWithTopButton` can smoothly scroll the enclosing `ScrollView` to any anchor ID.
struct ToolboxScrollToAnchorAction: @unchecked Sendable {
    private let handler: @MainActor (String, UnitPoint) -> Void

    init(handler: @escaping @MainActor (String, UnitPoint) -> Void) {
        self.handler = handler
    }

    @MainActor
    func callAsFunction(_ id: String, anchor: UnitPoint = .top) {
        handler(id, anchor)
    }
}

private struct ToolboxScrollToAnchorKey: EnvironmentKey {
    static let defaultValue = ToolboxScrollToAnchorAction { _, _ in }
}

extension EnvironmentValues {
    var toolboxScrollToAnchor: ToolboxScrollToAnchorAction {
        get { self[ToolboxScrollToAnchorKey.self] }
        set { self[ToolboxScrollToAnchorKey.self] = newValue }
    }
}

/// A vertical ScrollView that shows a floating "Top" button once you've scrolled down past `threshold`
/// (and hides it again only below 70% of that distance). The content gets the ScrollViewProxy so it
/// can still jump to its own anchors.
struct ScrollViewWithTopButton<Content: View>: View {
    var threshold: CGFloat = 200
    @ViewBuilder let content: (ScrollViewProxy) -> Content

    @StateObject private var visibility = ScrollToTopVisibility()

    private static var topID: String { "scrollViewWithTopButton.top" }
    private static var space: String { "scrollViewWithTopButton.space" }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    // The macOS 14 fallback needs a top-marker preference; macOS 15+ reads scroll
                    // geometry directly, so the per-frame GeometryReader is skipped there.
                    if #available(macOS 15.0, *) {
                        Color.clear
                            .frame(height: 0)
                            .id(Self.topID)
                    } else {
                        Color.clear
                            .frame(height: 0)
                            .id(Self.topID)
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: ScrollTopOffsetKey.self,
                                        value: geo.frame(in: .named(Self.space)).minY
                                    )
                                }
                            )
                    }
                    content(proxy)
                        .environment(\.toolboxScrollToAnchor, ToolboxScrollToAnchorAction { id, anchor in
                            withAnimation(.easeInOut(duration: 0.28)) {
                                proxy.scrollTo(id, anchor: anchor)
                            }
                        })
                    // Room for the last row to scroll clear of the floating button
                    // (capsule ~30pt tall plus its 20pt bottom inset).
                    Color.clear.frame(height: 60)
                }
            }
            .coordinateSpace(.named(Self.space))
            .modifier(ScrollOffsetObserver { scrolled in
                let next = topButtonVisibility(
                    shows: visibility.showsButton,
                    scrolled: scrolled,
                    showThreshold: threshold,
                    hideThreshold: threshold * 0.7
                )
                guard next != visibility.showsButton else { return }
                visibility.showsButton = next
            })
            .overlay(alignment: .bottom) {
                FloatingTopButtonSlot(visibility: visibility) {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        proxy.scrollTo(Self.topID, anchor: .top)
                    }
                }
            }
        }
    }
}