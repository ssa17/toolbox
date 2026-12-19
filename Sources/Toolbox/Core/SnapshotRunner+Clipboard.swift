import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Clipboard settings page, its tabs, and the dropdown popover.
    static func snapshotClipboard(outURL: URL) {
        let configManager = ConfigManager.shared
        let registry = ModuleRegistry.shared

        let navClipboard = NavigationState()
        navClipboard.selection = .module("clipboard")
        navClipboard.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navClipboard),
            size: NSSize(width: 940, height: 1320),
            to: outURL.appendingPathComponent("module_clipboard.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navClipboard),
            size: NSSize(width: 820, height: 1420),
            to: outURL.appendingPathComponent("module_clipboard_minwidth.png")
        )

        // Seed deterministic sample entries so the dropdown renders richly (the
        // snapshot run is routed into a temporary config dir, so this never touches
        // the user's real clipboard files).
        let clipboardModule = registry.clipboard
        clipboardModule.clearHistory(keepPinned: false)
        clipboardModule.recordText(#"func greet(_ name: String) -> String { return \(name)! }"#)
        clipboardModule.recordText("git commit -m \"feat: reorder pinned clipboard items\"")
        clipboardModule.recordText("SELECT id, email FROM users WHERE active = true;")
        clipboardModule.recordText("⌃ ⌥ ⌘ V - Toolbox clipboard hotkey")
        clipboardModule.togglePin(clipboardModule.entries[3]) // func
        clipboardModule.togglePin(clipboardModule.entries[3]) // git (lands on top)
        let swiftHelper = clipboardModule.entries[1]
        clipboardModule.renameEntry(swiftHelper, title: "Swift helper")
        if let imageContext = CGContext(
            data: nil,
            width: 640,
            height: 360,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            imageContext.setFillColor(CGColor(red: 0.08, green: 0.10, blue: 0.16, alpha: 1))
            imageContext.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
            imageContext.setFillColor(CGColor(red: 0.12, green: 0.65, blue: 0.67, alpha: 1))
            imageContext.fill(CGRect(x: 44, y: 48, width: 552, height: 42))
            imageContext.setFillColor(CGColor(red: 0.25, green: 0.40, blue: 0.85, alpha: 1))
            imageContext.fillEllipse(in: CGRect(x: 62, y: 142, width: 150, height: 150))
            imageContext.setFillColor(CGColor(red: 0.80, green: 0.84, blue: 0.92, alpha: 1))
            for index in 0..<3 {
                imageContext.fill(CGRect(x: 252, y: CGFloat(152 + index * 48), width: CGFloat(290 - index * 38), height: 18))
            }
            if let cgImage = imageContext.makeImage() {
                let imageStore = ClipboardImageStore(
                    directoryURL: ConfigManager.shared.configURL
                        .deletingLastPathComponent()
                        .appendingPathComponent("clipboard-images", isDirectory: true)
                )
                if let metadata = try? imageStore.saveImage(cgImage) {
                    clipboardModule.recordImage(metadata)
                }
            }
        }
        let clipboardUI = ClipboardPopoverUIState()
        clipboardUI.resetForOpen(entries: clipboardModule.entries)
        saveViewSnapshot(
            ClipboardPopoverView(
                module: clipboardModule,
                uiState: clipboardUI,
                onSelect: { _ in },
                onClose: {}
            )
            .background(Color(nsColor: .windowBackgroundColor)),
            size: NSSize(width: 440, height: 500),
            to: outURL.appendingPathComponent("popover_clipboard.png")
        )

        // Clipboard settings tabs (rendered after seeding so counts and disk usage show).
        let clipboardTabSnapshots: [(tab: ClipboardSettingsTab, fineTuning: Bool, height: CGFloat, name: String)] = [
            (.general, true, 1020, "module_clipboard_fine_tuning.png"),
            (.history, false, 820, "module_clipboard_history.png"),
            (.images, false, 620, "module_clipboard_images.png"),
            (.dropdown, false, 820, "module_clipboard_dropdown.png")
        ]
        for snapshot in clipboardTabSnapshots {
            saveViewSnapshot(
                ScrollView {
                    ClipboardSettingsView(
                        module: clipboardModule,
                        initialTab: snapshot.tab,
                        showFineTuning: snapshot.fineTuning
                    )
                    .padding(22)
                },
                size: NSSize(width: 940, height: snapshot.height),
                to: outURL.appendingPathComponent(snapshot.name)
            )
        }
        let prevCaptureImages = configManager.config.clipboard.captureImages
        configManager.config.clipboard.captureImages = false
        saveViewSnapshot(
            ScrollView {
                ClipboardSettingsView(module: clipboardModule, initialTab: .images)
                    .padding(22)
            },
            size: NSSize(width: 940, height: 700),
            to: outURL.appendingPathComponent("module_clipboard_images_off.png")
        )
        configManager.config.clipboard.captureImages = prevCaptureImages
    }
}
