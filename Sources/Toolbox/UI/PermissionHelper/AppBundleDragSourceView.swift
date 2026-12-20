import AppKit
import SwiftUI

/// A transparent AppKit layer that drags Toolbox's own `.app` bundle as a file. System
/// Settings' privacy lists accept a dropped app and add it, which is what the permission
/// card relies on. A click without a drag shows the bundle in Finder instead.
///
/// AppKit rather than SwiftUI `.onDrag`: the card lives in a non-activating panel, and an
/// `NSDraggingSource` starts reliably there without activating Toolbox.
final class AppBundleDragSourceNSView: NSView, NSDraggingSource {
    var bundleURL: URL = Bundle.main.bundleURL
    var onHoverChanged: ((Bool) -> Void)?
    var onPressChanged: ((Bool) -> Void)?
    var onDragBegan: (() -> Void)?
    var onDragEnded: (() -> Void)?
    var onClick: (() -> Void)?

    /// Movement (points) before a press becomes a drag.
    static let dragThreshold: CGFloat = 3
    static let dragImageSize = NSSize(width: 48, height: 48)

    private var mouseDownPoint: NSPoint?
    private var didStartDrag = false
    private var hoverArea: NSTrackingArea?

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func cursorUpdate(with event: NSEvent) {
        (mouseDownPoint == nil ? NSCursor.openHand : NSCursor.closedHand).set()
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged?(true)
        NSCursor.openHand.set()
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        didStartDrag = false
        onPressChanged?(true)
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint, !didStartDrag else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - start.x, point.y - start.y) >= Self.dragThreshold else { return }
        didStartDrag = true
        onPressChanged?(false)
        beginBundleDrag(with: event, at: point)
    }

    override func mouseUp(with event: NSEvent) {
        let wasClick = mouseDownPoint != nil && !didStartDrag
        mouseDownPoint = nil
        onPressChanged?(false)
        NSCursor.openHand.set()
        if wasClick { onClick?() }
    }

    private func beginBundleDrag(with event: NSEvent, at point: NSPoint) {
        let item = NSDraggingItem(pasteboardWriter: bundleURL as NSURL)
        let size = Self.dragImageSize
        let icon = NSWorkspace.shared.icon(forFile: bundleURL.path)
        icon.size = size
        item.setDraggingFrame(
            NSRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height),
            contents: icon
        )
        onDragBegan?()
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .none
    }

    // MARK: NSDraggingSource

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        // Inside Toolbox nothing should accept it; outside, offer what Finder offers for a file.
        context == .outsideApplication ? [.copy, .link, .generic] : []
    }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        mouseDownPoint = nil
        didStartDrag = false
        onDragEnded?()
    }
}

/// SwiftUI wrapper; place it as an overlay on the visual drag card.
struct AppBundleDragSource: NSViewRepresentable {
    var bundleURL: URL = Bundle.main.bundleURL
    var onHoverChanged: (Bool) -> Void = { _ in }
    var onPressChanged: (Bool) -> Void = { _ in }
    var onDragBegan: () -> Void = {}
    var onDragEnded: () -> Void = {}
    var onClick: () -> Void = {}

    func makeNSView(context: Context) -> AppBundleDragSourceNSView {
        let view = AppBundleDragSourceNSView()
        apply(to: view)
        return view
    }

    func updateNSView(_ view: AppBundleDragSourceNSView, context: Context) {
        apply(to: view)
    }

    private func apply(to view: AppBundleDragSourceNSView) {
        view.bundleURL = bundleURL
        view.onHoverChanged = onHoverChanged
        view.onPressChanged = onPressChanged
        view.onDragBegan = onDragBegan
        view.onDragEnded = onDragEnded
        view.onClick = onClick
        view.toolTip = PermissionHelperSummary.dragHelp
    }
}
