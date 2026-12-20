import AppKit
import SwiftUI

// MARK: - App list editor (feature pages upgrade, S5)

/// UI state of a `ToolboxAppListEditor` (`@State` needs SwiftUIMacros).
@MainActor
final class ToolboxAppListEditorState: ObservableObject {
    @Published var isExpanded: Bool
    @Published var showsManualEntry = false
    @Published var manualText = ""
    @Published var entryError: String?

    init(isExpanded: Bool) {
        self.isExpanded = isExpanded
    }
}

/// A list of apps chosen by bundle ID (exclusions, allowlists): an **Add App…** button
/// with the standard `ToolboxAppPickerMenu`, rows with icon, name, bundle ID and a remove
/// button, a one-line empty state, optional **Reset to defaults**, and an optional
/// collapsed mode (a `ToolboxDisclosureCard` whose title shows the count).
struct ToolboxAppListEditor: View {
    let title: String
    @Binding var bundleIDs: [String]
    let accentColor: Color
    var emptyMessage: String
    var summary: String?
    var symbol: String
    var defaultBundleIDs: [String]?
    var isCollapsible: Bool
    /// Refuses an app with a one-line reason (e.g. protected system apps), or nil to allow.
    var reject: ((String) -> String?)?

    @StateObject private var state: ToolboxAppListEditorState
    @StateObject private var anchor = ToolboxAppPickerAnchor()
    @ObservedObject private var installedApps = ToolboxInstalledApps.shared

    init(
        title: String,
        bundleIDs: Binding<[String]>,
        accentColor: Color,
        emptyMessage: String = "No apps yet.",
        summary: String? = nil,
        symbol: String = "app.badge",
        defaultBundleIDs: [String]? = nil,
        isCollapsible: Bool = false,
        startsExpanded: Bool = false,
        reject: ((String) -> String?)? = nil
    ) {
        self.title = title
        _bundleIDs = bundleIDs
        self.accentColor = accentColor
        self.emptyMessage = emptyMessage
        self.summary = summary
        self.symbol = symbol
        self.defaultBundleIDs = defaultBundleIDs
        self.isCollapsible = isCollapsible
        self.reject = reject
        _state = StateObject(wrappedValue: ToolboxAppListEditorState(isExpanded: startsExpanded))
    }

    /// Disclosure title in collapsed mode, e.g. "Excluded Apps (3)".
    static func collapsedTitle(_ title: String, count: Int) -> String {
        count > 0 ? "\(title) (\(count))" : title
    }

    var body: some View {
        if isCollapsible {
            ToolboxDisclosureCard(
                title: Self.collapsedTitle(title, count: bundleIDs.count),
                summary: summary ?? emptyMessage,
                symbol: symbol,
                accentColor: accentColor,
                isExpanded: $state.isExpanded
            ) {
                content
            }
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    presentPicker()
                } label: {
                    Label("Add App…", systemImage: "plus")
                }
                .buttonStyle(.toolboxSecondary(tint: accentColor))
                .background(ToolboxAppPickerAnchorView(anchor: anchor))
                .help("Add a running or installed app")
                .pointerCursor()

                Spacer(minLength: 8)

                if let defaultBundleIDs {
                    let isDefault = bundleIDs == defaultBundleIDs
                    Button("Reset to defaults") {
                        bundleIDs = defaultBundleIDs
                        state.entryError = nil
                    }
                    .buttonStyle(.borderless)
                    .toolboxFont(.callout)
                    .foregroundStyle(.secondary)
                    .disabled(isDefault)
                    .help(isDefault ? "Already using the default list" : "Restore the default app list")
                    .pointerCursor(!isDefault)
                }
            }

            if state.showsManualEntry {
                HStack(spacing: 8) {
                    TextField("Bundle ID (e.g. com.apple.Preview)", text: $state.manualText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Bundle ID")
                        .onSubmit(submitManualEntry)
                        .onChange(of: state.manualText) {
                            state.entryError = nil
                        }
                    let hasInput = !ToolboxBundleID.normalized(state.manualText).isEmpty
                    Button("Add", action: submitManualEntry)
                        .buttonStyle(.toolboxProminent)
                        .disabled(!hasInput)
                        .help(hasInput ? "Add this bundle ID" : "Enter a bundle ID first")
                        .pointerCursor(hasInput)
                }
            }

            if let entryError = state.entryError {
                Label(entryError, systemImage: "exclamationmark.circle.fill")
                    .toolboxFont(.caption)
                    .foregroundStyle(ToolboxTheme.readableAccentText(for: .toolboxWarning))
            }

            if bundleIDs.isEmpty {
                Text(emptyMessage)
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            } else {
                VStack(spacing: 6) {
                    ForEach(bundleIDs, id: \.self) { bundleID in
                        ToolboxAppListRow(bundleID: bundleID) {
                            ToolboxBundleID.remove(bundleID, from: &bundleIDs)
                        }
                    }
                }
            }
        }
    }

    private func presentPicker() {
        installedApps.loadIfNeeded()
        guard let view = anchor.view else { return }
        // Apps the page would refuse (e.g. protected apps) are left out of the menu,
        // so a pick never ends in an error. Typed or Finder-chosen IDs still get the reason.
        let offerable = Self.offerable(reject: reject)
        let menu = ToolboxAppPickerMenu.makeMenu(
            runningApps: ToolboxAppCandidate.runningRegularApps().filter(offerable),
            installedApps: installedApps.apps.filter(offerable),
            disabledBundleIDs: bundleIDs,
            onPick: { app in add(app.bundleIdentifier, validateFormat: false) },
            onChooseInFinder: {
                if let app = ToolboxAppPickerMenu.chooseApplicationInFinder() {
                    add(app.bundleIdentifier, validateFormat: false)
                }
            },
            onEnterBundleID: {
                withAnimation(.easeInOut(duration: 0.16)) {
                    state.showsManualEntry = true
                }
            }
        )
        ToolboxAppPickerMenu.present(menu, in: view)
    }

    /// Whether the picker menu should offer an app, given the page's `reject` rule.
    static func offerable(reject: ((String) -> String?)?) -> (ToolboxAppCandidate) -> Bool {
        { app in reject?(ToolboxBundleID.normalized(app.bundleIdentifier)) == nil }
    }

    private func submitManualEntry() {
        if add(state.manualText, validateFormat: true) {
            state.manualText = ""
        }
    }

    @discardableResult
    private func add(_ raw: String, validateFormat: Bool) -> Bool {
        var list = bundleIDs
        let result = ToolboxBundleID.add(raw, to: &list, validateFormat: validateFormat, reject: reject)
        state.entryError = result.errorMessage
        if case .added = result {
            bundleIDs = list
            return true
        }
        return false
    }
}

/// One app in a `ToolboxAppListEditor`: icon, name, bundle ID, remove button.
struct ToolboxAppListRow: View {
    let bundleID: String
    let onRemove: () -> Void

    var body: some View {
        let app = ToolboxAppCandidate.installed(bundleIdentifier: bundleID)
        let name = app?.name ?? bundleID

        HStack(spacing: 10) {
            if let url = app?.appURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 24, height: 24)
            } else {
                Image(systemName: "app.dashed")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .toolboxFont(.callout.weight(.medium))
                    .lineLimit(1)
                if app != nil {
                    Text(bundleID)
                        .toolboxFont(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .toolboxFont(.body)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(name)")
            .help("Remove \(name)")
            .pointerCursor()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
