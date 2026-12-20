import AppKit
import SwiftUI

enum SidebarDestination: Hashable {
    case dashboard
    case shortcuts
    case module(String)
    case jsonConfig
    case settings
    case support
    case developer(DeveloperSection)

    var isDeveloper: Bool {
        if case .developer = self { return true }
        return false
    }

    @MainActor
    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .shortcuts: return "Keyboard Shortcuts"
        case .module(let id):
            return ModuleRegistry.shared.module(withID: id)?.name ?? "Module"
        case .jsonConfig: return "JSON Config"
        case .settings: return "Settings & About"
        case .support: return "Support Toolbox"
        case .developer(let section): return section.title
        }
    }
}

enum WindowNavigationDirection: Equatable {
    case back
    case forward
}

enum ModuleFocusAnchor: String, Hashable, Sendable {
    case shortcuts = "toolbox.anchor.shortcuts"
    case floatingPill = "toolbox.anchor.floatingPill"
}

struct PendingModuleFocus: Equatable, Sendable {
    let id: UUID
    let moduleID: String
    let anchor: ModuleFocusAnchor

    init(id: UUID = UUID(), moduleID: String, anchor: ModuleFocusAnchor) {
        self.id = id
        self.moduleID = moduleID
        self.anchor = anchor
    }
}

/// Scroll anchor used for the Status Bar Menu customizer section on the Settings page.
let StatusBarMenuAnchorID = "toolbox.anchor.statusBarMenu"

/// Scroll anchor for the Appearance section (app icon + menu bar icon) on the Settings page.
let AppearanceAnchorID = "toolbox.anchor.appearance"

/// Scroll anchor used for the Software Updates section on the Settings page.
let SoftwareUpdatesAnchorID = "toolbox.anchor.softwareUpdates"

/// One-shot request to scroll the Settings page to a specific section.
struct PendingSettingsAnchor: Equatable, Sendable {
    let id: UUID
    let anchorID: String

    init(id: UUID = UUID(), anchorID: String) {
        self.id = id
        self.anchorID = anchorID
    }
}

enum ShortcutsHubAnchor: String, Hashable, Sendable {
    case hyperKey = "toolbox.anchor.hyperKey"
}

/// One-shot request to scroll the Keyboard Shortcuts hub to a specific section.
struct PendingShortcutsAnchor: Equatable, Sendable {
    let id: UUID
    let anchor: ShortcutsHubAnchor

    init(id: UUID = UUID(), anchor: ShortcutsHubAnchor) {
        self.id = id
        self.anchor = anchor
    }
}

/// Coordinates subtle accent-tinted highlight flashes after deep-link auto-scrolling lands.
@MainActor
final class AnchorHighlightState: ObservableObject {
    static let shared = AnchorHighlightState()

    @Published private(set) var activeKey: String? = nil

    private var activeToken: UUID?
    private var flashTask: Task<Void, Never>?

    private init() {}

    static func moduleKey(moduleID: String, anchor: ModuleFocusAnchor) -> String {
        "\(moduleID).\(anchor.rawValue)"
    }

    static func settingsKey(_ anchorID: String) -> String {
        "settings.\(anchorID)"
    }

    static func shortcutsKey(_ anchor: ShortcutsHubAnchor) -> String {
        "shortcuts.\(anchor.rawValue)"
    }

    func flash(
        key: String,
        delay: Duration = .milliseconds(160),
        hold: Duration = .milliseconds(1300)
    ) {
        flashTask?.cancel()
        activeKey = nil
        let token = UUID()
        activeToken = token

        if delay <= .zero {
            activeKey = key
            flashTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: hold)
                guard !Task.isCancelled, let self, self.activeToken == token else { return }
                if self.activeKey == key {
                    self.activeKey = nil
                }
            }
            return
        }

        flashTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.activeToken == token else { return }
            self.activeKey = key

            try? await Task.sleep(for: hold)
            guard !Task.isCancelled, self.activeToken == token else { return }
            if self.activeKey == key {
                self.activeKey = nil
            }
        }
    }

    func clear() {
        flashTask?.cancel()
        flashTask = nil
        activeToken = nil
        activeKey = nil
    }
}

@MainActor
final class NavigationState: ObservableObject {
    private static let maxHistoryCount = 50

    @Published var selection: SidebarDestination = .dashboard
    @Published var pendingModuleFocus: PendingModuleFocus? = nil
    @Published var pendingSettingsAnchor: PendingSettingsAnchor? = nil
    @Published var pendingShortcutsAnchor: PendingShortcutsAnchor? = nil
    @Published var isSidebarVisible: Bool = true
    @Published var isCompactDrawerOpen: Bool = false
    @Published var isCompactLayout: Bool = false
    @Published private(set) var history: [SidebarDestination] = []
    @Published private(set) var forwardHistory: [SidebarDestination] = []

    var previousDestination: SidebarDestination? {
        history.last ?? (selection != .dashboard ? .dashboard : nil)
    }

    var nextDestination: SidebarDestination? {
        forwardHistory.last
    }

    var canGoBack: Bool {
        previousDestination != nil
    }

    var canGoForward: Bool {
        nextDestination != nil
    }

    @MainActor
    var backHelpText: String {
        previousDestination.map { "Back to \($0.title) (⌘[)" } ?? "Back (⌘[)"
    }

    @MainActor
    var forwardHelpText: String {
        nextDestination.map { "Forward to \($0.title) (⌘])" } ?? "Forward (⌘])"
    }

    func navigate(to destination: SidebarDestination) {
        AnchorHighlightState.shared.clear()
        isCompactDrawerOpen = false
        guard destination != selection else { return }
        pushHistory(selection)
        forwardHistory.removeAll()
        selection = destination
    }

    func navigate(toModule moduleID: String, focusing anchor: ModuleFocusAnchor) {
        pendingModuleFocus = PendingModuleFocus(moduleID: moduleID, anchor: anchor)
        navigate(to: .module(moduleID))
    }

    /// Open the Settings page scrolled to a specific section anchor.
    @MainActor
    func navigate(toSettingsAnchor anchorID: String) {
        pendingSettingsAnchor = PendingSettingsAnchor(anchorID: anchorID)
        navigate(to: .settings)
    }

    /// Open the Settings page scrolled to the Status Bar Menu customizer.
    @MainActor
    func navigate(toMenuCustomizer anchorID: String) {
        navigate(toSettingsAnchor: anchorID)
    }

    /// Open the Keyboard Shortcuts hub scrolled to a specific section anchor.
    @MainActor
    func navigate(toShortcutsAnchor anchor: ShortcutsHubAnchor) {
        pendingShortcutsAnchor = PendingShortcutsAnchor(anchor: anchor)
        navigate(to: .shortcuts)
    }

    @discardableResult
    func goBack() -> Bool {
        AnchorHighlightState.shared.clear()
        if let previous = history.popLast() {
            pushForward(selection)
            selection = previous
            return true
        } else if selection != .dashboard {
            pushForward(selection)
            selection = .dashboard
            return true
        }
        return false
    }

    @discardableResult
    func goForward() -> Bool {
        AnchorHighlightState.shared.clear()
        guard let next = forwardHistory.popLast() else { return false }
        pushHistory(selection)
        selection = next
        return true
    }

    func toggleSidebar() {
        isSidebarVisible.toggle()
    }

    func pruneDeveloperDestinations(fallback: SidebarDestination = .settings) {
        history.removeAll(where: \.isDeveloper)
        forwardHistory.removeAll(where: \.isDeveloper)
        if selection.isDeveloper {
            selection = fallback
        }
        history = Self.deduplicatedStack(history, excludingTopMatching: selection)
        forwardHistory = Self.deduplicatedStack(forwardHistory, excludingTopMatching: selection)
    }

    internal func resetHistoryForTesting(selection: SidebarDestination = .dashboard) {
        AnchorHighlightState.shared.clear()
        history.removeAll()
        forwardHistory.removeAll()
        self.selection = selection
        pendingModuleFocus = nil
        pendingSettingsAnchor = nil
        pendingShortcutsAnchor = nil
    }

    private func pushHistory(_ destination: SidebarDestination) {
        history.append(destination)
        if history.count > Self.maxHistoryCount {
            history.removeFirst(history.count - Self.maxHistoryCount)
        }
    }

    private func pushForward(_ destination: SidebarDestination) {
        forwardHistory.append(destination)
        if forwardHistory.count > Self.maxHistoryCount {
            forwardHistory.removeFirst(forwardHistory.count - Self.maxHistoryCount)
        }
    }

    private static func deduplicatedStack(
        _ stack: [SidebarDestination],
        excludingTopMatching current: SidebarDestination
    ) -> [SidebarDestination] {
        var result: [SidebarDestination] = []
        result.reserveCapacity(stack.count)
        for item in stack where result.last != item {
            result.append(item)
        }
        while result.last == current {
            result.removeLast()
        }
        return result
    }
}

@MainActor
internal final class ToolboxWindow: NSWindow {
    weak var navigationState: NavigationState?
    private var scrollCursorSyncWorkItem: DispatchWorkItem?
    /// Set by `DashboardStackGuard` while a tool window hands focus back to another app, so AppKit
    /// doesn't promote the Dashboard to key (which also raises it) in that window's place.
    var refusesFocusPromotion = false

    override var canBecomeKey: Bool { refusesFocusPromotion ? false : super.canBecomeKey }
    override var canBecomeMain: Bool { refusesFocusPromotion ? false : super.canBecomeMain }

    static func navigationDirection(forOtherMouseButton buttonNumber: Int) -> WindowNavigationDirection? {
        switch buttonNumber {
        case 3: return .back
        case 4: return .forward
        default: return nil
        }
    }

    static func navigationDirection(forSwipeDeltaX deltaX: CGFloat) -> WindowNavigationDirection? {
        if deltaX > 0 { return .back }
        if deltaX < 0 { return .forward }
        return nil
    }

    private var canPerformWindowNavigation: Bool {
        attachedSheet == nil
            && sheets.isEmpty
            && !PermissionsManager.shared.isPresentingOnboardingModal
            && PointerCursorNSView.activeDragCursor == nil
    }

    @discardableResult
    private func performNavigation(_ direction: WindowNavigationDirection) -> Bool {
        guard canPerformWindowNavigation, let navigationState else { return false }
        let canNavigate = (direction == .back) ? navigationState.canGoBack : navigationState.canGoForward
        guard canNavigate else { return false }
        if firstResponder is NSText {
            makeFirstResponder(nil)
        }
        let didNavigate: Bool
        switch direction {
        case .back:
            didNavigate = navigationState.goBack()
        case .forward:
            didNavigate = navigationState.goForward()
        }
        if didNavigate {
            RunLoop.main.perform(inModes: [.common]) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    PointerCursorNSView.syncCursor(in: self)
                }
            }
        }
        return didNavigate
    }

    override var contentMinSize: NSSize {
        get { super.contentMinSize }
        set {
            super.contentMinSize = NSSize(
                width: max(newValue.width, MainWindowController.minimumContentSize.width),
                height: max(newValue.height, MainWindowController.minimumContentSize.height)
            )
        }
    }

    override var minSize: NSSize {
        get { super.minSize }
        set {
            super.minSize = NSSize(
                width: max(newValue.width, MainWindowController.minimumContentSize.width),
                height: max(newValue.height, MainWindowController.minimumContentSize.height + 28)
            )
        }
    }

    override func sendEvent(_ event: NSEvent) {
        // A deliberate click on the Dashboard always wins: it lifts any hand-off block and cancels
        // a pending stack restore (cheap when there's nothing to cancel).
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            MainWindowController.shared.stackGuard.noteDeliberateClick()
        }
        switch event.type {
        case .otherMouseDown:
            if let direction = Self.navigationDirection(forOtherMouseButton: event.buttonNumber),
               canPerformWindowNavigation {
                performNavigation(direction)
                return
            }
        case .otherMouseUp:
            if Self.navigationDirection(forOtherMouseButton: event.buttonNumber) != nil,
               canPerformWindowNavigation {
                return
            }
        case .swipe:
            if let direction = Self.navigationDirection(forSwipeDeltaX: event.deltaX),
               canPerformWindowNavigation {
                performNavigation(direction)
                return
            }
        default:
            break
        }
        if event.type == .leftMouseDown,
           contentLayoutRect.contains(event.locationInWindow),
           let textView = firstResponder as? NSTextView {
            let ptInTextView = textView.convert(event.locationInWindow, from: nil)
            if !textView.bounds.contains(ptInTextView) {
                makeFirstResponder(nil)
            }
        }
        super.sendEvent(event)
        switch event.type {
        case .mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate, .leftMouseDown, .leftMouseUp:
            scrollCursorSyncWorkItem?.cancel()
            scrollCursorSyncWorkItem = nil
            PointerCursorNSView.syncCursor(in: self)
            if event.type == .leftMouseDown || event.type == .leftMouseUp {
                RunLoop.main.perform(inModes: [.common]) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        PointerCursorNSView.syncCursor(in: self)
                    }
                }
            }
        case .scrollWheel:
            scrollCursorSyncWorkItem?.cancel()
            if event.phase == .ended || event.momentumPhase == .ended {
                scrollCursorSyncWorkItem = nil
                PointerCursorNSView.syncCursor(in: self)
            } else {
                let workItem = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.isVisible else { return }
                        PointerCursorNSView.syncCursor(in: self)
                    }
                }
                scrollCursorSyncWorkItem = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.075, execute: workItem)
            }
        default:
            break
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if PointerCursorNSView.handleCursorUpdate(in: self) {
            return
        }
        super.cursorUpdate(with: event)
    }

    override func swipe(with event: NSEvent) {
        if let direction = Self.navigationDirection(forSwipeDeltaX: event.deltaX),
           canPerformWindowNavigation {
            performNavigation(direction)
            return
        }
        super.swipe(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, canPerformWindowNavigation {
            let relevantMods = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if relevantMods == .command {
                switch event.charactersIgnoringModifiers {
                case "[":
                    performNavigation(.back)
                    return true
                case "]":
                    performNavigation(.forward)
                    return true
                default:
                    if !(firstResponder is NSText) {
                        if event.keyCode == 123 { // kVK_LeftArrow
                            performNavigation(.back)
                            return true
                        }
                        if event.keyCode == 124 { // kVK_RightArrow
                            performNavigation(.forward)
                            return true
                        }
                    }
                }
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    static let shared = MainWindowController()
    static let defaultContentSize = NSSize(width: 1140, height: 760)
    static let minimumContentSize = NSSize(width: 340, height: 300)
    static let compactSidebarBreakpoint: CGFloat = 700

    let navState = NavigationState()
    private var window: NSWindow?
    internal var currentWindow: NSWindow? { window }
    /// Keeps the Dashboard from coming forward unless the user opens or switches to it.
    let stackGuard = DashboardStackGuard()

    private override init() {
        super.init()
    }

    @discardableResult
    internal func ensureWindow() -> NSWindow {
        if let window { return window }

        let rootView = MainSplitView(navState: navState)
        let hosting = PointerCursorHostingView(rootView: rootView)
        // Prevent SwiftUI's ScrollView from overriding NSWindow's minimum size constraints.
        hosting.sizingOptions = []

        let win = ToolboxWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultContentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Toolbox"
        win.navigationState = navState
        ToolboxTheme.applyDarkAppearance(to: win)
        win.isReleasedWhenClosed = false
        win.titlebarAppearsTransparent = false
        win.isMovableByWindowBackground = false
        win.acceptsMouseMovedEvents = true
        win.delegate = self
        win.contentView = hosting
        win.layoutIfNeeded()
        win.contentMinSize = Self.minimumContentSize
        win.minSize = NSSize(width: max(win.minSize.width, Self.minimumContentSize.width), height: max(win.minSize.height, Self.minimumContentSize.height + 28))
        win.center()
        self.window = win
        stackGuard.install(for: win)
        return win
    }

    static func screen(containing point: NSPoint, in screens: [NSScreen] = NSScreen.screens) -> NSScreen? {
        screens.first(where: { NSMouseInRect(point, $0.frame, false) }) ?? NSScreen.main ?? screens.first
    }

    static func centeredWindowFrame(
        currentSize: NSSize,
        onScreenVisibleFrame visibleFrame: NSRect
    ) -> NSRect {
        let width = min(max(currentSize.width, minimumContentSize.width), visibleFrame.width)
        let height = min(max(currentSize.height, minimumContentSize.height + 28), visibleFrame.height)
        let minX = visibleFrame.minX
        let maxX = max(minX, visibleFrame.maxX - width)
        let minY = visibleFrame.minY
        let maxY = max(minY, visibleFrame.maxY - height)
        let originX = min(max(round(visibleFrame.midX - width / 2), minX), maxX)
        let originY = min(max(round(visibleFrame.midY - height / 2), minY), maxY)
        return NSRect(x: originX, y: originY, width: width, height: height)
    }

    @discardableResult
    internal func repositionWindowToScreen(
        containing point: NSPoint,
        window win: NSWindow,
        forceIfVisibleOnOtherScreen: Bool = true
    ) -> NSScreen? {
        guard let targetScreen = Self.screen(containing: point) else { return nil }
        let windowCenter = NSPoint(x: win.frame.midX, y: win.frame.midY)
        let isCenterOnTargetScreen = targetScreen.frame.contains(windowCenter)
        let isSameAppKitScreen = (win.screen === targetScreen) && isCenterOnTargetScreen
        let shouldReposition = win.isVisible
            ? (forceIfVisibleOnOtherScreen && !isSameAppKitScreen)
            : !isCenterOnTargetScreen
        if shouldReposition {
            let nextFrame = Self.centeredWindowFrame(
                currentSize: win.frame.size,
                onScreenVisibleFrame: targetScreen.visibleFrame
            )
            win.setFrame(nextFrame, display: win.isVisible)
        }
        return targetScreen
    }

    /// The Dashboard (or a sheet on it) is the window the user is in right now. Permission flows
    /// use this to come back to the Dashboard only when that's where the request started.
    var isDashboardFocused: Bool {
        guard let window, NSApp.isActive else { return false }
        return DashboardStackGuard.isFocused(window, keyWindow: NSApp.keyWindow)
    }

    /// Opens or focuses the main window. Pass `nil` to preserve the user's current page.
    func show(destination: SidebarDestination? = nil) {
        stackGuard.noteExplicitShow()
        if let destination {
            navState.navigate(to: destination)
        }

        let win = ensureWindow()
        if win.isMiniaturized {
            win.deminiaturize(nil)
        }
        repositionWindowToScreen(containing: NSEvent.mouseLocation, window: win)
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(nil)
        win.contentMinSize = Self.minimumContentSize
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Opens or focuses the main window on a module page scrolled to a specific section anchor.
    func show(module moduleID: String, focusing anchor: ModuleFocusAnchor) {
        navState.navigate(toModule: moduleID, focusing: anchor)
        show(destination: nil)
    }

    /// Opens or focuses the main window on the Settings page scrolled to a specific section anchor.
    func show(settingsAnchor anchorID: String) {
        navState.navigate(toSettingsAnchor: anchorID)
        show(destination: nil)
    }

    /// Opens or focuses the main window on the Keyboard Shortcuts hub scrolled to a specific section anchor.
    func show(shortcutsAnchor anchor: ShortcutsHubAnchor) {
        navState.navigate(toShortcutsAnchor: anchor)
        show(destination: nil)
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(
            width: max(frameSize.width, Self.minimumContentSize.width),
            height: max(frameSize.height, Self.minimumContentSize.height + 28)
        )
    }

    static func makeRootView(navState: NavigationState) -> some View {
        MainSplitView(navState: navState)
    }
}

struct MainSplitView: View {
    @ObservedObject var navState: NavigationState
    @ObservedObject private var registry = ModuleRegistry.shared
    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject private var updateManager = UpdateManager.shared
    @ObservedObject private var developerMode = DeveloperModeManager.shared
    @ObservedObject private var healthChecks = DeveloperHealthCheckRunner.shared
    @ObservedObject private var hotKeys = HotKeyManager.shared
    @ObservedObject private var callControls = ModuleRegistry.shared.callControls
    @ObservedObject private var screenOCR = ModuleRegistry.shared.screenOCR
    @ObservedObject private var supportState = SupportState.shared
    @ObservedObject private var permissionHelper = PermissionHelperPanelController.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let isCompactWidth = proxy.size.width < MainWindowController.compactSidebarBreakpoint
            mainSplitContent(isCompactWidth: isCompactWidth, availableWidth: proxy.size.width)
                .onAppear {
                    if navState.isCompactLayout != isCompactWidth {
                        navState.isCompactLayout = isCompactWidth
                    }
                    if !isCompactWidth && navState.isCompactDrawerOpen {
                        navState.isCompactDrawerOpen = false
                    }
                }
                .onChange(of: isCompactWidth) { _, compact in
                    navState.isCompactLayout = compact
                    if !compact {
                        navState.isCompactDrawerOpen = false
                    }
                }
        }
        .onChange(of: developerMode.isUnlocked) { _, unlocked in
            if !unlocked {
                navState.pruneDeveloperDestinations(fallback: .settings)
            }
        }
        .background {
            ZStack {
                Button("") {
                    guard !permissions.isPresentingOnboardingModal else { return }
                    navState.goBack()
                }
                .keyboardShortcut("[", modifiers: .command)

                Button("") {
                    guard !permissions.isPresentingOnboardingModal else { return }
                    navState.goForward()
                }
                .keyboardShortcut("]", modifiers: .command)
            }
            .hidden()
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    if navState.isCompactLayout {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            navState.isCompactDrawerOpen.toggle()
                        }
                    } else {
                        navState.toggleSidebar()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .help(
                    navState.isCompactLayout
                        ? (navState.isCompactDrawerOpen ? "Hide Sidebar" : "Show Sidebar")
                        : (navState.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar")
                )
                .pointerCursor()
            }

            ToolbarItemGroup(placement: .navigation) {
                Button {
                    navState.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!navState.canGoBack)
                .help(navState.backHelpText)
                .accessibilityLabel("Back")
                .pointerCursor(navState.canGoBack)

                Button {
                    navState.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!navState.canGoForward)
                .help(navState.forwardHelpText)
                .accessibilityLabel("Forward")
                .pointerCursor(navState.canGoForward)
            }

            if supportState.isSupporterUnlocked {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        navState.navigate(to: .support)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "heart.fill")
                                .toolboxFont(.caption2.weight(.bold))
                            Text("Supporter")
                                .toolboxFont(.caption.weight(.semibold))
                        }
                        .foregroundStyle(.pink)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(
                            Color.pink.opacity(0.14),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    Color.pink.opacity(0.35),
                                    lineWidth: 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Thank you for supporting Toolbox!")
                    .pointerCursor()
                }
            }
        }
        // While a dialog is up, nothing behind it takes clicks, Tab, shortcuts or VoiceOver.
        .disabled(activeDialog != nil)
        .accessibilityHidden(activeDialog != nil)
        .overlay {
            ToolboxDialogHost(active: activeDialog, onBackdropTap: dismissActiveDialog) { dialog in
                switch dialog {
                case .accessibilityOnboarding:
                    AccessibilityOnboardingModalView(permissions: permissions)
                case .developerPIN:
                    DeveloperPinPromptView(
                        onUnlocked: {
                            developerMode.dismissPinPrompt()
                            HUDToast.shared.show(
                                title: "Developer Tools unlocked",
                                symbol: "wrench.and.screwdriver.fill",
                                tint: .toolboxDeveloper
                            )
                            MainWindowController.shared.show(destination: .developer(.updates))
                        },
                        onCancel: { developerMode.dismissPinPrompt() }
                    )
                case .supporterThanks:
                    SupporterUnlockSheet(
                        onCustomize: {
                            supportState.isThankYouPresented = false
                            navState.selection = .settings
                        },
                        onDismiss: { supportState.isThankYouPresented = false }
                    )
                }
            }
        }
        .toolboxDarkAppearance()
    }

    @ViewBuilder
    private func mainSplitContent(isCompactWidth: Bool, availableWidth: CGFloat) -> some View {
        let sidebarWidth: CGFloat = switch configManager.config.general.textSize {
        case .small, .standard: 228
        case .large: 250
        case .extraLarge: 270
        }
        if isCompactWidth {
            ZStack(alignment: .leading) {
                detailColumnView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if navState.isCompactDrawerOpen {
                    Color.black.opacity(0.42)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                navState.isCompactDrawerOpen = false
                            }
                        }

                    sidebarView
                        .frame(width: min(sidebarWidth, max(190, availableWidth * 0.78)))
                        .background(Color(nsColor: .windowBackgroundColor))
                        .overlay(alignment: .trailing) {
                            Divider()
                        }
                        .shadow(color: .black.opacity(0.38), radius: 16, x: 4, y: 0)
                        .transition(.move(edge: .leading))
                }
            }
            .animation(.easeInOut(duration: 0.16), value: navState.isCompactDrawerOpen)
        } else {
            HStack(spacing: 0) {
                if navState.isSidebarVisible {
                    sidebarView
                        .frame(width: sidebarWidth)
                        .transition(.move(edge: .leading).combined(with: .opacity))

                    Divider()
                }

                detailColumnView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .animation(.easeInOut(duration: 0.16), value: navState.isSidebarVisible)
        }
    }

    private var detailColumnView: some View {
        VStack(spacing: 0) {
            if let newVer = updateManager.pendingUpdateVersion {
                updateAvailableBanner(version: newVer)
            }

            if navState.selection != .dashboard {
                detailTopBar
                    .transition(.opacity)
            }

            Group {
                switch navState.selection {
                case .dashboard:
                    DashboardView(
                        onSelectModule: { id in
                            navState.navigate(to: .module(id))
                        }
                    )
                case .shortcuts:
                    ShortcutsHubView(navState: navState)
                case .module(let id):
                    if let module = registry.module(withID: id) {
                        ModuleDetailContainerView(module: module)
                    } else {
                        Text("Module not found")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                case .jsonConfig:
                    ConfigEditorView()
                case .settings:
                    SettingsView()
                case .support:
                    SupportView()
                case .developer(let section):
                    if developerMode.isUnlocked {
                        DeveloperToolsView(section: section)
                    } else {
                        SettingsView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // One page identity per destination, so a switch fades the old page out and
            // settles the new one in (see `pageTransition`).
            .id(navState.selection)
            .transition(pageTransition)
        }
        .animation(ToolboxMotion.isAutomatedRun ? nil : pageAnimation, value: navState.selection)
    }

    /// Page switch: the new page fades in while lifting 8 pt into place; the old one
    /// fades out quickly. Reduce Motion keeps only the fade.
    private var pageTransition: AnyTransition {
        guard !ToolboxMotion.isAutomatedRun else { return .identity }
        return .asymmetric(
            insertion: reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)),
            removal: .opacity.animation(.easeOut(duration: 0.1))
        )
    }

    private var pageAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.22)
    }

    private var sidebarView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("OVERVIEW")
                            .toolboxFont(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .tracking(0.6)
                            .padding(.horizontal, 8)

                        Button {
                            navState.navigate(to: .dashboard)
                        } label: {
                            let isDashboardSelected = navState.selection == .dashboard
                            HStack(spacing: 8) {
                                Image(systemName: "square.grid.2x2")
                                    .foregroundStyle(isDashboardSelected ? Color.white : ToolboxTheme.accentBlue)
                                Text("Dashboard")
                                    .toolboxFont(.callout.weight(.medium))
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background {
                                if isDashboardSelected {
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
                            .foregroundStyle(isDashboardSelected ? .white : .primary)
                            .menuRowHover(
                                cornerRadius: 8,
                                fillOpacity: isDashboardSelected ? 0 : 0.055,
                                borderOpacity: isDashboardSelected ? 0 : 0.08
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .pointerCursor()
                        .id(SidebarDestination.dashboard)

                        Button {
                            navState.navigate(to: .shortcuts)
                        } label: {
                            let isShortcutsSelected = navState.selection == .shortcuts
                            let hasShortcutConflicts = !ShortcutCatalog.activeConflictDescriptorIDs(
                                in: configManager.config,
                                hotKeyManager: hotKeys
                            ).isEmpty
                            HStack(spacing: 8) {
                                Image(systemName: "keyboard")
                                    .foregroundStyle(isShortcutsSelected ? Color.white : ToolboxTheme.readableAccentText(for: .indigo))
                                Text("Keyboard Shortcuts")
                                    .toolboxFont(.callout.weight(.medium))
                                    .lineLimit(1)
                                Spacer()
                                if hasShortcutConflicts {
                                    Circle()
                                        .fill(Color.toolboxWarning)
                                        .overlay {
                                            if isShortcutsSelected {
                                                Circle()
                                                    .strokeBorder(Color.white.opacity(0.90), lineWidth: 1.25)
                                            }
                                        }
                                        .frame(width: 7, height: 7)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background {
                                if isShortcutsSelected {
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
                            .foregroundStyle(isShortcutsSelected ? .white : .primary)
                            .menuRowHover(
                                cornerRadius: 8,
                                fillOpacity: isShortcutsSelected ? 0 : 0.055,
                                borderOpacity: isShortcutsSelected ? 0 : 0.08
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .pointerCursor()
                        .id(SidebarDestination.shortcuts)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("MODULES")
                            .toolboxFont(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .tracking(0.6)
                            .padding(.horizontal, 8)

                        ForEach(registry.modules.filter { $0.id != "hyper_key" }, id: \.id) { module in
                            let dest = SidebarDestination.module(module.id)
                            let isSelected = navState.selection == dest
                            let moduleStatus = module.statusText(
                                in: configManager.config,
                                accessibilityGranted: permissions.isAccessibilityGranted
                            )
                            let dotColor: Color = {
                                if !module.isEnabled(in: configManager.config) {
                                    return Color.secondary.opacity(0.35)
                                }
                                if let tint = module.attentionTint(in: configManager.config) {
                                    return tint
                                }
                                if !module.supportsEnableToggle {
                                    if module is CleanLockModule {
                                        return module.isRunning ? Color.red : Color.secondary.opacity(0.45)
                                    }
                                    return module.isRunning ? Color.green : Color.blue.opacity(0.75)
                                }
                                return Color.green
                            }()

                            Button {
                                navState.navigate(to: dest)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: module.symbolName)
                                        .foregroundStyle(isSelected ? .white : ToolboxTheme.readableAccentText(for: module.accentColor))
                                        .frame(width: 16)
                                    Text(module.name)
                                        .toolboxFont(.callout)
                                        .lineLimit(1)
                                    Spacer()
                                    Circle()
                                        .fill(dotColor)
                                        .overlay {
                                            if isSelected {
                                                Circle()
                                                    .strokeBorder(Color.white.opacity(0.90), lineWidth: 1.25)
                                            }
                                        }
                                        .frame(width: 7, height: 7)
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
                            .help("\(module.name): \(moduleStatus)")
                            .pointerCursor()
                            .id(dest)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("CONFIGURATION")
                            .toolboxFont(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .tracking(0.6)
                            .padding(.horizontal, 8)

                        sidebarConfigItem(
                            title: "JSON Config",
                            symbol: "curlybraces",
                            destination: .jsonConfig
                        )
                        sidebarConfigItem(
                            title: "Settings & About",
                            symbol: "gearshape",
                            destination: .settings,
                            badge: updateManager.pendingUpdateVersion.map { "v\($0)" }
                        )
                        sidebarConfigItem(
                            title: "Support Toolbox",
                            symbol: "heart.fill",
                            symbolColor: .pink,
                            destination: .support,
                            badge: supportState.isSupporterUnlocked ? "♥" : nil,
                            badgeColor: .pink
                        )
                    }

                    if developerMode.isUnlocked {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("DEVELOPER")
                                .toolboxFont(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .tracking(0.6)
                                .padding(.horizontal, 8)

                            ForEach(DeveloperSection.allCases) { section in
                                let badgeInfo = developerBadge(for: section)
                                sidebarConfigItem(
                                    title: section.title,
                                    symbol: section.symbolName,
                                    destination: .developer(section),
                                    badge: badgeInfo?.text,
                                    badgeColor: badgeInfo?.color ?? .blue
                                )
                            }

                            Divider()
                                .padding(.vertical, 3)

                            Button {
                                developerMode.lock()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "lock.fill")
                                    Text("Lock developer mode")
                                        .toolboxFont(.callout.weight(.medium))
                                    Spacer()
                                }
                                .foregroundStyle(.red)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.red.opacity(0.10))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .strokeBorder(Color.red.opacity(0.30), lineWidth: 1)
                                        )
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                            .pointerCursor()
                        }
                    }

                }
                .padding(12)
            }
            .background(Color.primary.opacity(0.03))
            .onAppear {
                proxy.scrollTo(navState.selection)
            }
            .onChange(of: navState.selection) { _, destination in
                proxy.scrollTo(destination)
            }
        }
    }

    private func sidebarConfigItem(
        title: String,
        symbol: String,
        symbolColor: Color = .secondary,
        destination: SidebarDestination,
        badge: String? = nil,
        badgeColor: Color = .blue
    ) -> some View {
        let isSelected = navState.selection == destination
        return Button {
            navState.navigate(to: destination)
        } label: {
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
        .id(destination)
    }

    /// The dialog to show over the window; each owner keeps its own flag.
    private var activeDialog: ToolboxDialogID? {
        if permissions.isPresentingOnboardingModal { return .accessibilityOnboarding }
        if developerMode.isPinPromptPresented { return .developerPIN }
        if supportState.isThankYouPresented { return .supporterThanks }
        return nil
    }

    private func dismissActiveDialog() {
        switch activeDialog {
        case .accessibilityOnboarding: permissions.dismissOnboardingModal(markSeen: true)
        case .developerPIN: developerMode.dismissPinPrompt()
        case .supporterThanks: supportState.isThankYouPresented = false
        case nil: break
        }
    }

    private func developerBadge(for section: DeveloperSection) -> (text: String, color: Color)? {
        switch section {
        case .updates:
            return (updateManager.isSimulatingState || updateManager.isUsingCustomScheduleInterval)
                ? ("SIM", .toolboxDeveloper)
                : nil
        case .uiAndModules:
            return nil
        case .permissions:
            return permissions.hasSimulatedGrant || permissionHelper.isPreview ? ("SIM", .toolboxDeveloper) : nil
        case .screenOCR:
            return screenOCR.isRunningPipelineTest || screenOCR.isRunningSelfCheck ? ("TEST", .toolboxDeveloper) : nil
        case .callControls:
            return callControls.developerSimulation != nil ? ("SIM", .toolboxDeveloper) : nil
        case .eventsAndTaps:
            return nil
        case .hotKeysAndConfig:
            if !hotKeys.registrationErrors.isEmpty {
                return ("\(hotKeys.registrationErrors.count)", .red)
            }
            return nil
        case .checksAndDiagnostics:
            if healthChecks.failCount > 0 {
                return ("\(healthChecks.failCount)", .red)
            }
            return nil
        }
    }

    private func updateAvailableBanner(version: String) -> some View {
        let sizeNote = updateManager.formattedPendingSize.map { " (\($0))" } ?? ""
        return Button {
            updateManager.openPendingUpdateOrCheck()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .toolboxFont(.caption.weight(.bold))
                Text("Toolbox v\(version) is available\(sizeNote). Click to review and update.")
                    .toolboxFont(.caption.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                Text("Update…")
                    .toolboxFont(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.22), in: Capsule())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: 30)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.16, green: 0.45, blue: 0.94), Color(red: 0.10, green: 0.36, blue: 0.84)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .menuRowHover(cornerRadius: 0, color: .white, fillOpacity: 0.08, borderOpacity: 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .pointerCursor()
    }

    private var detailTopBar: some View {
        BackToDashboardBar {
            navState.navigate(to: .dashboard)
        }
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }
}
