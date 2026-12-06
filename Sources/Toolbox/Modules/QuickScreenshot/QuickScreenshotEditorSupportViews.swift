import AppKit
import SwiftUI

struct CropClipShape: Shape {
    let rect: CGRect

    func path(in bounds: CGRect) -> Path {
        Path(rect)
    }
}

struct RoundedCropClipShape: Shape {
    let rect: CGRect
    let cornerRadius: CGFloat

    func path(in bounds: CGRect) -> Path {
        Path(roundedRect: rect, cornerRadius: cornerRadius)
    }
}

struct CanvasCursorOverlay: NSViewRepresentable {
    let cursor: NSCursor
    let onExit: () -> Void

    func makeNSView(context: Context) -> CanvasCursorNSView {
        let view = CanvasCursorNSView()
        view.customHoverCursor = cursor
        view.onExit = onExit
        return view
    }

    func updateNSView(_ nsView: CanvasCursorNSView, context: Context) {
        nsView.customHoverCursor = cursor
        nsView.onExit = onExit
        if let win = nsView.window, win.isVisible, PointerCursorNSView.isWindowTopmostAtMouse(win) {
            let ptInWindow = win.convertPoint(fromScreen: NSEvent.mouseLocation)
            if PointerCursorNSView.isPoint(ptInWindow, inside: nsView) {
                PointerCursorNSView.syncCursor(in: win)
            }
        }
    }
}

@MainActor
final class CanvasCursorNSView: NSView, HoverCursorProviderView {
    var customHoverCursor: NSCursor = .arrow
    var onExit: (() -> Void)?
    var trackingArea: NSTrackingArea?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingArea == nil {
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeInActiveApp, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            self.trackingArea = area
        }
    }

    override func mouseEntered(with event: NSEvent) {
        if let window {
            PointerCursorNSView.syncCursor(in: window)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        if let window {
            PointerCursorNSView.syncCursor(in: window)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if let window {
            PointerCursorNSView.syncCursor(in: window)
        } else {
            customHoverCursor.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        onExit?()
        if let window, !PointerCursorNSView.handleCursorUpdate(in: window) {
            NSCursor.arrow.set()
        }
    }
}

struct ShareAnchorReader: NSViewRepresentable {
    let onResolve: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            onResolve(view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            onResolve(nsView)
        }
    }
}

struct NonHitTestingAnchorReader: NSViewRepresentable {
    let onResolve: (NSView) -> Void

    func makeNSView(context: Context) -> NonHitTestingAnchorView {
        let view = NonHitTestingAnchorView()
        DispatchQueue.main.async {
            onResolve(view)
        }
        return view
    }

    func updateNSView(_ nsView: NonHitTestingAnchorView, context: Context) {
        DispatchQueue.main.async {
            onResolve(nsView)
        }
    }
}

final class NonHitTestingAnchorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

struct EditorTooltipControllerKey: EnvironmentKey {
    static let defaultValue: EditorTooltipController? = nil
}

extension EnvironmentValues {
    var editorTooltipController: EditorTooltipController? {
        get { self[EditorTooltipControllerKey.self] }
        set { self[EditorTooltipControllerKey.self] = newValue }
    }
}

@MainActor
final class EditorTooltipController {
    var panel: NSPanel?
    var hostingController: NSHostingController<AnyView>?
    var showTask: Task<Void, Never>?

    func scheduleShow(text: String, anchorView: NSView?) {
        showTask?.cancel()
        guard let anchorView, let parentWindow = anchorView.window, parentWindow.isVisible else {
            hide()
            return
        }
        showTask = Task { @MainActor [weak self, weak anchorView, weak parentWindow] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled,
                  let self,
                  let anchorView,
                  let parentWindow,
                  anchorView.window === parentWindow,
                  parentWindow.isVisible else {
                return
            }
            let rectInWindow = anchorView.convert(anchorView.bounds, to: nil)
            let screenRect = parentWindow.convertToScreen(rectInWindow)
            self.present(text: text, screenRect: screenRect, parentWindow: parentWindow)
        }
    }

    func hide() {
        showTask?.cancel()
        showTask = nil
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    func present(text: String, screenRect: CGRect, parentWindow: NSWindow) {
        let bubble = AnyView(
            Text(text)
                .toolboxFont(.caption2.weight(.medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Color(red: 0.14, green: 0.15, blue: 0.18).opacity(0.97),
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
                .padding(6)
                .toolboxDarkAppearance()
        )

        let tipPanel: NSPanel
        let controller: NSHostingController<AnyView>
        if let existing = panel, let existingController = hostingController {
            existingController.rootView = bubble
            tipPanel = existing
            controller = existingController
        } else {
            let newTip = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 220, height: 34),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            newTip.isFloatingPanel = true
            newTip.level = NSWindow.Level(rawValue: parentWindow.level.rawValue + 2)
            newTip.isOpaque = false
            newTip.backgroundColor = .clear
            newTip.hasShadow = false
            newTip.hidesOnDeactivate = false
            newTip.ignoresMouseEvents = true
            newTip.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            ToolboxTheme.applyDarkAppearance(to: newTip)
            let newController = NSHostingController(rootView: bubble)
            newController.sizingOptions = []
            newTip.contentViewController = newController
            self.panel = newTip
            self.hostingController = newController
            tipPanel = newTip
            controller = newController
        }

        let fitted = controller.sizeThatFits(in: CGSize(width: 280, height: 140))
        let size = NSSize(
            width: ceil(min(max(fitted.width, 40), 280)),
            height: ceil(min(max(fitted.height, 28), 140))
        )
        let shadowInset: CGFloat = 6
        let parentFrame = parentWindow.frame
        let minX = parentFrame.minX + 6 - shadowInset
        let maxX = max(minX, parentFrame.maxX - 6 + shadowInset - size.width)
        var originX = min(max(screenRect.midX - size.width / 2, minX), maxX)
        let belowY = screenRect.minY - 4 + shadowInset - size.height
        let aboveY = screenRect.maxY + 4 - shadowInset
        var originY = (belowY + shadowInset >= parentFrame.minY + 6) ? belowY : aboveY

        if let visible = parentWindow.screen?.visibleFrame {
            originX = min(max(originX, visible.minX + 4), max(visible.minX + 4, visible.maxX - size.width - 4))
            originY = min(max(originY, visible.minY + 4), max(visible.minY + 4, visible.maxY - size.height - 4))
        }

        tipPanel.setFrame(NSRect(x: originX, y: originY, width: size.width, height: size.height), display: true)
        if tipPanel.parent !== parentWindow {
            parentWindow.addChildWindow(tipPanel, ordered: .above)
        }
        tipPanel.orderFrontRegardless()
    }
}

struct EditorTooltipModifier: ViewModifier {
    let text: String
    @Environment(\.editorTooltipController) private var controller
    @StateObject private var anchorBox = AnchorBox()

    private final class AnchorBox: ObservableObject {
        weak var view: NSView?
    }

    func body(content: Content) -> some View {
        content
            .background(
                NonHitTestingAnchorReader { view in
                    anchorBox.view = view
                }
            )
            .onHover { hovering in
                if hovering {
                    controller?.scheduleShow(text: text, anchorView: anchorBox.view)
                } else {
                    controller?.hide()
                }
            }
            .simultaneousGesture(
                TapGesture().onEnded {
                    controller?.hide()
                }
            )
    }
}

extension View {
    func editorTooltip(_ text: String) -> some View {
        modifier(EditorTooltipModifier(text: text))
    }
}
