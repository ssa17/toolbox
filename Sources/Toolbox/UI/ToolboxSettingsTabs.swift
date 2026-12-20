import SwiftUI

// MARK: - Tabbed feature settings pages (feature pages upgrade, S6)

/// A tab of a feature settings page. Conform the page's tab enum; the order of
/// `allCases` is the order of the tab bar.
protocol ToolboxSettingsTab: CaseIterable, Identifiable, Hashable where AllCases: RandomAccessCollection {
    /// Tab name, shown in the tab bar and as the tab's tooltip.
    var title: String { get }
    /// SF Symbol shown in the wide and icon-only tab bars.
    var symbolName: String { get }
    /// Tab that holds a deep-link anchor (e.g. "Edit" from the Keyboard Shortcuts hub),
    /// or nil when the page doesn't own that anchor.
    static func tab(focusing anchor: ModuleFocusAnchor) -> Self?
}

/// Full-width tab bar for a feature settings page. Shows icons and titles when there is
/// room, then titles only, then icons only (titles stay as tooltips).
struct ToolboxSettingsTabBar<Tab: ToolboxSettingsTab>: View {
    @Binding var selection: Tab
    let accentColor: Color
    /// Narrowest width that still shows icons and titles. Defaults to
    /// `max(460, 112 × tab count)`.
    var iconAndTitleMinWidth: CGFloat?
    /// Narrowest width that still shows titles. Defaults to `max(320, 80 × tab count)`.
    var titleMinWidth: CGFloat?

    init(
        selection: Binding<Tab>,
        accentColor: Color,
        iconAndTitleMinWidth: CGFloat? = nil,
        titleMinWidth: CGFloat? = nil
    ) {
        _selection = selection
        self.accentColor = accentColor
        self.iconAndTitleMinWidth = iconAndTitleMinWidth
        self.titleMinWidth = titleMinWidth
    }

    static func defaultIconAndTitleMinWidth(tabCount: Int) -> CGFloat {
        max(460, 112 * CGFloat(tabCount))
    }

    static func defaultTitleMinWidth(tabCount: Int) -> CGFloat {
        max(320, 80 * CGFloat(tabCount))
    }

    var body: some View {
        let count = Tab.allCases.count
        ViewThatFits(in: .horizontal) {
            bar(showsIcons: true, showsTitles: true)
                .frame(minWidth: iconAndTitleMinWidth ?? Self.defaultIconAndTitleMinWidth(tabCount: count))
            bar(showsIcons: false, showsTitles: true)
                .frame(minWidth: titleMinWidth ?? Self.defaultTitleMinWidth(tabCount: count))
            bar(showsIcons: true, showsTitles: false)
        }
    }

    private func bar(showsIcons: Bool, showsTitles: Bool) -> some View {
        ToolboxSegmentedControl(
            options: Array(Tab.allCases),
            selection: $selection,
            accentColor: accentColor,
            isFullWidth: true,
            label: { showsTitles ? $0.title : "" },
            symbol: showsIcons ? { $0.symbolName } : nil,
            helpText: { $0.title }
        )
    }
}

/// Scaffold for a tabbed feature settings page: optional header (e.g. a tip banner), the
/// tab bar, then the selected tab's content. It also follows deep links: when
/// `navState.pendingModuleFocus` targets this module, it switches to the tab that owns the
/// anchor and calls `onFocus` so the page can expand a disclosure holding it. The module
/// detail container then scrolls to the anchor and flashes it.
///
/// The selected tab lives in the page's own UI state (passed as `selection`), so pages
/// keep `initialTab:` init parameters for snapshots and deep links.
struct ToolboxTabbedSettingsPage<Tab: ToolboxSettingsTab, Header: View, Content: View>: View {
    let moduleID: String
    let accentColor: Color
    @Binding var selection: Tab
    var spacing: CGFloat
    var onFocus: ((ModuleFocusAnchor) -> Void)?
    let header: Header
    let content: (Tab) -> Content

    @ObservedObject private var navState = MainWindowController.shared.navState

    init(
        moduleID: String,
        accentColor: Color,
        selection: Binding<Tab>,
        spacing: CGFloat = 18,
        onFocus: ((ModuleFocusAnchor) -> Void)? = nil,
        @ViewBuilder header: () -> Header,
        @ViewBuilder content: @escaping (Tab) -> Content
    ) {
        self.moduleID = moduleID
        self.accentColor = accentColor
        _selection = selection
        self.spacing = spacing
        self.onFocus = onFocus
        self.header = header()
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            header

            ToolboxSettingsTabBar(selection: $selection, accentColor: accentColor)

            content(selection)
        }
        .onAppear {
            applyPendingFocus(navState.pendingModuleFocus)
        }
        .onChange(of: navState.pendingModuleFocus) { _, pending in
            applyPendingFocus(pending)
        }
    }

    private func applyPendingFocus(_ pending: PendingModuleFocus?) {
        guard let pending, pending.moduleID == moduleID else { return }
        if let tab = Self.tab(for: pending.anchor) {
            selection = tab
        }
        onFocus?(pending.anchor)
    }

    /// Tab a deep link should open, or nil to stay on the current tab.
    static func tab(for anchor: ModuleFocusAnchor) -> Tab? {
        Tab.tab(focusing: anchor)
    }
}

extension ToolboxTabbedSettingsPage where Header == EmptyView {
    init(
        moduleID: String,
        accentColor: Color,
        selection: Binding<Tab>,
        spacing: CGFloat = 18,
        onFocus: ((ModuleFocusAnchor) -> Void)? = nil,
        @ViewBuilder content: @escaping (Tab) -> Content
    ) {
        self.init(
            moduleID: moduleID,
            accentColor: accentColor,
            selection: selection,
            spacing: spacing,
            onFocus: onFocus,
            header: { EmptyView() },
            content: content
        )
    }
}
