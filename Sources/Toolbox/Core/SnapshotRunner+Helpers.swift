import AppKit
import SwiftUI

/// Shared rendering helpers for the per-feature `SnapshotRunner+<Feature>.swift` files.
@MainActor
extension SnapshotRunner {
    /// Apple's tiling defaults on macOS 15+ (every option on), for the tiling tip snapshots.
    static let snapshotTilingAllOn = SnapGeometry.evaluateSequoiaTilingConflict(
        windowManagerDefaults: [:],
        macOSMajorVersion: 15
    )

    /// Scrolls the widest scroll view in `root` down by `offset` points, stopping at the bottom
    /// (to snapshot mid-page UI such as the floating Top button).
    static func scrollMainScrollView(in root: NSView, by offset: CGFloat) {
        func scrollViews(in view: NSView) -> [NSScrollView] {
            (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews(in:))
        }
        guard let scrollView = scrollViews(in: root).max(by: { $0.frame.width < $1.frame.width }) else { return }
        let clip = scrollView.contentView
        let maxOffset = max(0, (scrollView.documentView?.frame.height ?? 0) - clip.bounds.height)
        clip.scroll(to: NSPoint(x: 0, y: min(offset, maxOffset)))
        scrollView.reflectScrolledClipView(clip)
    }

    // MARK: - Settings page helpers (feature pages upgrade, S12)

    /// Standard first-screen size of a feature page in the main window.
    static let featurePageSnapshotSize = NSSize(width: 940, height: 820)

    /// Renders a feature page inside the main window (sidebar visible), first screen only.
    /// `file` is the PNG name without extension, e.g. `"module_dock"`.
    static func saveFeaturePageSnapshot(
        moduleID: String,
        file: String,
        outURL: URL,
        size: NSSize = featurePageSnapshotSize,
        prepare: ((NSView) -> Void)? = nil
    ) {
        let nav = NavigationState()
        nav.selection = .module(moduleID)
        nav.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: nav),
            size: size,
            to: outURL.appendingPathComponent("\(file).png"),
            prepare: prepare
        )
    }

    /// Renders a settings view on its own (no window chrome), the way the Clipboard and
    /// Window Snapper tab snapshots do: one image per tab, 940 points wide.
    /// Pass the view already opened on the tab to capture (e.g. `initialTab: .history`).
    static func saveSettingsTabSnapshot<V: View>(
        _ view: V,
        file: String,
        outURL: URL,
        height: CGFloat = 820,
        width: CGFloat = 940
    ) {
        saveViewSnapshot(
            ScrollView { view.padding(22) },
            size: NSSize(width: width, height: height),
            to: outURL.appendingPathComponent("\(file).png")
        )
    }

    /// Renders a settings view at its full content height, for single-column pages that
    /// are longer than one screen. The height is measured first, then clamped to
    /// `maxHeight` so a runaway layout can't allocate a huge bitmap.
    static func saveFullHeightSnapshot<V: View>(
        _ view: V,
        file: String,
        outURL: URL,
        width: CGFloat = 940,
        maxHeight: CGFloat = 4000
    ) {
        let height = measuredContentHeight(view, width: width, maxHeight: maxHeight)
        saveViewSnapshot(
            view.padding(22).frame(width: width, alignment: .top),
            size: NSSize(width: width, height: height),
            to: outURL.appendingPathComponent("\(file).png")
        )
    }

    /// Height `view` wants at `width` (including the 22-point page padding), clamped to
    /// 200...maxHeight.
    static func measuredContentHeight<V: View>(_ view: V, width: CGFloat, maxHeight: CGFloat = 4000) -> CGFloat {
        let probe = NSHostingView(rootView: view.padding(22).frame(width: width).toolboxDarkAppearance())
        probe.frame = NSRect(x: 0, y: 0, width: width, height: 200)
        probe.layoutSubtreeIfNeeded()
        let fitting = probe.fittingSize.height
        return min(max(200, ceil(fitting)), maxHeight)
    }

    static func saveViewSnapshot<V: View>(
        _ view: V,
        size: NSSize,
        to url: URL,
        prepare: ((NSView) -> Void)? = nil
    ) {
        let darkWrapped = ZStack {
            Color(red: 0.145, green: 0.149, blue: 0.165)
            view
        }
        .toolboxDarkAppearance()

        let hosting = NSHostingView(rootView: darkWrapped)
        hosting.appearance = NSAppearance(named: .darkAqua)
        hosting.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(calibratedRed: 0.145, green: 0.149, blue: 0.165, alpha: 1.0)
        window.contentView = hosting
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()

        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.10))
        hosting.layoutSubtreeIfNeeded()

        if let prepare {
            prepare(hosting)
            // Long enough for the floating Top button's spring (0.28s response) to settle
            // before the bitmap is captured.
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.60))
            hosting.layoutSubtreeIfNeeded()
        }

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            fputs("SnapshotRunner could not allocate bitmap rep for \(url.lastPathComponent)\n", stderr)
            window.close()
            return
        }
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
        }

        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
        window.close()
    }

    static func renderStatusBarPreview(to url: URL) {
        let size = NSSize(width: 520, height: 116)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width),
            pixelsHigh: Int(size.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = size

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

        NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.17, alpha: 1.0).setFill()
        NSRect(origin: .zero, size: size).fill()

        let specs: [(image: NSImage, label: String, alpha: CGFloat)] = [
            (MenuBarController.makeStatusBarIcon(isActive: true, style: .gearSpanner), "Gear Active", 1.0),
            (MenuBarController.makeStatusBarIcon(isActive: false, style: .gearSpanner), "Gear Paused", 0.55),
            (MenuBarController.makeStatusBarIcon(isActive: true, style: .spannerOnly), "Spanner Active", 1.0),
            (MenuBarController.makeStatusBarIcon(isActive: false, style: .spannerOnly), "Spanner Paused", 0.55)
        ]
        let centers: [CGFloat] = [64, 192, 320, 448]

        let attr: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor(white: 0.9, alpha: 1.0)
        ]
        for (index, spec) in specs.enumerated() {
            let center = centers[index]
            NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
                spec.image.draw(
                    in: NSRect(x: center - 20, y: 46, width: 40, height: 40),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: spec.alpha
                )
            }
            let label = NSAttributedString(string: spec.label, attributes: attr)
            let labelSize = label.size()
            label.draw(at: NSPoint(x: center - labelSize.width / 2, y: 20))
        }

        NSGraphicsContext.restoreGraphicsState()

        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
    }

    static func syntheticSnapshotThumbnail(
        size: NSSize,
        headerTitle: String,
        accent: NSColor,
        lines: [String]
    ) -> NSImage {
        let img = NSImage(size: size)
        img.lockFocus()
        defer { img.unlockFocus() }

        NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.16, alpha: 1.0).setFill()
        NSRect(origin: .zero, size: size).fill()

        let headerH: CGFloat = 28
        NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.22, alpha: 1.0).setFill()
        NSRect(x: 0, y: size.height - headerH, width: size.width, height: headerH).fill()

        accent.withAlphaComponent(0.24).setFill()
        NSRect(x: 0, y: size.height - headerH - 2, width: size.width, height: 2).fill()

        let dotColors: [NSColor] = [.systemRed, .systemYellow, .systemGreen]
        for (i, dot) in dotColors.enumerated() {
            dot.setFill()
            NSBezierPath(ovalIn: NSRect(x: 10 + CGFloat(i) * 14, y: size.height - 19, width: 9, height: 9)).fill()
        }

        let headerAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor(white: 0.90, alpha: 1.0)
        ]
        NSAttributedString(string: headerTitle, attributes: headerAttrs)
            .draw(at: NSPoint(x: 58, y: size.height - 21))

        let lineAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor(white: 0.78, alpha: 1.0)
        ]
        for (idx, line) in lines.enumerated() {
            let y = size.height - headerH - 28 - CGFloat(idx) * 20
            if y > 16 {
                NSAttributedString(string: line, attributes: lineAttrs)
                    .draw(at: NSPoint(x: 14, y: y))
            }
        }
        return img
    }

    static func syntheticQuickScreenshotSample() -> CGImage? {
        let width = 920
        let height = 540
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep, let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx

        NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.18, alpha: 1.0).setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()

        NSColor(calibratedRed: 0.17, green: 0.19, blue: 0.25, alpha: 1.0).setFill()
        NSRect(x: 44, y: 44, width: width - 88, height: height - 88).fill()

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 24, weight: .bold),
            .foregroundColor: NSColor.white
        ]
        ("Production Deploy Config" as NSString).draw(at: NSPoint(x: 80, y: 420), withAttributes: titleAttrs)

        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 18, weight: .medium),
            .foregroundColor: NSColor(white: 0.85, alpha: 1.0)
        ]
        ("ENDPOINT=https://api.acme.dev/v2" as NSString).draw(at: NSPoint(x: 365, y: 292), withAttributes: bodyAttrs)
        ("OPENAI_API_KEY=sk-proj-examplekey12349a2f" as NSString).draw(at: NSPoint(x: 84, y: 192), withAttributes: bodyAttrs)
        ("OWNER_EMAIL=alex@acme.dev" as NSString).draw(at: NSPoint(x: 84, y: 142), withAttributes: bodyAttrs)

        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }

    static func saveUpdateDialogSnapshot(to url: URL) {
        let controller = ToolboxUpdateWindowController()
        controller.populatePreviewAvailable(
            version: "1.6.10",
            currentVersion: "1.6.9",
            sizeBytes: 10_593_803,
            notes: """
            ### Added
            - **Shortcut Picker & Chord Switch** — every shortcut row now features a Basic / Advanced chord switch and visual keycap grid, with Hyper Key (`⌃ ⌥ ⌘`) defaults.

            ### Changed
            - **Window Snapper** — Workspace Profile Editor now uses a single primary **Save** button, and active profiles keep a dedicated **Restore** action.
            - **Keep Awake** — redesigned as an on-demand timer with live countdown and inactivity reset.

            ### Fixed
            - **Window Snapper** — connecting an external monitor reliably triggers auto-apply Workspace Profiles even after lock or sleep transitions.
            - **Port Killer** — floating popover closes automatically after stopping a port.
            """
        )
        guard let view = controller.window.contentView else { return }
        controller.window.layoutIfNeeded()
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            view.cacheDisplay(in: view.bounds, to: rep)
        }
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
    }
}
