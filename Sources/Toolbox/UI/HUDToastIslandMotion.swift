import AppKit
import SwiftUI

/// One moment of the island's motion: its shape, and where the words sit inside it. Every
/// island opens from `hidden` to `open` and closes back again on a single spring, so the
/// shape and its words always move as one piece.
struct HUDToastIslandPose: Equatable, Sendable {
    /// The black shape, in screen coordinates.
    var frame: NSRect
    var bottomRadius: CGFloat
    /// How far each wing is tucked in from its resting place. Matches the shape's edges, so
    /// the wings ride out from under the notch with them.
    var wingInset: CGFloat = 0
    /// The words' size and drop inside the shape, so they fit it and ride its bottom edge.
    var contentScale: CGFloat = 1
    var contentDrop: CGFloat = 0
    /// 0 while hidden, so no shadow hangs below an island that isn't there yet.
    var shadow: Double = 1

    /// On screens without a notch the island starts this much of its full width.
    static let hiddenWidthRatio: CGFloat = 0.72

    /// How far past the edge a no-notch island hides, so the slow end of its spring never
    /// leaves a hairline behind.
    nonisolated static let hiddenOvershoot: CGFloat = 3

    static func bottomRadius(expanded: Bool, floating: Bool) -> CGFloat {
        expanded ? 24 : (floating ? 16 : 13)
    }

    /// Settled at `frame`, as the resting row or the open card.
    static func open(_ frame: NSRect, anchor: HUDToastIslandAnchor?, expanded: Bool = false) -> HUDToastIslandPose {
        HUDToastIslandPose(
            frame: frame,
            bottomRadius: bottomRadius(expanded: expanded, floating: anchor?.metrics.floating ?? false)
        )
    }

    /// Out of sight, ready to open to `frame` (or closing from it): behind the notch, flat
    /// against the top edge, or up behind the menu bar for the floating pill. `occupied` is
    /// another app's island already in the spot, which is covered from the first frame.
    static func hidden(
        opensTo frame: NSRect,
        anchor: HUDToastIslandAnchor,
        expanded: Bool = false,
        covering occupied: CGRect? = nil
    ) -> HUDToastIslandPose {
        let start = anchor.openingFrame(covering: occupied, target: frame)
        // Going into the notch, a card's corners tighten to the row's on the way.
        var pose = open(start, anchor: anchor, expanded: expanded && !anchor.metrics.hasNotch)
        pose.shadow = 0
        if anchor.metrics.hasNotch, !expanded {
            pose.wingInset = max(0, (frame.width - start.width) / 2)
        } else {
            pose.contentScale = frame.width > 0 ? start.width / frame.width : 1
            pose.contentDrop = start.height - frame.height
        }
        return pose
    }
}

extension HUDToastSpring {
    /// Every island opens on this one: a soft landing with barely any bounce.
    static let islandOpen = HUDToastSpring(response: 0.5, dampingFraction: 0.86)
    /// And closes on this one, never overshooting.
    static let islandClose = HUDToastSpring(response: 0.4, dampingFraction: 1)

    /// How long until less than half a point of a 300 pt move is left, when a closed island
    /// can be taken off screen without a visible jump.
    static let islandCloseSettle: TimeInterval = 0.56

    var animation: Animation { .spring(response: response, dampingFraction: dampingFraction) }
}
