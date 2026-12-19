import AppKit
import SwiftUI

@MainActor
private final class ScrollPreviewState: ObservableObject {
    @Published var offset: CGFloat = 0
    @Published var lastDevice: ScrollTarget?
    @Published var pulsingDevice: ScrollTarget?
    @Published var lastDirectionUp: Bool?
    @Published var eventCount: Int = 0
    @Published var isPadHovered = false
    /// Whether the "Test your mouse and trackpad" disclosure is open.
    @Published var showTestPad: Bool

    private var pulseClearTask: Task<Void, Never>?

    init(showTestPad: Bool = false) {
        self.showTestPad = showTestPad
    }

    func recordScroll(deltaY: CGFloat, isContinuous: Bool) {
        let step = isContinuous ? deltaY : deltaY * 14
        offset += step
        // Wrap offset cleanly over a 6-row period (6 * 32 = 192 pt) for endless preview scrolling.
        offset = offset.truncatingRemainder(dividingBy: 192)
        let device: ScrollTarget = isContinuous ? .trackpad : .mouse
        lastDevice = device
        pulsingDevice = device
        if abs(deltaY) > 0.001 {
            lastDirectionUp = deltaY < 0
        }
        eventCount += 1

        pulseClearTask?.cancel()
        pulseClearTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.pulsingDevice = nil
        }
    }

    func reset() {
        pulseClearTask?.cancel()
        pulseClearTask = nil
        offset = 0
        lastDevice = nil
        pulsingDevice = nil
        lastDirectionUp = nil
        eventCount = 0
    }
}

/// Scroll Direction settings: pick the device to flip, an optional on/off shortcut, and a
/// collapsed test pad that shows which device class macOS reports.
struct ScrollDirectionSettingsView: View {
    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject var module: ScrollDirectionModule
    @StateObject private var previewState: ScrollPreviewState

    private typealias Copy = ScrollDirectionSettingsSummary

    /// `showTestPad` opens the test pad disclosure (used by `SnapshotRunner`).
    init(module: ScrollDirectionModule, showTestPad: Bool = false) {
        self.module = module
        _previewState = StateObject(wrappedValue: ScrollPreviewState(showTestPad: showTestPad))
    }

    private var isEnabled: Bool {
        configManager.config.scrollDirection.enabled
    }

    private var target: ScrollTarget {
        configManager.config.scrollDirection.target
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            FeatureCardGridSection(Copy.deviceSectionTitle) {
                ToolboxAdaptiveCardGrid(wideColumns: 2, narrowColumns: 1, wideMinWidth: 440, spacing: 12) {
                    ForEach(ScrollTarget.allCases, id: \.self) { device in
                        deviceCard(device)
                    }
                }

                Text(Copy.caption(for: target))
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }

            FeatureSection(Copy.shortcutSectionTitle) {
                ToolboxShortcutRow(
                    moduleID: module.id,
                    title: Copy.shortcutTitle,
                    subtitle: Copy.shortcutSubtitle,
                    shortcut: configManager.config.scrollDirection.shortcut,
                    defaultShortcut: ShortcutSpec.none,
                    sourceID: "scroll_direction",
                    registrationKey: module.hotKeyName,
                    accentColor: module.accentColor,
                    showsHyperKeyTip: true
                ) { newShortcut in
                    configManager.config.scrollDirection.shortcut = newShortcut
                }
            }

            ToolboxDisclosureCard(
                title: Copy.testPadTitle,
                summary: Copy.testPadSummary,
                symbol: "hand.draw",
                accentColor: module.accentColor,
                isExpanded: $previewState.showTestPad
            ) {
                testPadContent
            }
        }
    }

    private func deviceCard(_ device: ScrollTarget) -> some View {
        SelectableOptionCard(
            title: Copy.cardTitle(for: device),
            subtitle: Copy.cardSubtitle(for: device),
            symbolName: Copy.cardSymbol(for: device),
            accentColor: module.accentColor,
            isSelected: target == device,
            isCompact: true,
            isPulsing: previewState.pulsingDevice == device
        ) {
            configManager.config.scrollDirection.target = device
        }
    }

    // MARK: - Test pad

    @ViewBuilder
    private var testPadContent: some View {
        interactiveScrollPad

        HStack(spacing: 10) {
            Text(Copy.testStatus(
                isEnabled: isEnabled,
                accessibilityGranted: permissions.isAccessibilityGranted,
                target: target,
                observed: module.lastObservedClass
            ))
            .toolboxFont(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            if let observed = module.lastObservedClass {
                StatusBadge(
                    text: observed.label,
                    color: observed == target ? .green : .secondary
                )
            }

            if isEnabled {
                Text("Flipped: \(module.eventsInverted)")
                    .toolboxFont(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.06), in: Capsule())
            }
        }
    }

    private var interactiveScrollPad: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                padStatusLabel
                Spacer(minLength: 8)
                resetPadButton
            }

            RoundedRectangle(cornerRadius: 9)
                .fill(Color.primary.opacity(0.04))
                .frame(height: 112)
                .overlay(alignment: .top) {
                    // Endless tiled preview rows driven directly by scroll events on the pad.
                    // Each row is 32 pt tall; starting at idx -6 places sample line 1 flush at top when offset == 0.
                    VStack(spacing: 0) {
                        ForEach(-6..<12, id: \.self) { idx in
                            let rowNumber = ((idx % 6) + 6) % 6 + 1
                            HStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(rowNumber % 2 == 0 ? Color.pink.opacity(0.55) : Color.accentColor.opacity(0.45))
                                    .frame(width: 4, height: 14)
                                Text("Sample line \(rowNumber)")
                                    .toolboxFont(.caption.monospaced())
                                    .foregroundStyle(.primary.opacity(0.82))
                                Spacer()
                                Text(rowNumber == 1 ? "Top of list" : (rowNumber == 6 ? "End of section" : "Scroll to test direction"))
                                    .toolboxFont(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .overlay(alignment: .bottom) {
                                Divider().opacity(0.4)
                            }
                        }
                    }
                    .offset(y: previewState.offset - 192)
                    .allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay {
                    // Swallows scroll events (never forwards them), so scrolling on the pad
                    // never scrolls the page.
                    ScrollWheelCaptureRepresentable { deltaY, isContinuous in
                        previewState.recordScroll(deltaY: deltaY, isContinuous: isContinuous)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(
                            previewState.isPadHovered ? module.accentColor.opacity(0.45) : Color.primary.opacity(0.11),
                            lineWidth: previewState.isPadHovered ? 1.25 : 1
                        )
                        .allowsHitTesting(false)
                )
                .onHover { previewState.isPadHovered = $0 }
                .accessibilityLabel("Scroll test pad")
        }
    }

    @ViewBuilder
    private var padStatusLabel: some View {
        if let last = previewState.lastDevice {
            let matchingTarget = isEnabled && module.isTapInstalled && last == target
            let movingUp = previewState.lastDirectionUp ?? true
            HStack(spacing: 4) {
                Text("\(Copy.detectedDevice(last)) ·")
                Image(systemName: movingUp ? "arrow.up" : "arrow.down")
                    .toolboxFont(.caption2.weight(.semibold))
                Text(Copy.direction(movingUp: movingUp))
            }
            .toolboxFont(.caption)
            .foregroundStyle(matchingTarget ? ToolboxTheme.readableAccentText(for: .pink) : .secondary)
            .lineLimit(1)
        } else {
            Text(Copy.padIdleHint)
                .toolboxFont(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// Always visible; disabled until the pad has seen a scroll (G8: show, don't hide).
    private var resetPadButton: some View {
        Button("Reset") {
            previewState.reset()
        }
        .buttonStyle(.toolboxSecondary)
        .controlSize(.small)
        .disabled(previewState.eventCount == 0)
        .help(previewState.eventCount == 0 ? "Scroll on the pad first" : "Clear the test pad")
        .pointerCursor(previewState.eventCount > 0)
    }
}

private struct ScrollWheelCaptureRepresentable: NSViewRepresentable {
    let onScroll: (CGFloat, Bool) -> Void

    func makeNSView(context: Context) -> ScrollWheelCaptureView {
        let view = ScrollWheelCaptureView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ nsView: ScrollWheelCaptureView, context: Context) {
        nsView.onScroll = onScroll
    }
}

private final class ScrollWheelCaptureView: NSView {
    var onScroll: ((CGFloat, Bool) -> Void)?

    override func scrollWheel(with event: NSEvent) {
        onScroll?(event.scrollingDeltaY, event.hasPreciseScrollingDeltas)
    }
}
