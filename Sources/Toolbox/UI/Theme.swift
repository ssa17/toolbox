import AppKit
import SwiftUI

enum ToolboxTheme {
    static let cardCornerRadius: CGFloat = 12
    static let pillCornerRadius: CGFloat = 6

    /// Brand blue used for selected sidebar items and default prominent buttons,
    /// keeping white-on-blue contrast independent of the user's macOS System Accent Color.
    static let accentBlue = Color(red: 0.13, green: 0.44, blue: 0.92)

    /// Forced-dark AppKit appearance applied per Toolbox window/panel rather than on
    /// `NSApp.appearance` so the system menu bar `NSStatusItem` still adapts natively.
    static var darkAppearance: NSAppearance? {
        NSAppearance(named: .darkAqua)
    }

    @MainActor
    static func applyDarkAppearance(to window: NSWindow) {
        window.appearance = darkAppearance
    }

    /// Brightened dark-mode foreground tint for small text, badges, and glyphs on dark card surfaces.
    static func readableAccentText(for color: Color) -> Color {
        switch color {
        case .indigo: return Color(red: 0.64, green: 0.68, blue: 1.0)
        case .blue:   return Color(red: 0.42, green: 0.72, blue: 1.0)
        case .red:    return Color(red: 1.0, green: 0.46, blue: 0.44)
        case .purple: return Color(red: 0.80, green: 0.60, blue: 1.0)
        case .orange: return Color(red: 1.0, green: 0.68, blue: 0.30)
        case .pink:   return Color(red: 1.0, green: 0.48, blue: 0.66)
        case .mint:   return Color(red: 0.38, green: 0.90, blue: 0.82)
        case .teal:   return Color(red: 0.34, green: 0.84, blue: 0.86)
        case .green:  return Color(red: 0.32, green: 0.86, blue: 0.48)
        default:      return color
        }
    }

    /// Calibrated dark-mode switch track color so pure white switch thumbs retain crisp contrast.
    static func switchTrackColor(for color: Color) -> Color {
        switch color {
        case .mint:   return Color(red: 0.12, green: 0.62, blue: 0.56)
        case .teal:   return Color(red: 0.10, green: 0.56, blue: 0.62)
        case .indigo: return Color(red: 0.38, green: 0.40, blue: 0.92)
        default:      return color
        }
    }
}

private struct ToolboxInsideModalKey: EnvironmentKey {
    static let defaultValue = false
}

private struct ToolboxTextSizeKey: EnvironmentKey {
    static let defaultValue: AppTextSize = .standard
}

extension EnvironmentValues {
    var toolboxInsideModal: Bool {
        get { self[ToolboxInsideModalKey.self] }
        set { self[ToolboxInsideModalKey.self] = newValue }
    }

    var toolboxTextSize: AppTextSize {
        get { self[ToolboxTextSizeKey.self] }
        set { self[ToolboxTextSizeKey.self] = newValue }
    }
}

/// Scalable typography descriptor matching SwiftUI's `Font` convenience API while
/// actually scaling on macOS via `EnvironmentValues.toolboxTextSize` (since macOS
/// leaves `\.dynamicTypeSize` and `relativeTo:` unscaled).
struct ToolboxFont: Sendable, Equatable {
    enum Style: Sendable, Equatable {
        case largeTitle
        case title
        case title2
        case title3
        case headline
        case subheadline
        case body
        case callout
        case footnote
        case caption
        case caption2
        case fixed(CGFloat)

        init(_ textStyle: Font.TextStyle) {
            switch textStyle {
            case .largeTitle: self = .largeTitle
            case .title: self = .title
            case .title2: self = .title2
            case .title3: self = .title3
            case .headline: self = .headline
            case .subheadline: self = .subheadline
            case .body: self = .body
            case .callout: self = .callout
            case .footnote: self = .footnote
            case .caption: self = .caption
            case .caption2: self = .caption2
            @unknown default: self = .body
            }
        }

        var textStyle: Font.TextStyle? {
            switch self {
            case .largeTitle: return .largeTitle
            case .title: return .title
            case .title2: return .title2
            case .title3: return .title3
            case .headline: return .headline
            case .subheadline: return .subheadline
            case .body: return .body
            case .callout: return .callout
            case .footnote: return .footnote
            case .caption: return .caption
            case .caption2: return .caption2
            case .fixed: return nil
            }
        }

        var basePointSize: CGFloat {
            switch self {
            case .largeTitle: return 26
            case .title: return 22
            case .title2: return 17
            case .title3: return 15
            case .headline: return 13
            case .subheadline: return 11
            case .body: return 13
            case .callout: return 12
            case .footnote: return 10
            case .caption: return 10
            case .caption2: return 10
            case .fixed(let size): return size
            }
        }

        var defaultWeight: Font.Weight? {
            switch self {
            case .headline: return .bold
            case .caption2: return .medium
            default: return nil
            }
        }
    }

    var style: Style
    var weight: Font.Weight? = nil
    var design: Font.Design? = nil
    var isMonospaced: Bool = false
    var isMonospacedDigit: Bool = false
    var isBold: Bool = false
    var isItalic: Bool = false

    static let largeTitle = ToolboxFont(style: .largeTitle)
    static let title = ToolboxFont(style: .title)
    static let title2 = ToolboxFont(style: .title2)
    static let title3 = ToolboxFont(style: .title3)
    static let headline = ToolboxFont(style: .headline)
    static let subheadline = ToolboxFont(style: .subheadline)
    static let body = ToolboxFont(style: .body)
    static let callout = ToolboxFont(style: .callout)
    static let footnote = ToolboxFont(style: .footnote)
    static let caption = ToolboxFont(style: .caption)
    static let caption2 = ToolboxFont(style: .caption2)

    static func system(
        size: CGFloat,
        weight: Font.Weight? = nil,
        design: Font.Design? = nil
    ) -> ToolboxFont {
        ToolboxFont(style: .fixed(size), weight: weight, design: design)
    }

    static func system(
        _ style: Font.TextStyle,
        design: Font.Design? = nil,
        weight: Font.Weight? = nil
    ) -> ToolboxFont {
        ToolboxFont(style: Style(style), weight: weight, design: design)
    }

    func weight(_ weight: Font.Weight) -> ToolboxFont {
        var copy = self
        copy.weight = weight
        return copy
    }

    func bold() -> ToolboxFont {
        var copy = self
        copy.isBold = true
        return copy
    }

    func italic() -> ToolboxFont {
        var copy = self
        copy.isItalic = true
        return copy
    }

    func monospaced() -> ToolboxFont {
        var copy = self
        copy.isMonospaced = true
        return copy
    }

    func monospacedDigit() -> ToolboxFont {
        var copy = self
        copy.isMonospacedDigit = true
        return copy
    }

    func resolved(for textSize: AppTextSize) -> Font {
        var font: Font
        if textSize == .standard {
            switch style {
            case .fixed(let size):
                font = .system(size: size, weight: weight ?? .regular, design: design ?? .default)
            default:
                let ts = style.textStyle ?? .body
                if let design {
                    font = .system(ts, design: design, weight: weight)
                } else if let weight {
                    font = .system(ts, weight: weight)
                } else {
                    font = .system(ts)
                }
            }
        } else {
            let scaled = textSize.scaledPointSize(style.basePointSize)
            let effectiveWeight = weight ?? style.defaultWeight ?? .regular
            font = .system(size: scaled, weight: effectiveWeight, design: design ?? .default)
        }
        if isBold { font = font.bold() }
        if isItalic { font = font.italic() }
        if isMonospaced { font = font.monospaced() }
        if isMonospacedDigit { font = font.monospacedDigit() }
        return font
    }
}

private struct ToolboxFontModifier: ViewModifier {
    @Environment(\.toolboxTextSize) private var textSize
    let descriptor: ToolboxFont

    func body(content: Content) -> some View {
        content.font(descriptor.resolved(for: textSize))
    }
}

private struct ToolboxRootAppearanceModifier: ViewModifier {
    @ObservedObject private var configManager = ConfigManager.shared

    func body(content: Content) -> some View {
        let textSize = configManager.config.general.textSize
        content
            .preferredColorScheme(.dark)
            .environment(\.colorScheme, .dark)
            .environment(\.toolboxTextSize, textSize)
            .font(textSize == .standard ? nil : .system(size: textSize.scaledPointSize(13)))
    }
}

extension View {
    /// Forces Toolbox's consistent dark theme and reactive text-size environment on root SwiftUI surfaces (windows, popovers, sheets, HUDs).
    func toolboxDarkAppearance() -> some View {
        modifier(ToolboxRootAppearanceModifier())
    }

    /// Applies a `ToolboxFont` that renders identically to native SwiftUI at `.standard`
    /// and scales smoothly across `.small`, `.large`, and `.extraLarge`.
    func toolboxFont(_ font: ToolboxFont) -> some View {
        modifier(ToolboxFontModifier(descriptor: font))
    }

    /// Shows the system pointing-hand cursor on hover for clickable controls and interactive surfaces,
    /// including inside `NSMenu` and `.nonactivatingPanel` popovers where SwiftUI's `.pointerStyle(.link)` does not fire.
    @ViewBuilder
    func pointerCursor(_ active: Bool = true) -> some View {
        if active {
            self.overlay(PointerCursorOverlay().allowsHitTesting(false))
        } else {
            self
        }
    }

    /// Subtle hover highlight for menu-bar popover rows and buttons. Fades in a translucent
    /// fill + border while the pointer is over the view, giving clear "interactive" feedback
    /// without altering the row's base styling. Holds its own hover state, so it works for
    /// static rows and inside `ForEach` alike.
    func menuRowHover(
        cornerRadius: CGFloat = 8,
        color: Color = .primary,
        fillOpacity: Double = 0.05,
        borderOpacity: Double = 0.14
    ) -> some View {
        MenuRowHover(
            cornerRadius: cornerRadius,
            color: color,
            fillOpacity: fillOpacity,
            borderOpacity: borderOpacity
        ) {
            self
        }
    }
}

extension Notification.Name {
    static let toolboxMenuBarPopoverDidClose = Notification.Name("toolbox.menuBarPopoverDidClose")
}

private final class MenuRowHoverState: ObservableObject {
    @Published var isHovered = false
}

private struct MenuRowHover<Content: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    @StateObject private var state = MenuRowHoverState()
    var cornerRadius: CGFloat
    var color: Color
    var fillOpacity: Double
    var borderOpacity: Double
    @ViewBuilder var content: () -> Content

    var body: some View {
        let isHighlighted = isEnabled && state.isHovered
        content()
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(color.opacity(isHighlighted ? fillOpacity : 0))
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(color.opacity(isHighlighted ? borderOpacity : 0), lineWidth: 0.75)
                    .allowsHitTesting(false)
            )
            .onHover { state.isHovered = isEnabled && $0 }
            .onChange(of: isEnabled) { _, enabled in
                if !enabled {
                    state.isHovered = false
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .toolboxMenuBarPopoverDidClose)) { _ in
                state.isHovered = false
            }
    }
}

private struct PointerCursorOverlay: NSViewRepresentable {
    @Environment(\.toolboxInsideModal) private var isInsideModal

    func makeNSView(context: Context) -> PointerCursorNSView {
        let view = PointerCursorNSView()
        view.isInsideModalOverlay = isInsideModal
        return view
    }

    func updateNSView(_ nsView: PointerCursorNSView, context: Context) {
        nsView.isInsideModalOverlay = isInsideModal
        nsView.reapplyCursorIfHovered()
    }
}

@MainActor
protocol HoverCursorProviderView: NSView {
    var customHoverCursor: NSCursor { get }
}

final class PointerCursorNSView: NSView {
    private var hoverTrackingArea: NSTrackingArea?
    private var cursorTrackingArea: NSTrackingArea?
    private var isHovered = false
    var isInsideModalOverlay = false
    static var modalSuppressionActive = false
    private static var localEventMonitor: Any?
    /// Non-nil while an in-app row drag gesture owns the cursor (e.g. `.closedHand`),
    /// preventing hover/click cursor-sync passes from flashing `.pointingHand` mid-drag.
    static var activeDragCursor: NSCursor?

    static func forcePointingHandCursor() {
        NSCursor.pointingHand.set()
    }

    static func isManagedCursorWindow(_ window: NSWindow) -> Bool {
        guard !window.ignoresMouseEvents else { return false }
        let className = NSStringFromClass(type(of: window))
        if className.contains("MenuWindow") || className.contains("CarbonMenu") {
            return false
        }
        return window.level.rawValue <= NSWindow.Level.popUpMenu.rawValue
    }

    @discardableResult
    static func handleCursorUpdate(in window: NSWindow) -> Bool {
        if let dragCursor = activeDragCursor {
            dragCursor.set()
            return true
        }
        let mouse = NSEvent.mouseLocation
        guard window.isVisible,
              isManagedCursorWindow(window),
              isWindowTopmostAtMouse(window, screenPoint: mouse),
              let rootView = window.contentView?.superview ?? window.contentView else {
            return false
        }
        let pt = window.convertPoint(fromScreen: mouse)
        guard rootView.bounds.contains(pt) else { return false }
        if containsPointerCursorView(in: rootView, atWindowPoint: pt) {
            forcePointingHandCursor()
            return true
        }
        if let custom = customHoverCursor(in: rootView, atWindowPoint: pt) {
            custom.set()
            return true
        }
        return false
    }

    static func isPoint(_ ptInWindow: NSPoint, inside view: NSView) -> Bool {
        guard !view.isHidden, view.alphaValue > 0.01 else { return false }
        if modalSuppressionActive, let pointerView = view as? PointerCursorNSView, !pointerView.isInsideModalOverlay {
            return false
        }
        let localPt = view.convert(ptInWindow, from: nil)
        // On macOS SwiftUI NSHostingView, visibleRect can report an unclipped ancestor container rect
        // larger than bounds; always intersect with bounds so hover never leaks to the surrounding page.
        let clipped = view.bounds.intersection(view.visibleRect)
        guard !clipped.isEmpty, clipped.contains(localPt) else { return false }
        if let clipView = view.enclosingScrollView?.contentView {
            let ptInClip = clipView.convert(ptInWindow, from: nil)
            if !clipView.bounds.contains(ptInClip) {
                return false
            }
        }
        return true
    }

    static func containsPointerCursorView(in view: NSView, atWindowPoint ptInWindow: NSPoint) -> Bool {
        guard !view.isHidden, view.alphaValue > 0.01 else { return false }
        if view is PointerCursorNSView {
            return isPoint(ptInWindow, inside: view)
        }
        // Prune branches that cannot contain the point before recursing. Without this the walk
        // visits the whole view tree on every layout pass, which is expensive on long pages
        // (e.g. the Keyboard Shortcuts hub) where layout runs on each scroll frame.
        // Invariant: hover targets (PointerCursorNSView / HoverCursorProviderView) sit inside
        // their ancestors' bounds once layout settles, so pruning cannot lose a settled hover.
        // A target that briefly overflows an ancestor (e.g. mid move-transition) is missed
        // only for the duration of that transient.
        let localPt = view.convert(ptInWindow, from: nil)
        guard view.bounds.contains(localPt) else { return false }
        for subview in view.subviews {
            if containsPointerCursorView(in: subview, atWindowPoint: ptInWindow) {
                return true
            }
        }
        return false
    }

    static func customHoverCursor(in view: NSView, atWindowPoint ptInWindow: NSPoint) -> NSCursor? {
        guard !view.isHidden, view.alphaValue > 0.01 else { return nil }
        if let provider = view as? HoverCursorProviderView, isPoint(ptInWindow, inside: provider) {
            return provider.customHoverCursor
        }
        // Same bounds pruning as containsPointerCursorView: only descend into branches whose
        // window-space bounds cover the point.
        let localPt = view.convert(ptInWindow, from: nil)
        guard view.bounds.contains(localPt) else { return nil }
        for subview in view.subviews {
            if let cursor = customHoverCursor(in: subview, atWindowPoint: ptInWindow) {
                return cursor
            }
        }
        return nil
    }

    static func selectTopmostManagedWindow(from candidates: [NSWindow], topWindowNumber: Int) -> NSWindow? {
        if topWindowNumber > 0 {
            return candidates.first(where: { $0.windowNumber == topWindowNumber })
        }
        return candidates.max { lhs, rhs in
            lhs.level.rawValue < rhs.level.rawValue
        }
    }

    static func isWindowTopmostAtMouse(_ window: NSWindow, screenPoint mouse: NSPoint = NSEvent.mouseLocation) -> Bool {
        guard window.isVisible, window.windowNumber > 0 else { return false }
        let topNumber = NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: 0)
        if topNumber > 0 {
            return topNumber == window.windowNumber
        }
        return topmostManagedWindow(atScreenPoint: mouse) === window
    }

    private static func topmostManagedWindow(atScreenPoint mouse: NSPoint) -> NSWindow? {
        var candidates: [NSWindow] = []
        var seen = Set<ObjectIdentifier>()
        for win in NSApp.orderedWindows + NSApp.windows {
            if let sheet = win.attachedSheet,
               sheet.isVisible,
               isManagedCursorWindow(sheet),
               sheet.frame.contains(mouse),
               seen.insert(ObjectIdentifier(sheet)).inserted {
                candidates.append(sheet)
            }
            if win.isVisible,
               isManagedCursorWindow(win),
               win.frame.contains(mouse),
               seen.insert(ObjectIdentifier(win)).inserted {
                candidates.append(win)
            }
        }
        let topNumber = NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: 0)
        return selectTopmostManagedWindow(from: candidates, topWindowNumber: topNumber)
    }

    static func syncCursor(in window: NSWindow) {
        if let dragCursor = activeDragCursor {
            dragCursor.set()
            return
        }
        guard window.isVisible else {
            syncVisibleWindowUnderMouseOrResetCursor()
            return
        }
        guard isManagedCursorWindow(window) else { return }
        let mouse = NSEvent.mouseLocation
        if !isWindowTopmostAtMouse(window, screenPoint: mouse) {
            if let topWindow = topmostManagedWindow(atScreenPoint: mouse), topWindow !== window {
                syncCursor(in: topWindow)
            }
            return
        }
        guard let rootView = window.contentView?.superview ?? window.contentView else { return }
        let ptInWindow = window.convertPoint(fromScreen: mouse)
        guard rootView.bounds.contains(ptInWindow) else { return }
        if containsPointerCursorView(in: rootView, atWindowPoint: ptInWindow) {
            forcePointingHandCursor()
        } else if let custom = customHoverCursor(in: rootView, atWindowPoint: ptInWindow) {
            custom.set()
        } else if NSCursor.current === NSCursor.crosshair
            || NSCursor.currentSystem?.hotSpot == NSCursor.pointingHand.hotSpot
            || NSCursor.currentSystem?.hotSpot == NSCursor.openHand.hotSpot
            || NSCursor.currentSystem?.hotSpot == NSCursor.closedHand.hotSpot {
            // Reset only if we're leaving a pointing-hand, crosshair, or drag-hand region.
            NSCursor.arrow.set()
        }
    }

    private static func syncCursorOrReset(_ window: NSWindow?) {
        if let window, window.isVisible {
            syncCursor(in: window)
        } else {
            syncVisibleWindowUnderMouseOrResetCursor()
        }
    }

    /// Syncs the hover cursor against whichever visible managed window currently contains the pointer,
    /// or resets a stale pointing-hand cursor back to `.arrow`. Safe to call after a sheet/window deallocates.
    static func syncVisibleWindowUnderMouseOrResetCursor() {
        if let dragCursor = activeDragCursor {
            dragCursor.set()
            return
        }
        let mouse = NSEvent.mouseLocation
        if let candidate = topmostManagedWindow(atScreenPoint: mouse) {
            syncCursor(in: candidate)
        } else if NSCursor.currentSystem?.hotSpot == NSCursor.pointingHand.hotSpot {
            NSCursor.arrow.set()
        }
    }

    private static func ensureLocalEventMonitor() {
        guard localEventMonitor == nil else { return }
        localEventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseUp, .mouseMoved, .cursorUpdate]
        ) { event in
            let mouse = NSEvent.mouseLocation
            guard let window = topmostManagedWindow(atScreenPoint: mouse) ?? event.window ?? NSApp.keyWindow,
                  isManagedCursorWindow(window) else {
                return event
            }
            switch event.type {
            case .leftMouseDown, .leftMouseUp:
                // AppKit controls (NSButton, NSSwitch, NSPopUpButton, toolbar SwiftUIAppKitButton)
                // swallow .leftMouseUp inside trackMouse, so scheduling on .common from both down & up
                // ensures cursor sync runs immediately after tracking completes and again after layout.
                RunLoop.main.perform(inModes: [.common]) { [weak window] in
                    MainActor.assumeIsolated {
                        syncCursorOrReset(window)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak window] in
                    MainActor.assumeIsolated {
                        syncCursorOrReset(window)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak window] in
                    MainActor.assumeIsolated {
                        syncCursorOrReset(window)
                    }
                }
                return event
            case .mouseMoved:
                syncCursor(in: window)
                return event
            case .cursorUpdate:
                if handleCursorUpdate(in: window) {
                    // Prevent NSTitlebarContainerView / NSButton / NSHostingView cursorUpdate from overwriting pointingHand.
                    return nil
                }
                if NSCursor.currentSystem?.hotSpot == NSCursor.pointingHand.hotSpot {
                    NSCursor.arrow.set()
                }
                return event
            default:
                return event
            }
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        // Never capture `self.window` (not even weakly) when `newWindow == nil`:
        // `NSWindow.dealloc` (e.g. closing SwiftUI sheets) tears down subviews with `_setWindow: nil`
        // after deallocation has started, where `objc_initWeak` aborts with SIGABRT.
        if newWindow == nil, isHovered {
            isHovered = false
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated {
                    Self.syncVisibleWindowUnderMouseOrResetCursor()
                }
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            if Self.isManagedCursorWindow(window) {
                window.acceptsMouseMovedEvents = true
            }
            Self.ensureLocalEventMonitor()
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = bounds.size != newSize
        super.setFrameSize(newSize)
        if changed {
            reapplyCursorIfHovered()
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard !isHidden, alphaValue > 0.01, !bounds.isEmpty else { return }
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if hoverTrackingArea == nil || cursorTrackingArea == nil {
            if let hoverTrackingArea {
                removeTrackingArea(hoverTrackingArea)
            }
            if let cursorTrackingArea {
                removeTrackingArea(cursorTrackingArea)
            }
            // Per AppKit NSTrackingArea.h, .activeAlways cannot be paired with .cursorUpdate;
            // split hover tracking (.activeAlways) from active-app cursor updates (.cursorUpdate).
            // Because both use .inVisibleRect, AppKit updates their geometry automatically without
            // needing to remove and re-add them on every layout pass (which would otherwise trigger
            // _NSTrackingAreaAKManager.displayCycleUpdateStructuralRegions cursor resets).
            let hoverArea = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            let cursorArea = NSTrackingArea(
                rect: bounds,
                options: [.cursorUpdate, .activeInActiveApp, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(hoverArea)
            addTrackingArea(cursorArea)
            self.hoverTrackingArea = hoverArea
            self.cursorTrackingArea = cursorArea
        }
        reapplyCursorIfHovered()
    }

    override func mouseMoved(with event: NSEvent) {
        reapplyCursorIfHovered()
    }

    func reapplyCursorIfHovered() {
        if let dragCursor = Self.activeDragCursor {
            dragCursor.set()
            return
        }
        guard let window, window.isVisible, Self.isWindowTopmostAtMouse(window) else {
            isHovered = false
            return
        }
        let ptInWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let nowHovered = Self.isPoint(ptInWindow, inside: self)
        let wasHovered = isHovered
        isHovered = nowHovered
        if nowHovered {
            Self.forcePointingHandCursor()
            RunLoop.main.perform(inModes: [.eventTracking, .common]) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, let win = self.window, win.isVisible,
                          Self.isWindowTopmostAtMouse(win) else { return }
                    let pt = win.convertPoint(fromScreen: NSEvent.mouseLocation)
                    if Self.isPoint(pt, inside: self) {
                        Self.forcePointingHandCursor()
                    }
                }
            }
        } else if wasHovered {
            Self.syncCursor(in: window)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if let dragCursor = Self.activeDragCursor {
            dragCursor.set()
            return
        }
        if let window, window.isVisible, Self.isWindowTopmostAtMouse(window) {
            let ptInWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
            isHovered = Self.isPoint(ptInWindow, inside: self)
        } else {
            isHovered = false
        }
        if isHovered {
            Self.forcePointingHandCursor()
        } else {
            super.cursorUpdate(with: event)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        if let dragCursor = Self.activeDragCursor {
            dragCursor.set()
            return
        }
        guard let window, window.isVisible, Self.isWindowTopmostAtMouse(window) else {
            isHovered = false
            return
        }
        let ptInWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        isHovered = Self.isPoint(ptInWindow, inside: self)
        guard isHovered else { return }
        Self.forcePointingHandCursor()
        // Re-apply on the next tracking-loop turn in case NSMenu resets the cursor upon initial window entry.
        RunLoop.main.perform(inModes: [.eventTracking, .common]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let win = self.window, win.isVisible,
                      Self.isWindowTopmostAtMouse(win) else { return }
                let pt = win.convertPoint(fromScreen: NSEvent.mouseLocation)
                if Self.isPoint(pt, inside: self) {
                    Self.forcePointingHandCursor()
                }
            }
        }
    }

    override func mouseExited(with event: NSEvent) {
        if let window, window.isVisible {
            let ptInWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
            if Self.isPoint(ptInWindow, inside: self) {
                return
            }
            isHovered = false
            Self.syncCursor(in: window)
        } else {
            isHovered = false
            Self.syncVisibleWindowUnderMouseOrResetCursor()
        }
    }
}

/// `NSHostingView` subclass for windows, popovers, and panels using `.pointerCursor()`.
/// Prevents AppKit `cursorUpdate(with:)` and SwiftUI `layout()` passes from
/// reverting the cursor to `.arrow` while hovering a `.pointerCursor()` control.
final class PointerCursorHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    static func shouldUsePointingHand(in window: NSWindow, atWindowPoint pt: NSPoint) -> Bool {
        guard let rootView = window.contentView?.superview ?? window.contentView,
              rootView.bounds.contains(pt) else {
            return false
        }
        return PointerCursorNSView.containsPointerCursorView(in: rootView, atWindowPoint: pt)
    }

    override func cursorUpdate(with event: NSEvent) {
        if let window, PointerCursorNSView.handleCursorUpdate(in: window) {
            return
        }
        super.cursorUpdate(with: event)
    }

    override func layout() {
        super.layout()
        if let window, window.isVisible {
            PointerCursorNSView.syncCursor(in: window)
        }
    }
}

/// Base `NSPanel` for non-activating popovers and floating panels that intercepts
/// responder-chain `cursorUpdate(with:)` events (including from `.fullSizeContentView`
/// titlebar containers and visual-effect chrome views) before AppKit resets `.pointingHand` to `.arrow`.
class PointerCursorNSPanel: NSPanel {
    override func cursorUpdate(with event: NSEvent) {
        if PointerCursorNSView.handleCursorUpdate(in: self) {
            return
        }
        super.cursorUpdate(with: event)
    }
}

struct ToolboxPressFeedbackButtonStyle: ButtonStyle {
    var pressScale: CGFloat = 0.985
    var pressOpacity: Double = 0.88

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressScale : 1.0)
            .opacity(configuration.isPressed ? pressOpacity : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct BackToDashboardBar: View {
    let onBackToDashboard: () -> Void

    var body: some View {
        HStack {
            Button(action: onBackToDashboard) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                        .toolboxFont(.caption.weight(.semibold))
                    Text("Back to Dashboard")
                        .toolboxFont(.callout.weight(.medium))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.06), in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.11), lineWidth: 0.75)
                )
                .menuRowHover(cornerRadius: 999)
            }
            .buttonStyle(ToolboxPressFeedbackButtonStyle())
            .focusEffectDisabled()
            .pointerCursor()

            Spacer()
        }
    }
}

struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(text)
                .toolboxFont(.system(size: 11, weight: .medium))
                .foregroundStyle(ToolboxTheme.readableAccentText(for: color))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.15), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(color.opacity(0.24), lineWidth: 0.5)
        )
        .fixedSize(horizontal: true, vertical: false)
    }
}

struct ShortcutPill: View {
    private let tokens: [String]

    init(shortcut: ShortcutSpec) {
        self.tokens = shortcut.tokens
    }

    init(tokens: [String]) {
        self.tokens = tokens
    }

    init(text: String) {
        self.tokens = text
            .split(separator: " ")
            .map(String.init)
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                Text(token)
                    .toolboxFont(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.primary.opacity(0.88))
                    .lineLimit(1)
                    .frame(minWidth: 18, minHeight: 20)
                    .padding(.horizontal, token.count > 1 ? 5 : 2.5)
                    .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.32), radius: 0.5, x: 0, y: 1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }
}

struct FeatureSectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .toolboxFont(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.55)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .toolboxFont(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 4)
        .textSelection(.enabled)
    }
}

struct SectionCard<Content: View>: View {
    var accentTint: Color? = nil
    var borderOpacity: Double = 0.11
    let content: () -> Content

    init(
        accentTint: Color? = nil,
        borderOpacity: Double = 0.11,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.accentTint = accentTint
        self.borderOpacity = borderOpacity
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.58))
                .overlay(
                    RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                        .fill(Color.primary.opacity(0.03))
                )
                .overlay {
                    if let accentTint {
                        RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                            .fill(
                                LinearGradient(
                                    colors: [accentTint.opacity(0.07), .clear],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                }
        )
        .overlay(
            RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                .strokeBorder(
                    accentTint?.opacity(0.26) ?? Color.primary.opacity(borderOpacity),
                    lineWidth: 1
                )
        )
    }
}

/// Clearly separated settings section with an external uppercase title and a crisp grouped card.
struct FeatureSection<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var highlightKey: String? = nil
    var highlightColor: Color = ToolboxTheme.accentBlue
    let content: () -> Content

    init(
        _ title: String,
        subtitle: String? = nil,
        highlightKey: String? = nil,
        highlightColor: Color = ToolboxTheme.accentBlue,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.highlightKey = highlightKey
        self.highlightColor = highlightColor
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            FeatureSectionHeader(title: title, subtitle: subtitle)

            if let highlightKey {
                SectionCard {
                    content()
                }
                .modifier(ToolboxSectionAnchorHighlightModifier(key: highlightKey, color: highlightColor))
            } else {
                SectionCard {
                    content()
                }
            }
        }
    }
}

/// Airy section header paired directly with card-grid content (without an outer `SectionCard`).
struct FeatureCardGridSection<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    let content: () -> Content

    init(
        _ title: String,
        subtitle: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FeatureSectionHeader(title: title, subtitle: subtitle)
            content()
        }
    }
}

@MainActor
private final class SelectableOptionCardHoverState: ObservableObject {
    @Published var isHovered = false
}

/// Interactive Sponsor-style selectable card used for multi-option settings pickers.
struct SelectableOptionCard: View {
    let title: String
    let subtitle: String
    let symbolName: String
    let accentColor: Color
    var badge: String? = nil
    let isSelected: Bool
    var isCompact: Bool = false
    var isDisabled: Bool = false
    var isPulsing: Bool = false
    let action: () -> Void

    @StateObject private var hoverState = SelectableOptionCardHoverState()

    var body: some View {
        let radius: CGFloat = isCompact ? 10 : ToolboxTheme.cardCornerRadius
        let isHighlighted = !isDisabled && hoverState.isHovered
        let iconSize: CGFloat = isCompact ? 28 : 34
        let iconRadius: CGFloat = isCompact ? 8 : 9
        let readableAccent = ToolboxTheme.readableAccentText(for: accentColor)

        Button(action: action) {
            VStack(alignment: .leading, spacing: isCompact ? 8 : 10) {
                HStack(alignment: .center, spacing: 6) {
                    ZStack {
                        RoundedRectangle(cornerRadius: iconRadius)
                            .fill(accentColor.opacity(isSelected ? 0.22 : (isHighlighted ? 0.18 : 0.13)))
                            .frame(width: iconSize, height: iconSize)
                            .overlay(
                                RoundedRectangle(cornerRadius: iconRadius)
                                    .strokeBorder(accentColor.opacity(isSelected ? 0.32 : 0.18), lineWidth: 0.75)
                            )
                        Image(systemName: symbolName)
                            .toolboxFont(.system(size: isCompact ? 12.5 : 14.5, weight: .semibold))
                            .foregroundStyle(isSelected || isHighlighted ? readableAccent : readableAccent.opacity(0.88))
                    }

                    Spacer(minLength: 4)

                    if let badge {
                        Text(badge)
                            .toolboxFont(.system(size: isCompact ? 10.5 : 11, weight: .semibold))
                            .foregroundStyle(isSelected ? readableAccent : .secondary)
                            .padding(.horizontal, isCompact ? 6 : 8)
                            .padding(.vertical, 2.5)
                            .background(
                                isSelected ? accentColor.opacity(0.16) : Color.primary.opacity(0.06),
                                in: Capsule()
                            )
                            .lineLimit(1)
                    }

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .toolboxFont(.system(size: isCompact ? 13 : 15, weight: .semibold))
                            .foregroundStyle(readableAccent)
                    } else if !isCompact {
                        Circle()
                            .strokeBorder(
                                Color.primary.opacity(isHighlighted ? 0.34 : 0.22),
                                lineWidth: 1.25
                            )
                            .frame(width: 15, height: 15)
                    }
                }

                VStack(alignment: .leading, spacing: isCompact ? 2 : 4) {
                    Text(title)
                        .toolboxFont(.system(size: isCompact ? 12.5 : 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(isCompact ? 1 : nil)

                    Text(subtitle)
                        .toolboxFont(.system(size: isCompact ? 11 : 12))
                        .foregroundStyle(Color.primary.opacity(isSelected ? 0.80 : 0.66))
                        .lineSpacing(1.5)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }
            .padding(isCompact ? 12 : 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: radius)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.58))
                    .overlay(
                        RoundedRectangle(cornerRadius: radius)
                            .fill(
                                isSelected
                                    ? accentColor.opacity(isHighlighted ? 0.13 : 0.10)
                                    : Color.primary.opacity(isHighlighted ? 0.055 : 0.025)
                            )
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(
                        isPulsing
                            ? readableAccent.opacity(0.75)
                            : (isSelected
                                ? readableAccent.opacity(0.58)
                                : Color.primary.opacity(isHighlighted ? 0.22 : 0.10)),
                        lineWidth: (isSelected || isPulsing) ? 1.25 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: radius))
        }
        .buttonStyle(ToolboxPressFeedbackButtonStyle(pressScale: 0.985, pressOpacity: 0.92))
        .focusEffectDisabled()
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.62 : 1.0)
        .onHover { hoverState.isHovered = !isDisabled && $0 }
        .onChange(of: isDisabled) { _, disabled in
            if disabled { hoverState.isHovered = false }
        }
        .animation(.easeOut(duration: 0.14), value: isSelected)
        .animation(.easeOut(duration: 0.14), value: isHighlighted)
        .pointerCursor(!isDisabled)
    }
}

/// Static informational card matching `SelectableOptionCard` aesthetics for multi-column tips/safety grids.
struct InfoFeatureCard<Footer: View>: View {
    let title: String
    let subtitle: String
    let symbolName: String
    let accentColor: Color
    let footer: () -> Footer

    init(
        title: String,
        subtitle: String,
        symbolName: String,
        accentColor: Color,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.title = title
        self.subtitle = subtitle
        self.symbolName = symbolName
        self.accentColor = accentColor
        self.footer = footer
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(accentColor.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: symbolName)
                    .toolboxFont(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(accentColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .toolboxFont(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(subtitle)
                    .toolboxFont(.system(size: 12))
                    .foregroundStyle(Color.primary.opacity(0.70))
                    .lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            footer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.58))
                .overlay(
                    RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                        .fill(Color.primary.opacity(0.025))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
        .textSelection(.enabled)
    }
}

extension InfoFeatureCard where Footer == EmptyView {
    init(
        title: String,
        subtitle: String,
        symbolName: String,
        accentColor: Color
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            symbolName: symbolName,
            accentColor: accentColor
        ) {
            EmptyView()
        }
    }
}

@MainActor
private final class SegmentedHoverState: ObservableObject {
    @Published var hoveredIndex: Int?
}

/// Crisp dark-mode pill segmented control with animated sliding indicator.
struct ToolboxSegmentedControl<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    var accentColor: Color = ToolboxTheme.accentBlue
    var isFullWidth: Bool = false
    var isDisabled: Bool = false
    let label: (Option) -> String
    var symbol: ((Option) -> String?)? = nil
    var helpText: ((Option) -> String)? = nil

    @Namespace private var indicatorNamespace
    @StateObject private var hoverState = SegmentedHoverState()

    var body: some View {
        let readableAccent = ToolboxTheme.readableAccentText(for: accentColor)

        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { idx, option in
                let isSelected = selection == option
                let isHovered = !isDisabled && !isSelected && hoverState.hoveredIndex == idx
                let iconName = symbol?(option)

                Button {
                    guard !isDisabled, selection != option else { return }
                    withAnimation(.easeInOut(duration: 0.16)) {
                        selection = option
                    }
                } label: {
                    HStack(spacing: 5) {
                        if let iconName {
                            Image(systemName: iconName)
                                .toolboxFont(.system(size: 11, weight: .semibold))
                                .foregroundStyle(isSelected ? readableAccent : (isHovered ? Color.primary.opacity(0.85) : .secondary))
                        }
                        Text(label(option))
                            .toolboxFont(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? Color.primary : (isHovered ? Color.primary.opacity(0.88) : Color.secondary))
                    .frame(maxWidth: isFullWidth ? .infinity : nil)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.primary.opacity(0.08))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(accentColor.opacity(0.26))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .strokeBorder(readableAccent.opacity(0.45), lineWidth: 0.75)
                                )
                                .matchedGeometryEffect(id: "toolboxSegmentedPill", in: indicatorNamespace)
                        } else if isHovered {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.primary.opacity(0.06))
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(ToolboxPressFeedbackButtonStyle(pressScale: 0.97, pressOpacity: 0.85))
                .focusEffectDisabled()
                .disabled(isDisabled)
                .onHover { hovering in
                    if hovering && !isDisabled {
                        hoverState.hoveredIndex = idx
                    } else if hoverState.hoveredIndex == idx {
                        hoverState.hoveredIndex = nil
                    }
                }
                .help(helpText?(option) ?? "")
                .pointerCursor(!isDisabled)
            }
        }
        .padding(2.5)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
        )
        .opacity(isDisabled ? 0.52 : 1.0)
    }
}

@MainActor
private final class PresetChipHoverState: ObservableObject {
    @Published var isHovered = false
}

/// Reusable selectable preset pill chip calibrated for high legibility across all accent colors.
struct ToolboxPresetChip: View {
    let label: String
    let isSelected: Bool
    var accentColor: Color = ToolboxTheme.accentBlue
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @StateObject private var hoverState = PresetChipHoverState()

    var body: some View {
        let isHovered = isEnabled && hoverState.isHovered
        let readableAccent = ToolboxTheme.readableAccentText(for: accentColor)

        Button(action: action) {
            Text(label)
                .toolboxFont(.caption.monospacedDigit().weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.86))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(minWidth: 34, minHeight: 26)
                .background(
                    isSelected
                        ? accentColor.opacity(isHovered ? 0.30 : 0.24)
                        : Color.primary.opacity(isHovered ? 0.11 : 0.065),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            isSelected
                                ? readableAccent.opacity(0.65)
                                : Color.primary.opacity(isHovered ? 0.22 : 0.10),
                            lineWidth: isSelected ? 1.0 : 0.75
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(ToolboxPressFeedbackButtonStyle(pressScale: 0.96, pressOpacity: 0.86))
        .focusEffectDisabled()
        .opacity(isEnabled ? 1.0 : 0.5)
        .onHover { hoverState.isHovered = isEnabled && $0 }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled { hoverState.isHovered = false }
        }
        .pointerCursor(isEnabled)
    }
}

struct SettingRow<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    let trailing: () -> Trailing

    init(
        _ title: String,
        subtitle: String? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        SettingRowLayout(spacing: 14, verticalSpacing: 10, minLabelWidth: 170) {
            labelBlock
            HStack(spacing: 8) {
                trailing()
            }
        }
    }

    private var labelBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .toolboxFont(.callout.weight(.semibold))
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .toolboxFont(.system(size: 12))
                    .foregroundStyle(Color.primary.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .textSelection(.enabled)
    }
}

internal struct SettingRowLayout: Layout {
    var spacing: CGFloat = 14
    var verticalSpacing: CGFloat = 10
    var minLabelWidth: CGFloat = 170

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let label = subviews[0]
        let control = subviews[1]

        let controlSize = control.sizeThatFits(.unspecified)
        guard let totalWidth = proposal.width, totalWidth.isFinite else {
            let labelSize = label.sizeThatFits(.unspecified)
            return CGSize(
                width: labelSize.width + spacing + controlSize.width,
                height: max(labelSize.height, controlSize.height)
            )
        }

        let horizontalLabelWidth = totalWidth - controlSize.width - spacing
        if horizontalLabelWidth >= minLabelWidth && controlSize.width <= totalWidth * 0.56 {
            let labelSize = label.sizeThatFits(ProposedViewSize(width: horizontalLabelWidth, height: nil))
            return CGSize(width: totalWidth, height: max(labelSize.height, controlSize.height))
        } else {
            let labelSize = label.sizeThatFits(ProposedViewSize(width: totalWidth, height: nil))
            return CGSize(width: totalWidth, height: labelSize.height + verticalSpacing + controlSize.height)
        }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let label = subviews[0]
        let control = subviews[1]

        let controlSize = control.sizeThatFits(.unspecified)
        let horizontalLabelWidth = bounds.width - controlSize.width - spacing
        if horizontalLabelWidth >= minLabelWidth && controlSize.width <= bounds.width * 0.56 {
            let labelSize = label.sizeThatFits(ProposedViewSize(width: horizontalLabelWidth, height: nil))
            label.place(
                at: CGPoint(x: bounds.minX, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: horizontalLabelWidth, height: labelSize.height)
            )
            control.place(
                at: CGPoint(x: bounds.maxX, y: bounds.midY),
                anchor: .trailing,
                proposal: ProposedViewSize(width: controlSize.width, height: controlSize.height)
            )
        } else {
            let labelSize = label.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            label.place(
                at: CGPoint(x: bounds.minX, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: labelSize.height)
            )
            let clampedControlWidth = min(controlSize.width, bounds.width)
            control.place(
                at: CGPoint(x: bounds.maxX, y: bounds.maxY),
                anchor: .bottomTrailing,
                proposal: ProposedViewSize(width: clampedControlWidth, height: controlSize.height)
            )
        }
    }
}

/// Equal-width responsive card grid that adapts column count directly from concrete container width.
struct ToolboxAdaptiveCardGrid: Layout {
    let wideColumns: Int
    let narrowColumns: Int
    let wideMinWidth: CGFloat
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let width = (proposal.width?.isFinite == true) ? (proposal.width ?? wideMinWidth) : wideMinWidth
        let cols = width >= wideMinWidth ? wideColumns : narrowColumns
        return measureGrid(width: width, columns: max(1, cols), subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let cols = max(1, bounds.width >= wideMinWidth ? wideColumns : narrowColumns)
        let measured = measureGrid(width: bounds.width, columns: cols, subviews: subviews)
        var y = bounds.minY
        for (rowIndex, rowHeight) in measured.rowHeights.enumerated() {
            for colIndex in 0..<cols {
                let idx = rowIndex * cols + colIndex
                guard idx < subviews.count else { break }
                let x = bounds.minX + CGFloat(colIndex) * (measured.colWidth + spacing)
                subviews[idx].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: measured.colWidth, height: rowHeight)
                )
            }
            y += rowHeight + spacing
        }
    }

    private func measureGrid(width: CGFloat, columns: Int, subviews: Subviews) -> (size: CGSize, colWidth: CGFloat, rowHeights: [CGFloat]) {
        let totalSpacing = spacing * CGFloat(max(0, columns - 1))
        let colWidth = max(40, (width - totalSpacing) / CGFloat(columns))
        var rowHeights: [CGFloat] = []
        var totalHeight: CGFloat = 0

        for start in stride(from: 0, to: subviews.count, by: columns) {
            let end = min(start + columns, subviews.count)
            var maxH: CGFloat = 0
            for idx in start..<end {
                let size = subviews[idx].sizeThatFits(ProposedViewSize(width: colWidth, height: nil))
                maxH = max(maxH, size.height)
            }
            rowHeights.append(maxH)
            totalHeight += maxH
        }
        if rowHeights.count > 1 {
            totalHeight += spacing * CGFloat(rowHeights.count - 1)
        }
        return (CGSize(width: width, height: totalHeight), colWidth, rowHeights)
    }
}

typealias ToolboxSwitchToggleStyle = StatusBarSwitchToggleStyle

/// High-contrast pill switch for status bar menus and settings rows where macOS renders
/// native `.switch` toggles in muted gray.
struct StatusBarSwitchToggleStyle: ToggleStyle {
    var onColor: Color = .green

    func makeBody(configuration: Configuration) -> some View {
        StatusBarSwitchToggleBody(configuration: configuration, onColor: onColor)
    }
}

@MainActor
private final class SwitchToggleHoverState: ObservableObject {
    @Published var isHovered = false
}

private struct StatusBarSwitchToggleBody: View {
    let configuration: ToggleStyleConfiguration
    let onColor: Color

    @Environment(\.isEnabled) private var isEnabled
    @StateObject private var hoverState = SwitchToggleHoverState()

    var body: some View {
        let trackColor = ToolboxTheme.switchTrackColor(for: onColor)
        let isHovered = isEnabled && hoverState.isHovered

        Button {
            configuration.isOn.toggle()
        } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule()
                    .fill(
                        configuration.isOn
                            ? trackColor
                            : Color.primary.opacity(isHovered ? 0.22 : 0.16)
                    )
                    .overlay(
                        Capsule()
                            .fill(Color.white.opacity(configuration.isOn && isHovered ? 0.08 : 0))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                configuration.isOn
                                    ? Color.white.opacity(isHovered ? 0.28 : 0.14)
                                    : Color.primary.opacity(isHovered ? 0.34 : 0.22),
                                lineWidth: 0.9
                            )
                    )
                    .frame(width: 34, height: 19)

                Circle()
                    .fill(configuration.isOn ? Color.white : Color.white.opacity(isHovered ? 0.95 : 0.88))
                    .overlay(
                        Circle()
                            .strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.32), radius: 1.5, x: 0, y: 0.5)
                    .frame(width: 15, height: 15)
                    .padding(2)
            }
            .padding(.horizontal, 3)
            .padding(.vertical, 3)
            .opacity(isEnabled ? 1.0 : 0.42)
            .contentShape(Rectangle())
            .animation(.easeInOut(duration: 0.16), value: configuration.isOn)
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hoverState.isHovered = isEnabled && $0 }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled { hoverState.isHovered = false }
        }
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

/// Semantic fills for `ToolboxProminentButtonStyle`, calibrated for consistent
/// white-on-color contrast independent of system Light/Dark Mode or Accent Color.
enum ToolboxProminentTone: CaseIterable, Equatable, Sendable {
    case accent
    case red
    case orange
    case green
    case purple
    case teal
    case pink
    case neutral

    var sRGBComponents: (r: Double, g: Double, b: Double) {
        switch self {
        case .accent:  return (0.13, 0.44, 0.92)
        case .red:     return (0.84, 0.20, 0.22)
        case .orange:  return (0.79, 0.40, 0.04)
        case .green:   return (0.12, 0.54, 0.25)
        case .purple:  return (0.56, 0.24, 0.84)
        case .teal:    return (0.07, 0.50, 0.46)
        case .pink:    return (0.80, 0.16, 0.40)
        case .neutral: return (0.34, 0.35, 0.38)
        }
    }

    var fillColor: Color {
        let c = sRGBComponents
        return Color(red: c.r, green: c.g, blue: c.b)
    }
}

/// Crisp dark-mode destructive button style so red destructive actions stay clearly visible.
struct ToolboxDestructiveButtonStyle: ButtonStyle {
    var isSquare: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        ToolboxDestructiveButtonBody(configuration: configuration, isSquare: isSquare)
    }
}

private struct ToolboxDestructiveButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let isSquare: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @StateObject private var hoverState = ProminentButtonHoverState()

    var body: some View {
        let m = ToolboxButtonMetrics.forControlSize(controlSize, weight: .semibold)
        let shape = RoundedRectangle(cornerRadius: m.radius, style: .continuous)
        let isHovered = isEnabled && hoverState.isHovered
        let isPressed = isEnabled && configuration.isPressed
        let redText = ToolboxTheme.readableAccentText(for: .red)

        configuration.label
            .toolboxFont(m.font)
            .foregroundStyle(isEnabled ? redText : redText.opacity(0.45))
            .tint(redText)
            .padding(.horizontal, isSquare ? 0 : m.hPad)
            .frame(minWidth: isSquare ? m.minHeight : nil, minHeight: m.minHeight)
            .background {
                shape.fill(Color.red.opacity(isEnabled ? (isPressed ? 0.28 : (isHovered ? 0.22 : 0.14)) : 0.06))
            }
            .overlay(
                shape.strokeBorder(
                    Color.red.opacity(isEnabled ? (isHovered ? 0.50 : 0.34) : 0.14),
                    lineWidth: 0.75
                )
            )
            .contentShape(shape)
            .scaleEffect(isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.10), value: isPressed)
            .onHover { hoverState.isHovered = isEnabled && $0 }
            .onChange(of: isEnabled) { _, enabled in
                if !enabled { hoverState.isHovered = false }
            }
    }
}

extension ButtonStyle where Self == ToolboxDestructiveButtonStyle {
    static var toolboxDestructive: ToolboxDestructiveButtonStyle {
        ToolboxDestructiveButtonStyle()
    }

    static var toolboxDestructiveIcon: ToolboxDestructiveButtonStyle {
        ToolboxDestructiveButtonStyle(isSquare: true)
    }
}

private final class ProminentButtonHoverState: ObservableObject {
    @Published var isHovered = false
}

/// Consistent prominent button style with crisp white text/icons across active,
/// inactive, Light Mode, Dark Mode, and non-activating popover surfaces.
struct ToolboxProminentButtonStyle: ButtonStyle {
    var tone: ToolboxProminentTone = .accent

    func makeBody(configuration: Configuration) -> some View {
        ToolboxProminentButtonBody(configuration: configuration, tone: tone)
    }
}

private struct ToolboxProminentButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let tone: ToolboxProminentTone

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @StateObject private var hoverState = ProminentButtonHoverState()

    var body: some View {
        let m = ToolboxButtonMetrics.forControlSize(controlSize, weight: .semibold)
        let shape = RoundedRectangle(cornerRadius: m.radius, style: .continuous)
        let isHovered = isEnabled && hoverState.isHovered
        let isPressed = isEnabled && configuration.isPressed

        configuration.label
            .toolboxFont(m.font)
            .foregroundStyle(isEnabled ? Color.white : Color.white.opacity(0.45))
            .tint(.white)
            .padding(.horizontal, m.hPad)
            .frame(minHeight: m.minHeight)
            .background {
                ZStack {
                    shape.fill(isEnabled ? tone.fillColor : tone.fillColor.opacity(0.32))
                    if isEnabled {
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.11), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                    if isPressed {
                        shape.fill(Color.black.opacity(0.16))
                    } else if isHovered {
                        shape.fill(Color.white.opacity(0.08))
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    Color.white.opacity(!isEnabled ? 0.08 : (isHovered ? 0.24 : 0.16)),
                    lineWidth: 0.75
                )
            )
            .contentShape(shape)
            .scaleEffect(isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.10), value: isPressed)
            .onHover { hoverState.isHovered = isEnabled && $0 }
            .onChange(of: isEnabled) { _, enabled in
                if !enabled {
                    hoverState.isHovered = false
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .toolboxMenuBarPopoverDidClose)) { _ in
                hoverState.isHovered = false
            }
    }
}

extension ButtonStyle where Self == ToolboxProminentButtonStyle {
    static var toolboxProminent: ToolboxProminentButtonStyle {
        ToolboxProminentButtonStyle(tone: .accent)
    }

    static func toolboxProminent(_ tone: ToolboxProminentTone) -> ToolboxProminentButtonStyle {
        ToolboxProminentButtonStyle(tone: tone)
    }
}

/// Bento Option C brand mark: 3 top squares over 1 wide bar.
struct ToolboxBentoMark: View {
    var size: CGFloat = 18
    var primaryColor: Color = .primary
    var accentColor: Color = .accentColor

    var body: some View {
        let sq = size * 0.255
        let gx = size * 0.115
        let gy = size * 0.125
        let barH = size * 0.285
        let totalW = sq * 3 + gx * 2
        let r = sq * 0.26

        VStack(spacing: gy) {
            HStack(spacing: gx) {
                RoundedRectangle(cornerRadius: r)
                    .fill(primaryColor)
                    .frame(width: sq, height: sq)
                RoundedRectangle(cornerRadius: r)
                    .fill(primaryColor)
                    .frame(width: sq, height: sq)
                RoundedRectangle(cornerRadius: r)
                    .fill(accentColor)
                    .frame(width: sq, height: sq)
            }
            RoundedRectangle(cornerRadius: r)
                .fill(primaryColor)
                .frame(width: totalW, height: barH)
        }
        .frame(width: size, height: size)
    }
}

extension NSWindow {
    /// Finds the first visible editable text field in `contentView`.
    @MainActor
    func firstEditableTextField() -> NSTextField? {
        Self.findEditableTextField(in: contentView)
    }

    /// Lays out the content view and moves first-responder focus into its first editable text field.
    @MainActor
    @discardableResult
    func focusFirstEditableTextField() -> NSTextField? {
        contentView?.layoutSubtreeIfNeeded()
        guard let field = firstEditableTextField() else { return nil }
        makeFirstResponder(field)
        return field
    }

    @MainActor
    private static func findEditableTextField(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let textField = view as? NSTextField,
           textField.isEditable,
           !textField.isHidden {
            return textField
        }
        for subview in view.subviews {
            if let match = findEditableTextField(in: subview) {
                return match
            }
        }
        return nil
    }
}

private struct ToolboxRowAnchorHighlightModifier: ViewModifier {
    let key: String
    let color: Color
    let cornerRadius: CGFloat
    @ObservedObject private var highlightState = AnchorHighlightState.shared

    func body(content: Content) -> some View {
        content.toolboxRowHighlight(
            highlightState.activeKey == key,
            color: color,
            cornerRadius: cornerRadius
        )
    }
}

internal struct ToolboxSectionAnchorHighlightModifier: ViewModifier {
    let key: String
    let color: Color
    @ObservedObject private var highlightState = AnchorHighlightState.shared

    func body(content: Content) -> some View {
        let isHighlighted = highlightState.activeKey == key
        content
            .overlay(
                RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                    .fill(color.opacity(isHighlighted ? 0.11 : 0))
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: ToolboxTheme.cardCornerRadius)
                    .strokeBorder(color.opacity(isHighlighted ? 0.48 : 0), lineWidth: 1.25)
                    .allowsHitTesting(false)
            )
            .animation(isHighlighted ? .easeOut(duration: 0.18) : .easeOut(duration: 0.55), value: isHighlighted)
    }
}

extension View {
    /// Applies a subtle, non-layout-shifting accent highlight pill behind a settings row.
    func toolboxRowHighlight(_ isHighlighted: Bool, color: Color, cornerRadius: CGFloat = 8) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(color.opacity(isHighlighted ? 0.12 : 0))
                    .padding(.horizontal, -8)
                    .padding(.vertical, -5)
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(color.opacity(isHighlighted ? 0.48 : 0), lineWidth: 1)
                    .padding(.horizontal, -8)
                    .padding(.vertical, -5)
                    .allowsHitTesting(false)
            )
            .animation(isHighlighted ? .easeOut(duration: 0.18) : .easeOut(duration: 0.55), value: isHighlighted)
    }

    /// Highlights this row briefly whenever `AnchorHighlightState.shared.activeKey` matches `key`.
    func toolboxRowAnchorHighlight(key: String, color: Color, cornerRadius: CGFloat = 8) -> some View {
        modifier(ToolboxRowAnchorHighlightModifier(key: key, color: color, cornerRadius: cornerRadius))
    }

    /// Highlights a full section card briefly whenever `AnchorHighlightState.shared.activeKey` matches `key`.
    func toolboxSectionAnchorHighlight(key: String, color: Color) -> some View {
        modifier(ToolboxSectionAnchorHighlightModifier(key: key, color: color))
    }
}
