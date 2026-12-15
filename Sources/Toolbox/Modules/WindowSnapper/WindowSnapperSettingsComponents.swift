import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Top Edge Strip Editable Tile

struct TopEdgeStripEditableTile: View {
    let slotTitle: String
    let preset: DisplayPresetKind?
    let isSelected: Bool
    let accentColor: Color
    let readableAccent: Color
    let onSelect: () -> Void
    let onClear: () -> Void

    @StateObject private var hoverState = TemplateCardHoverState()

    var body: some View {
        let isHovered = hoverState.isHovered

        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Button(action: onSelect) {
                    ZStack {
                        if let preset {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? accentColor.opacity(0.24) : Color.white.opacity(isHovered ? 0.12 : 0.06))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(
                                            isSelected ? readableAccent : Color.white.opacity(isHovered ? 0.36 : 0.18),
                                            lineWidth: isSelected ? 2.0 : 0.75
                                        )
                                )
                                .shadow(color: isSelected ? accentColor.opacity(0.40) : .clear, radius: 6)

                            TemplateMiniThumbnailView(
                                preset: preset,
                                cellFill: isSelected ? accentColor.opacity(0.58) : Color.white.opacity(0.32),
                                cellStroke: isSelected ? Color.white.opacity(0.80) : Color.white.opacity(0.38),
                                padding: 5,
                                cellGap: 1.25
                            )
                        } else {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? accentColor.opacity(0.12) : Color.white.opacity(isHovered ? 0.08 : 0.03))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(
                                            isSelected ? readableAccent : Color.white.opacity(isHovered ? 0.38 : 0.22),
                                            style: StrokeStyle(lineWidth: isSelected ? 1.75 : 1.0, dash: [3.5, 2.5])
                                        )
                                )
                            Image(systemName: "plus")
                                .toolboxFont(.system(size: 12, weight: .semibold))
                                .foregroundStyle(isSelected ? readableAccent : Color.white.opacity(0.55))
                        }
                    }
                    .frame(width: 68, height: 42)
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(ToolboxPressFeedbackButtonStyle(pressScale: 0.96, pressOpacity: 0.90))
                .focusEffectDisabled()
                .help(preset.map { "\(slotTitle): \($0.label) · Click to select" } ?? "\(slotTitle): Empty (Hidden) · Click to assign")
                .pointerCursor()

                if preset != nil && (isSelected || isHovered) {
                    Button(action: onClear) {
                        Image(systemName: "xmark")
                            .toolboxFont(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .frame(width: 16, height: 16)
                            .background(Color(nsColor: NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.20, alpha: 0.96)), in: Circle())
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75))
                            .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                    .help("Hide \(slotTitle)")
                    .offset(x: 4, y: -4)
                    .pointerCursor()
                }
            }
            .onHover { hoverState.isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isSelected)
            .animation(.easeOut(duration: 0.12), value: isHovered)

            Text(slotTitle)
                .toolboxFont(.system(size: 10, weight: isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? readableAccent : Color.white.opacity(0.62))
                .lineLimit(1)
        }
    }
}

// MARK: - Interactive Profile Template Square & App Picker Menu

@MainActor
final class SquareMenuCallbackTarget: NSObject {
    let handler: () -> Void

    init(handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func invoke(_ sender: Any?) {
        handler()
    }
}

@MainActor
final class SquareMenuAnchorHolder: ObservableObject {
    @Published var isHovered = false
    @Published var isDropTargeted = false
    weak var anchorView: NSView?
    var activeTargets: [SquareMenuCallbackTarget] = []
}

struct SquareMenuAnchorNSViewRepresentable: NSViewRepresentable {
    let onViewReady: @MainActor (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        Task { @MainActor in
            onViewReady(view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        Task { @MainActor in
            onViewReady(nsView)
        }
    }
}

struct InteractiveTemplateSquareButton: View {
    let zone: ResolvedZone
    let rule: ProfileAppRule?
    let compact: Bool
    let accentColor: Color
    let width: CGFloat
    let height: CGFloat
    let runningApps: [NSRunningApplication]
    let installedApps: [InstalledAppCandidate]
    let onAssignApp: (String, String) -> Void
    let onPickFromFinder: () -> Void
    let onClear: () -> Void
    let onDropZoneSwap: (String) -> Void

    @StateObject private var state = SquareMenuAnchorHolder()

    var body: some View {
        let readableAccent = ToolboxTheme.readableAccentText(for: accentColor)
        let radius: CGFloat = 8
        let isHovered = state.isHovered
        let isDropTargeted = state.isDropTargeted
        let isShortSquare = compact || height < 140

        ZStack(alignment: .topTrailing) {
            Button {
                presentAppPickerMenu()
            } label: {
                ZStack(alignment: .topLeading) {
                    if let rule {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(accentColor.opacity(isDropTargeted ? 0.38 : (isHovered ? 0.30 : 0.22)))
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(
                                readableAccent.opacity(isDropTargeted ? 1.0 : (isHovered ? 1.0 : 0.88)),
                                lineWidth: isDropTargeted ? 2.2 : 1.5
                            )

                        HStack(spacing: 4) {
                            Text("\(zone.badgeNumber)")
                                .toolboxFont(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(width: 16, height: 16)
                                .background(accentColor.opacity(0.92), in: Circle())
                            Text(zone.name)
                                .toolboxFont(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.84))
                                .lineLimit(1)
                        }
                        .padding(.top, 7)
                        .padding(.leading, 8)
                        .padding(.trailing, 28)

                        VStack(spacing: isShortSquare ? 3 : 5) {
                            WindowSnapperAppIconView(bundleIdentifier: rule.bundleIdentifier, size: isShortSquare ? 28 : 36)
                            Text(rule.appName)
                                .toolboxFont(.system(size: compact ? 11.5 : 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            if !isShortSquare {
                                Text("Click to change")
                                    .toolboxFont(.system(size: 10))
                                    .foregroundStyle(Color.white.opacity(0.62))
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, isShortSquare ? 20 : 14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(isDropTargeted ? accentColor.opacity(0.18) : Color.white.opacity(isHovered ? 0.08 : 0.04))
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(
                                isDropTargeted ? readableAccent.opacity(0.95) : Color.white.opacity(isHovered ? 0.48 : 0.24),
                                style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1.25, dash: isDropTargeted ? [] : [5, 4])
                            )

                        HStack(spacing: 4) {
                            Text("\(zone.badgeNumber)")
                                .toolboxFont(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.white.opacity(0.75))
                                .frame(width: 16, height: 16)
                                .background(Color.white.opacity(0.14), in: Circle())
                            Text(zone.name)
                                .toolboxFont(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.65))
                                .lineLimit(1)
                        }
                        .padding(.top, 7)
                        .padding(.leading, 8)

                        VStack(spacing: isShortSquare ? 4 : 6) {
                            Image(systemName: "plus.circle.fill")
                                .toolboxFont(.system(size: isShortSquare ? 18 : 22, weight: .medium))
                                .foregroundStyle(readableAccent.opacity(0.95))
                            Text("Choose App…")
                                .toolboxFont(.system(size: isShortSquare ? 11 : 12, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.86))
                                .lineLimit(1)
                        }
                        .padding(.top, isShortSquare ? 18 : 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: width, height: height)
                .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
            .buttonStyle(ToolboxPressFeedbackButtonStyle(pressScale: 0.99, pressOpacity: 0.94))
            .focusEffectDisabled()
            .onHover { state.isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .background(SquareMenuAnchorNSViewRepresentable { state.anchorView = $0 })
            .pointerCursor()

            if rule != nil {
                Button {
                    onClear()
                } label: {
                    Image(systemName: "xmark")
                        .toolboxFont(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.84))
                        .frame(width: 20, height: 20)
                        .background(Color.black.opacity(0.42), in: Circle())
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .help("Clear app from \(zone.name)")
                .padding(7)
                .pointerCursor()
            }
        }
        .frame(width: width, height: height)
        .scaleEffect(isDropTargeted ? 1.015 : 1.0)
        .animation(.easeOut(duration: 0.14), value: isDropTargeted)
        .onDrag {
            if rule != nil {
                return NSItemProvider(object: "toolbox-zone::\(zone.id)" as NSString)
            }
            return NSItemProvider()
        }
        .onDrop(of: [.plainText, .text], isTargeted: $state.isDropTargeted) { providers in
            guard let provider = providers.first(where: {
                $0.canLoadObject(ofClass: NSString.self)
            }) else {
                return false
            }
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let payload = object as? String else { return }
                DispatchQueue.main.async {
                    if payload.hasPrefix("toolbox-app::") {
                        let parts = payload.components(separatedBy: "::")
                        if parts.count >= 3 {
                            let bid = parts[1]
                            let name = parts.dropFirst(2).joined(separator: "::")
                            onAssignApp(bid, name)
                        }
                    } else if payload.hasPrefix("toolbox-zone::") {
                        let sourceZoneID = String(payload.dropFirst("toolbox-zone::".count))
                        onDropZoneSwap(sourceZoneID)
                    }
                }
            }
            return true
        }
    }

    func presentAppPickerMenu() {
        let menu = NSMenu(title: "Choose App")
        menu.appearance = ToolboxTheme.darkAppearance
        state.activeTargets.removeAll()

        let runningIDs = Set(runningApps.compactMap { $0.bundleIdentifier?.lowercased() })
        let otherInstalled = installedApps.filter { !runningIDs.contains($0.bundleIdentifier.lowercased()) }

        func addAppItem(title: String, bundleID: String, appURL: URL?) {
            let target = SquareMenuCallbackTarget {
                onAssignApp(bundleID, title)
            }
            state.activeTargets.append(target)
            let item = NSMenuItem(
                title: title,
                action: #selector(SquareMenuCallbackTarget.invoke(_:)),
                keyEquivalent: ""
            )
            item.target = target
            if let appURL {
                let icon = NSWorkspace.shared.icon(forFile: appURL.path)
                icon.size = NSSize(width: 18, height: 18)
                item.image = icon
            }
            if rule?.bundleIdentifier.caseInsensitiveCompare(bundleID) == .orderedSame {
                item.state = .on
            }
            menu.addItem(item)
        }

        if !runningApps.isEmpty {
            let header = NSMenuItem(title: "Running Apps", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for app in runningApps {
                if let bid = app.bundleIdentifier {
                    addAppItem(title: app.localizedName ?? bid, bundleID: bid, appURL: app.bundleURL)
                }
            }
        }

        if !otherInstalled.isEmpty {
            if !runningApps.isEmpty {
                menu.addItem(.separator())
            }
            let header = NSMenuItem(title: "Installed Apps", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for candidate in otherInstalled {
                addAppItem(title: candidate.name, bundleID: candidate.bundleIdentifier, appURL: candidate.appURL)
            }
        }

        menu.addItem(.separator())

        let finderTarget = SquareMenuCallbackTarget { onPickFromFinder() }
        state.activeTargets.append(finderTarget)
        let finderItem = NSMenuItem(
            title: "Choose Application in Finder…",
            action: #selector(SquareMenuCallbackTarget.invoke(_:)),
            keyEquivalent: ""
        )
        finderItem.target = finderTarget
        menu.addItem(finderItem)

        if rule != nil {
            menu.addItem(.separator())
            let clearTarget = SquareMenuCallbackTarget { onClear() }
            state.activeTargets.append(clearTarget)
            let clearItem = NSMenuItem(
                title: "Clear Square",
                action: #selector(SquareMenuCallbackTarget.invoke(_:)),
                keyEquivalent: ""
            )
            clearItem.target = clearTarget
            menu.addItem(clearItem)
        }

        if let view = state.anchorView {
            let clickInView: NSPoint = {
                if let win = view.window {
                    let ptInWindow = win.convertPoint(fromScreen: NSEvent.mouseLocation)
                    let local = view.convert(ptInWindow, from: nil)
                    if view.bounds.contains(local) {
                        return local
                    }
                }
                return NSPoint(x: view.bounds.midX, y: view.bounds.midY)
            }()
            menu.popUp(positioning: nil, at: clickInView, in: view)
        }
    }
}

struct WindowSnapperAppIconView: View {
    let bundleIdentifier: String
    let size: CGFloat

    var body: some View {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: size * 0.65))
                .frame(width: size, height: size)
                .foregroundStyle(.secondary)
        }
    }
}

struct WindowAnimationPreviewStrip: View {
    let speed: WindowAnimationSpeed
    let tintColor: OverlayTintColor
    let accentColor: Color
    @ObservedObject var previewState: WindowAnimationPreviewState
    let onPlay: () -> Void

    var body: some View {
        let strokeColor = tintColor.readableStrokeColor

        let canvas = miniDesktopCanvas(strokeColor: strokeColor)
        let details = VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(speed.isAnimated ? "\(speed.label) · \(String(format: "%.2f", speed.snapDuration))s glide" : "Off · Snaps instantly")
                    .toolboxFont(.caption.weight(.semibold))
                    .foregroundStyle(.primary)

                StatusBadge(text: previewState.currentPoseLabel, color: accentColor)
            }

            Button(action: onPlay) {
                Label("Play", systemImage: "play.fill")
            }
            .buttonStyle(.toolboxSecondary(tint: accentColor))
            .controlSize(.small)
            .pointerCursor()
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                canvas
                details
            }

            VStack(alignment: .leading, spacing: 10) {
                canvas
                details
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    func miniDesktopCanvas(strokeColor: Color) -> some View {
        let winRect: CGRect = {
            switch previewState.pose {
            case 1:
                return CGRect(x: 5, y: 12, width: 94, height: 61)
            case 2:
                return CGRect(x: 105, y: 12, width: 94, height: 61)
            default:
                return CGRect(x: 56, y: 20, width: 92, height: 44)
            }
        }()

        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.14, alpha: 1.0)))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                )

            // Tiny simulated menu bar
            HStack(spacing: 4) {
                Circle().fill(Color.white.opacity(0.35)).frame(width: 4, height: 4)
                RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.22)).frame(width: 16, height: 3)
                Spacer()
                RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.22)).frame(width: 20, height: 3)
            }
            .padding(.horizontal, 6)
            .frame(height: 8)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            // Left / Right snap target guides
            ForEach([(1, CGFloat(5)), (2, CGFloat(105))], id: \.0) { poseIdx, xPos in
                let isTarget = (previewState.pose == poseIdx)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(
                        isTarget ? strokeColor.opacity(0.55) : Color.white.opacity(0.14),
                        style: StrokeStyle(lineWidth: 0.75, dash: [3, 2])
                    )
                    .frame(width: 94, height: 61)
                    .offset(x: xPos, y: 12)
            }

            // Animated mini window card
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 2.5) {
                    Circle().fill(Color.red.opacity(0.85)).frame(width: 3.5, height: 3.5)
                    Circle().fill(Color.yellow.opacity(0.85)).frame(width: 3.5, height: 3.5)
                    Circle().fill(Color.green.opacity(0.85)).frame(width: 3.5, height: 3.5)
                    Spacer()
                }
                .padding(.horizontal, 5)
                .frame(height: 10)
                .background(Color.white.opacity(0.07))

                Spacer(minLength: 0)
            }
            .frame(width: winRect.width, height: winRect.height)
            .background(Color(nsColor: NSColor(calibratedRed: 0.17, green: 0.20, blue: 0.29, alpha: 1.0)))
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(strokeColor.opacity(0.88), lineWidth: 1.25)
            )
            .shadow(color: accentColor.opacity(0.28), radius: 5, y: 2)
            .offset(x: winRect.minX, y: winRect.minY)
        }
        .frame(width: 204, height: 78)
        .clipped()
    }
}

struct ProfileVariantSelectionCard: View {
    let displayCount: Int
    let isEnabled: Bool
    let isSelected: Bool
    let isCurrentSetup: Bool
    let canRemove: Bool
    let appCount: Int
    let mainPresetLabel: String
    let accentColor: Color
    let onSelect: () -> Void
    let onRemove: () -> Void

    @StateObject private var hoverState = TemplateCardHoverState()
    @StateObject private var removeHover = TemplateCardHoverState()

    var body: some View {
        let readableAccent = ToolboxTheme.readableAccentText(for: accentColor)
        let title = displayCount == 1 ? "1 Display" : "\(displayCount) Displays"
        let isHovered = hoverState.isHovered
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        if isEnabled {
            // The card is a real button (keyboard and VoiceOver can select it). The remove
            // button can't nest inside it, so the header keeps an empty slot and the real
            // remove button is drawn over that slot.
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: displayCount == 1 ? "display" : "display.2")
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(isSelected ? readableAccent : .secondary)
                        Text(title)
                            .toolboxFont(.callout.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if isCurrentSetup {
                            StatusBadge(text: "Current", color: .green)
                        }
                        if canRemove {
                            Color.clear
                                .frame(width: 18, height: 18)
                                .background(
                                    GeometryReader { proxy in
                                        Color.clear.preference(
                                            key: ProfileVariantRemoveSlotKey.self,
                                            value: proxy.frame(in: .named(Self.cardSpace))
                                        )
                                    }
                                )
                                .accessibilityHidden(true)
                        }
                    }

                    Text(appCount == 0 ? "\(mainPresetLabel) · No apps" : "\(mainPresetLabel) · \(appCount) app\(appCount == 1 ? "" : "s")")
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    isSelected
                        ? accentColor.opacity(isHovered ? 0.17 : 0.14)
                        : Color.primary.opacity(isHovered ? 0.06 : 0.03),
                    in: shape
                )
                .overlay(
                    shape.strokeBorder(
                        isSelected
                            ? readableAccent.opacity(0.85)
                            : Color.primary.opacity(isHovered ? 0.24 : 0.10),
                        lineWidth: isSelected ? 1.5 : 1
                    )
                )
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .coordinateSpace(.named(Self.cardSpace))
            .overlayPreferenceValue(ProfileVariantRemoveSlotKey.self) { slot in
                if canRemove, slot != .zero {
                    removeButton(title: title)
                        .position(x: slot.midX, y: slot.midY)
                }
            }
            .onHover { hoverState.isHovered = $0 }
            .animation(.easeOut(duration: 0.14), value: isSelected)
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .pointerCursor()
        } else {
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(readableAccent)
                        Text("Add \(title)")
                            .toolboxFont(.callout.weight(.medium))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 0)
                    }

                    Text("Configure layout for \(displayCount) screens")
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    Color.primary.opacity(isHovered ? 0.05 : 0.02),
                    in: shape
                )
                .overlay(
                    shape.strokeBorder(
                        isHovered ? readableAccent.opacity(0.45) : Color.primary.opacity(0.18),
                        style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                    )
                )
                .contentShape(shape)
            }
            .buttonStyle(ToolboxPressFeedbackButtonStyle(pressScale: 0.985, pressOpacity: 0.92))
            .focusEffectDisabled()
            .onHover { hoverState.isHovered = $0 }
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .pointerCursor()
        }
    }

    private static let cardSpace = "ProfileVariantSelectionCard"

    private func removeButton(title: String) -> some View {
        Button(action: onRemove) {
            Image(systemName: "xmark")
                .toolboxFont(.system(size: 8.5, weight: .bold))
                .foregroundStyle(
                    removeHover.isHovered
                        ? ToolboxTheme.readableAccentText(for: .red)
                        : Color.secondary
                )
                .frame(width: 18, height: 18)
                .background(
                    removeHover.isHovered ? Color.red.opacity(0.16) : Color.primary.opacity(0.08),
                    in: Circle()
                )
                .overlay(
                    Circle().strokeBorder(
                        removeHover.isHovered ? Color.red.opacity(0.36) : Color.primary.opacity(0.10),
                        lineWidth: 0.75
                    )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { removeHover.isHovered = $0 }
        .help("Remove \(title) view")
        .accessibilityLabel("Remove \(title) view")
        .pointerCursor()
    }
}

/// Where the display card's header leaves room for its remove button, in the card's space.
private struct ProfileVariantRemoveSlotKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

struct ProfileMonitorSelectorCard: View {
    let role: ProfileDisplayRole
    let preset: DisplayPresetKind
    let connectedDisplayName: String?
    let appCount: Int
    let isSelected: Bool
    let accentColor: Color
    let action: () -> Void

    @StateObject private var hoverState = TemplateCardHoverState()

    var body: some View {
        let readableAccent = ToolboxTheme.readableAccentText(for: accentColor)
        let isHovered = hoverState.isHovered

        Button(action: action) {
            HStack(spacing: 10) {
                TemplateMiniThumbnailView(
                    preset: preset,
                    cellFill: isSelected ? accentColor.opacity(0.48) : Color.white.opacity(isHovered ? 0.32 : 0.24),
                    cellStroke: isSelected ? readableAccent.opacity(0.95) : Color.white.opacity(isHovered ? 0.54 : 0.40),
                    padding: 5,
                    cellGap: 1.5
                )
                .frame(width: 48, height: 32)
                .background(
                    Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.14, alpha: 1.0)),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(role.label)
                            .toolboxFont(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        StatusBadge(
                            text: appCount == 0 ? "Empty" : "\(appCount) app\(appCount == 1 ? "" : "s")",
                            color: appCount > 0 ? accentColor : .secondary
                        )
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .toolboxFont(.system(size: 13, weight: .semibold))
                                .foregroundStyle(readableAccent)
                        }
                    }

                    Text(connectedDisplayName ?? "Not connected · Preview")
                        .toolboxFont(.caption2)
                        .foregroundStyle(connectedDisplayName != nil ? .secondary : .tertiary)
                        .lineLimit(1)
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected
                    ? accentColor.opacity(0.13)
                    : Color.primary.opacity(isHovered ? 0.055 : 0.03),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? readableAccent.opacity(0.85)
                            : Color.primary.opacity(isHovered ? 0.22 : 0.09),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hoverState.isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isSelected)
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .pointerCursor()
    }
}
