import AppKit
import SwiftUI

/// Ports tab: favorite ports, then the live list of listening ports.
extension PortKillerSettingsView {
    @ViewBuilder
    var portsTab: some View {
        let cfg = configManager.config.portKiller

        VStack(alignment: .leading, spacing: 18) {
            favoritesSection(cfg: cfg)
            liveListSection(cfg: cfg)
        }
    }

    // MARK: - Favorites

    private func favoritesSection(cfg: PortKillerConfig) -> some View {
        let suggestions = PortKillerFavoritePorts.suggestions(favorites: cfg.favoritePorts)
        let canAdd = PortKillerFavoritePorts.canAdd(uiState.customPortText, favorites: cfg.favoritePorts)
        let error = PortKillerFavoritePorts.validationError(uiState.customPortText, favorites: cfg.favoritePorts)

        return FeatureSection("Favorites", subtitle: "Favorites sort to the top.") {
            if cfg.favoritePorts.isEmpty {
                Text("No favorites yet. Pick a common port or add your own.")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
            } else {
                PortKillerChipFlow(spacing: 6) {
                    ForEach(cfg.favoritePorts, id: \.self) { port in
                        favoriteChip(port)
                    }
                }
            }

            if !suggestions.isEmpty {
                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Common ports")
                        .toolboxFont(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    PortKillerChipFlow(spacing: 6) {
                        ForEach(suggestions, id: \.self) { port in
                            suggestionChip(port)
                        }
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    ToolboxTextField(
                        placeholder: "Port, like 9229",
                        text: $uiState.customPortText,
                        symbolName: "number",
                        accentColor: module.accentColor
                    )
                    .frame(width: 200)
                    .onSubmit {
                        addCustomPort()
                    }

                    Button {
                        addCustomPort()
                    } label: {
                        Label("Add Port", systemImage: "plus")
                    }
                    .buttonStyle(.toolboxSecondary(tint: module.accentColor))
                    .controlSize(.regular)
                    .disabled(!canAdd)
                    .focusEffectDisabled()
                    .help(canAdd ? "Add this port to your favorites" : "Type a port number first")
                    .pointerCursor(canAdd)

                    Spacer(minLength: 0)
                }

                if let error {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .toolboxFont(.caption)
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: .red))
                }
            }
        }
    }

    private func favoriteChip(_ port: Int) -> some View {
        let readableAccent = ToolboxTheme.readableAccentText(for: module.accentColor)

        return HStack(spacing: 4) {
            Image(systemName: "star.fill")
                .toolboxFont(.system(size: 9, weight: .semibold))
            Text(String(port))
                .toolboxFont(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.primary)
            Button {
                module.toggleFavoritePort(port)
            } label: {
                Image(systemName: "xmark")
                    .toolboxFont(.system(size: 9, weight: .bold))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Remove \(port) from favorites")
            .accessibilityLabel("Remove port \(port) from favorites")
            .pointerCursor()
        }
        .foregroundStyle(readableAccent)
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .frame(minHeight: 26)
        .background(module.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(module.accentColor.opacity(0.32), lineWidth: 0.75)
        )
        .fixedSize()
    }

    private func suggestionChip(_ port: Int) -> some View {
        Button {
            module.toggleFavoritePort(port)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                    .toolboxFont(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                Text(String(port))
                    .toolboxFont(.caption.monospacedDigit().weight(.medium))
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 26)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .menuRowHover(cornerRadius: 7)
            .fixedSize()
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help("Add \(port) to favorites")
        .accessibilityLabel("Add port \(port) to favorites")
        .pointerCursor()
    }

    private func addCustomPort() {
        let favorites = configManager.config.portKiller.favoritePorts
        guard PortKillerFavoritePorts.canAdd(uiState.customPortText, favorites: favorites),
              let port = PortKillerFavoritePorts.parse(uiState.customPortText) else { return }
        configManager.config.portKiller.favoritePorts = PortKillerFavoritePorts.adding(port, to: favorites)
        uiState.customPortText = ""
    }

    // MARK: - Listening now

    private func liveListSection(cfg: PortKillerConfig) -> some View {
        let items = module.filteredPorts(query: uiState.searchQuery, filterMode: uiState.filterMode)
        let hasActiveFilters = !uiState.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || uiState.filterMode != .all

        return FeatureSection("Listening now", subtitle: PortKillerSettingsSummary.liveListSubtitle(cfg)) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    searchField
                    refreshButton
                }

                HStack(spacing: 8) {
                    ToolboxSegmentedControl(
                        options: Array(PortFilterMode.allCases),
                        selection: $uiState.filterMode,
                        accentColor: module.accentColor,
                        label: { $0.rawValue }
                    )

                    Spacer(minLength: 8)

                    Text(PortKillerSettingsSummary.portCount(
                        visible: items.count,
                        total: module.ports.count,
                        isFiltered: hasActiveFilters
                    ))
                    .toolboxFont(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                }
            }

            Divider()

            if items.isEmpty {
                emptyListState(hasActiveFilters: hasActiveFilters)
            } else {
                VStack(spacing: 6) {
                    ForEach(items) { entry in
                        PortKillerSettingsPortRow(module: module, entry: entry)
                    }
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            ToolboxTextField(
                placeholder: "Filter by port, process, folder, or PID",
                text: $uiState.searchQuery,
                symbolName: "magnifyingglass",
                accentColor: module.accentColor
            )
            if !uiState.searchQuery.isEmpty {
                Button {
                    uiState.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .toolboxFont(.callout)
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("Clear filter")
                .accessibilityLabel("Clear filter")
                .pointerCursor()
            }
        }
    }

    private var refreshButton: some View {
        Button {
            module.refreshPorts()
        } label: {
            HStack(spacing: 5) {
                if module.isScanning {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
                Text("Refresh")
            }
        }
        .buttonStyle(.toolboxSecondary(tint: module.accentColor))
        .controlSize(.regular)
        .focusEffectDisabled()
        .help("Scan listening ports now")
        .pointerCursor()
        .fixedSize()
    }

    private func emptyListState(hasActiveFilters: Bool) -> some View {
        VStack(spacing: 8) {
            Image(systemName: module.isScanning ? "network" : "checkmark.circle")
                .toolboxFont(.title2)
                .foregroundStyle(.secondary)
            Text(module.isScanning ? "Scanning listening ports…" : "No matching listening ports")
                .toolboxFont(.callout.weight(.medium))
                .foregroundStyle(.secondary)
            if !module.isScanning && hasActiveFilters {
                Button("Clear Filters") {
                    uiState.searchQuery = ""
                    uiState.filterMode = .all
                }
                .buttonStyle(.toolboxSecondary(tint: module.accentColor))
                .controlSize(.small)
                .focusEffectDisabled()
                .pointerCursor()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

/// One listening port in the Ports tab: favorite star, process and port, details, and the
/// Stop / Force Kill buttons, with a context menu for copying and revealing.
struct PortKillerSettingsPortRow: View {
    @ObservedObject var module: PortKillerModule
    let entry: ListeningPort

    var body: some View {
        let isFavorite = module.isFavorite(entry.port)
        let isStuck = module.stuckPortKeys.contains(entry.id)
        let isKilling = module.killingPortKeys.contains(entry.id)
        let extraPorts = module.otherPorts(for: entry)
        let indigoText = ToolboxTheme.readableAccentText(for: .indigo)

        HStack(spacing: 10) {
            Button {
                module.toggleFavoritePort(entry.port)
            } label: {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .toolboxFont(.caption)
                    .foregroundStyle(isFavorite ? indigoText : Color.secondary.opacity(0.6))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .menuRowHover(cornerRadius: 6)
            .help(isFavorite ? "Remove \(entry.port) from favorites" : "Add \(entry.port) to favorites")
            .accessibilityLabel(isFavorite ? "Remove port \(entry.port) from favorites" : "Add port \(entry.port) to favorites")
            .pointerCursor()

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.processName)
                        .toolboxFont(.callout.weight(.semibold))
                        .lineLimit(1)

                    Text(":\(String(entry.port))")
                        .toolboxFont(.caption.monospaced().weight(.bold))
                        .foregroundStyle(indigoText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.indigo.opacity(0.14), in: Capsule())

                    if entry.requiresElevation {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.fill")
                                .toolboxFont(.system(size: 10))
                            Text(entry.ownerLabel ?? "admin")
                                .toolboxFont(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: .orange))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                        .help("Owned by another user. Stopping it asks for an administrator password.")
                    }
                }

                details(extraPorts: extraPorts)
            }

            Spacer(minLength: 8)

            actions(isStuck: isStuck, isKilling: isKilling)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
        )
        .contextMenu {
            contextMenuItems
        }
    }

    private func details(extraPorts: [Int]) -> some View {
        HStack(spacing: 6) {
            Text("PID \(String(entry.pid))")
                .toolboxFont(.caption.monospaced())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
            Text("·")
                .foregroundStyle(.tertiary)
            Text(entry.bindDisplay)
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
            if let folder = entry.cwdBasename {
                Text("·")
                    .foregroundStyle(.tertiary)
                Label(folder, systemImage: "folder")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(entry.workingDirectory ?? folder)
            }
            if !extraPorts.isEmpty {
                Text("·")
                    .foregroundStyle(.tertiary)
                Text("Also on \(extraPorts.map { ":\($0)" }.joined(separator: ", "))")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func actions(isStuck: Bool, isKilling: Bool) -> some View {
        if isKilling {
            ProgressView()
                .controlSize(.small)
                .frame(width: 64)
        } else if isStuck {
            Button("Force Kill") {
                module.killPort(entry, signal: .sigkill)
            }
            .buttonStyle(.toolboxProminent(.red))
            .controlSize(.small)
            .focusEffectDisabled()
            .help("Still running. Send SIGKILL to PID \(entry.pid).")
            .pointerCursor()
        } else {
            HStack(spacing: 6) {
                Button("Stop") {
                    module.killPort(entry, signal: .sigterm)
                }
                .buttonStyle(.toolboxSecondary)
                .controlSize(.small)
                .focusEffectDisabled()
                .help("Graceful stop (SIGTERM) on PID \(entry.pid)")
                .pointerCursor()

                Button("Force Kill") {
                    module.killPort(entry, signal: .sigkill)
                }
                .buttonStyle(.toolboxDestructive)
                .controlSize(.small)
                .focusEffectDisabled()
                .help("Force kill (SIGKILL) on PID \(entry.pid)")
                .pointerCursor()
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        Button("Stop (SIGTERM)") {
            module.killPort(entry, signal: .sigterm)
        }
        Button("Force Kill (SIGKILL)") {
            module.killPort(entry, signal: .sigkill)
        }
        Divider()
        Button("Copy Port (\(entry.port))") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(String(entry.port), forType: .string)
        }
        Button("Copy PID (\(entry.pid))") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(String(entry.pid), forType: .string)
        }
        if let cwd = entry.workingDirectory {
            Button("Reveal Working Folder in Finder") {
                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: cwd)
            }
        }
    }
}

/// Wrapping row of chips for the favorites editor (no shared flow layout exists yet).
struct PortKillerChipFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews: subviews, maxWidth: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews: subviews, maxWidth: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = current.indices.isEmpty ? size.width : size.width + spacing
            if !current.indices.isEmpty && current.width + extra > maxWidth {
                rows.append(current)
                current = Row()
            }
            current.width += current.indices.isEmpty ? size.width : size.width + spacing
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty {
            rows.append(current)
        }
        return rows
    }
}
