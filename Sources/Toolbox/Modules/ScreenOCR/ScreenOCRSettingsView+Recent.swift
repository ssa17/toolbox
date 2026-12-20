import AppKit
import SwiftUI

// MARK: - Recent captures (session only)

extension ScreenOCRSettingsView {
    func recentSection(cfg: ScreenOCRConfig) -> some View {
        let captures = module.recentCaptures
        let visible = ScreenOCRSettingsSummary.visibleCaptures(captures, showAll: uiState.showAllRecent)
        let showAllTitle = ScreenOCRSettingsSummary.showAllTitle(count: captures.count, showAll: uiState.showAllRecent)

        return FeatureSection("Recent", subtitle: "This session only. Never saved to disk.") {
            if captures.isEmpty {
                recentEmptyState(cfg: cfg)
            } else {
                VStack(spacing: 8) {
                    ForEach(visible) { capture in
                        recentRow(capture)
                    }
                }

                HStack(spacing: 8) {
                    if let showAllTitle {
                        Button(showAllTitle) {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                uiState.showAllRecent.toggle()
                            }
                        }
                        .buttonStyle(.toolboxSecondary(tint: module.accentColor))
                        .controlSize(.small)
                        .focusEffectDisabled()
                        .pointerCursor()
                    }
                    Spacer(minLength: 8)
                    Button("Clear", role: .destructive) {
                        uiState.showAllRecent = false
                        uiState.expandedCaptureID = nil
                        module.clearRecentCaptures()
                    }
                    .buttonStyle(.toolboxSecondary)
                    .controlSize(.small)
                    .focusEffectDisabled()
                    .help("Remove this session's captures")
                    .pointerCursor()
                }
            }
        }
    }

    @ViewBuilder
    private func recentEmptyState(cfg: ScreenOCRConfig) -> some View {
        VStack(spacing: 6) {
            Text("No captures yet")
                .toolboxFont(.callout.weight(.medium))
                .foregroundStyle(.secondary)
            if ScreenOCRSettingsSummary.isShortcutActive(cfg) {
                HStack(spacing: 6) {
                    Text("Press")
                    ShortcutPill(text: cfg.shortcut.displayString)
                    Text("or use Capture Now.")
                }
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text("Use Capture Now above.")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func recentRow(_ capture: RecentOCRCapture) -> some View {
        let accentText = ToolboxTheme.readableAccentText(for: module.accentColor)
        let canExpand = capture.lineCount > 2 || capture.text.count > 110
        let isExpanded = uiState.expandedCaptureID == capture.id
        let isCopied = uiState.copiedCaptureID == capture.id

        let rowContent = HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(module.accentColor.opacity(0.14))
                    .frame(width: 30, height: 30)
                Image(systemName: capture.isQR ? "qrcode" : "text.viewfinder")
                    .toolboxFont(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accentText)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(capture.text)
                    .toolboxFont(.caption.monospaced())
                    .lineLimit(isExpanded ? nil : 2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: isExpanded)
                    .textSelection(.enabled)

                HStack(spacing: 6) {
                    Text(ScreenOCRSettingsSummary.captureKindLabel(capture))
                        .toolboxFont(.caption2.weight(.semibold))
                        .foregroundStyle(accentText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(module.accentColor.opacity(0.14), in: Capsule())
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(capture.createdAt.formatted(.relative(presentation: .named)))
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                    if canExpand {
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(isExpanded ? "Show less" : "Show more")
                            .toolboxFont(.caption2.weight(.medium))
                            .foregroundStyle(accentText)
                    }
                }
            }

            Spacer(minLength: 8)

            Button {
                module.copyRecent(capture)
                uiState.markCopied(capture.id)
            } label: {
                if isCopied {
                    Label("Copied", systemImage: "checkmark")
                } else {
                    Text("Copy")
                }
            }
            .buttonStyle(.toolboxSecondary(tint: module.accentColor))
            .controlSize(.small)
            .focusEffectDisabled()
            .help("Copy this capture again")
            .pointerCursor()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
        )

        return Group {
            if canExpand {
                rowContent
                    .contentShape(RoundedRectangle(cornerRadius: 8))
                    .menuRowHover(cornerRadius: 8)
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            uiState.expandedCaptureID = isExpanded ? nil : capture.id
                        }
                    }
                    .pointerCursor()
            } else {
                rowContent
            }
        }
    }
}
