import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testClipboardCaptureDedupConcealedAndPinning() {
        let clipboard = ClipboardModule()
        clipboard.clearHistory(keepPinned: false)

        var cfg = ToolboxConfig()
        cfg.clipboard.maxItems = 3
        cfg.clipboard.deduplicate = true
        cfg.clipboard.ignoreConcealedTypes = true
        clipboard.reload(with: cfg)
        // Clear any item captured from the live system pasteboard during start()
        clipboard.clearHistory(keepPinned: false)

        clipboard.recordText(
            "super-secret-password",
            pasteboardTypes: [NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")]
        )
        expect(clipboard.entries.isEmpty, "Concealed pasteboard type should be ignored")

        clipboard.recordText("first")
        clipboard.recordText("second")
        clipboard.recordText("first")
        expect(clipboard.entries.map(\.text) == ["first", "second"], "Clipboard deduplication order mismatch")

        let second = clipboard.entries[1]
        clipboard.togglePin(second)
        clipboard.renameEntry(second, title: "My Snippet")
        clipboard.recordText("third")
        clipboard.recordText("fourth")

        expect(clipboard.entries.count == 3, "Clipboard history should respect maxItems=3")
        expect(clipboard.entries.contains(where: { $0.text == "second" && $0.isPinned && $0.customTitle == "My Snippet" }), "Pinned & renamed entry should survive trim")

        // Unpinned history persistence across restarts (with persistHistory toggle)
        let historyFileURL = ConfigManager.shared.configURL
            .deletingLastPathComponent()
            .appendingPathComponent("clipboard_history.json")
        expect(FileManager.default.fileExists(atPath: historyFileURL.path), "Unpinned clipboard history should be saved to clipboard_history.json when persistHistory is enabled")

        let restoredClipboard = ClipboardModule()
        restoredClipboard.reload(with: cfg)
        expect(
            restoredClipboard.entries.contains(where: { $0.text == "fourth" && !$0.isPinned }),
            "New ClipboardModule instance should restore unpinned history when persistHistory is true (got: \(restoredClipboard.entries.map(\.text)))"
        )
        restoredClipboard.stop()

        clipboard.clearHistory(keepPinned: true)
        expect(clipboard.entries.map(\.text) == ["second"], "clearHistory(keepPinned: true) should keep pinned items")
        expect(!FileManager.default.fileExists(atPath: historyFileURL.path), "clearHistory(keepPinned: true) should delete clipboard_history.json")

        clipboard.recordText("temporary")
        expect(FileManager.default.fileExists(atPath: historyFileURL.path), "Recording unpinned item should recreate clipboard_history.json")
        cfg.clipboard.persistHistory = false
        clipboard.reload(with: cfg)
        expect(!FileManager.default.fileExists(atPath: historyFileURL.path), "Disabling persistHistory must delete clipboard_history.json")

        clipboard.clearHistory(keepPinned: false)
        clipboard.stop()
    }
    static func testClipboardImageHistory() {
        func makeImage(width: Int = 320, height: Int = 200, color: CGColor) -> CGImage? {
            guard let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            context.setFillColor(color)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return context.makeImage()
        }

        let legacyEntryJSON = #"{"id":"6CFF2A75-66F2-42E7-9F60-9D49FC6B93E2","text":"legacy","copiedAt":0}"#
        if let decoded = try? JSONDecoder().decode(ClipboardEntry.self, from: Data(legacyEntryJSON.utf8)) {
            expect(decoded.kind == .text && decoded.image == nil, "Legacy ClipboardEntry should decode as text without image metadata")
        } else {
            failures.append("Failed to decode legacy ClipboardEntry JSON")
        }
        if let legacyConfig = try? JSONDecoder().decode(ClipboardConfig.self, from: Data("{}".utf8)) {
            expect(legacyConfig.captureImages && legacyConfig.maxImageItems == 15 && legacyConfig.maxImageSizeMB == 20, "Legacy ClipboardConfig image defaults mismatch")
        } else {
            failures.append("Failed to decode legacy ClipboardConfig JSON")
        }

        let fileURL = NSPasteboard.PasteboardType.fileURL
        let tiff = NSPasteboard.PasteboardType.tiff
        let png = NSPasteboard.PasteboardType.png
        expect(ClipboardModule.classifyPasteboard(types: [fileURL, tiff], text: nil) == .ignored, "Finder file icon TIFF should be ignored")
        expect(ClipboardModule.classifyPasteboard(types: [fileURL, tiff], text: "file name") == .text, "Finder guard should still preserve real text")
        expect(ClipboardModule.classifyPasteboard(types: [tiff], text: "rich text") == .text, "Text should take precedence over a rich-text TIFF preview")
        expect(ClipboardModule.classifyPasteboard(types: [png, tiff], text: nil) == .image(png), "PNG should take priority over TIFF")
        expect(ClipboardModule.classifyPasteboard(types: [tiff], text: "") == .image(tiff), "A TIFF-only pasteboard should capture an image")
        expect(ClipboardModule.classifyPasteboard(types: [png], text: nil, captureImages: false) == .ignored, "Disabled image capture should ignore PNG")
        expect(ClipboardModule.classifyPasteboard(types: [png, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")], text: nil) == .ignored, "Concealed images should be ignored")
        expect(!ClipboardModule.isImagePayloadAllowed(byteCount: 20 * 1024 * 1024 + 1, maxImageSizeMB: 20), "Raw image payload above maxImageSizeMB should be rejected")
        expect(ClipboardModule.isImagePayloadAllowed(byteCount: 20 * 1024 * 1024, maxImageSizeMB: 20), "Raw image payload at maxImageSizeMB should be accepted")

        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardImageStoreTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }
        let store = ClipboardImageStore(directoryURL: tempDirectory)
        guard let redImage = makeImage(color: CGColor(red: 0.8, green: 0.2, blue: 0.2, alpha: 1)),
              let first = try? store.saveImage(redImage),
              let duplicate = try? store.saveImage(redImage) else {
            failures.append("ClipboardImageStore failed to save synthetic CGImage")
            return
        }
        expect(first.pixelWidth == 320 && first.pixelHeight == 200, "ClipboardImageStore should preserve exact pixel dimensions")
        expect(first.sha256.count == 64 && first.sha256 == duplicate.sha256, "Normalized duplicate PNGs should have matching SHA-256 hashes")
        expect(FileManager.default.fileExists(atPath: store.fullImageURL(for: first).path), "ClipboardImageStore should create the full PNG")
        expect(FileManager.default.fileExists(atPath: store.thumbnailURL(for: first).path), "ClipboardImageStore should create the thumbnail PNG")
        if let thumbnail = store.thumbnail(for: first) {
            expect(max(thumbnail.size.width, thumbnail.size.height) <= 240, "Clipboard thumbnail should be at most 240 px")
        } else {
            failures.append("ClipboardImageStore failed to load its thumbnail")
        }
        if let attributes = try? FileManager.default.attributesOfItem(atPath: store.fullImageURL(for: first).path),
           let permissions = attributes[.posixPermissions] as? NSNumber {
            expect(permissions.intValue == 0o600, "Clipboard image files should be owner-only (0600)")
        } else {
            failures.append("Could not inspect clipboard image file permissions")
        }
        expect(store.diskUsage() > 0, "Clipboard image disk usage should include saved PNGs")

        let orphanURL = tempDirectory.appendingPathComponent("orphan.png")
        try? Data("orphan".utf8).write(to: orphanURL)
        store.sweepOrphanedFiles(referencedFilenames: [first.filename, first.thumbnailFilename])
        expect(FileManager.default.fileExists(atPath: store.fullImageURL(for: first).path), "Orphan sweep should keep referenced image files")
        expect(!FileManager.default.fileExists(atPath: store.fullImageURL(for: duplicate).path), "Orphan sweep should remove unreferenced image files")
        expect(!FileManager.default.fileExists(atPath: orphanURL.path), "Orphan sweep should remove unknown cache files")
        store.deleteImage(first)
        expect(!FileManager.default.fileExists(atPath: store.fullImageURL(for: first).path), "Deleting image metadata should remove its full PNG")
        expect(!FileManager.default.fileExists(atPath: store.thumbnailURL(for: first).path), "Deleting image metadata should remove its thumbnail")

        let clipboard = ClipboardModule()
        clipboard.clearHistory(keepPinned: false)
        var cfg = ToolboxConfig()
        cfg.clipboard.enabled = false
        cfg.clipboard.captureImages = false
        cfg.clipboard.maxItems = 10
        cfg.clipboard.maxImageItems = 1
        cfg.clipboard.deduplicate = true
        cfg.clipboard.persistHistory = true
        clipboard.reload(with: cfg)
        clipboard.clearHistory(keepPinned: false)

        let moduleStore = ClipboardImageStore(
            directoryURL: ConfigManager.shared.configURL
                .deletingLastPathComponent()
                .appendingPathComponent("clipboard-images", isDirectory: true)
        )
        guard let blueImage = makeImage(color: CGColor(red: 0.1, green: 0.3, blue: 0.9, alpha: 1)),
              let greenImage = makeImage(width: 640, height: 360, color: CGColor(red: 0.1, green: 0.7, blue: 0.3, alpha: 1)),
              let redMetadata = try? moduleStore.saveImage(redImage),
              let redDuplicate = try? moduleStore.saveImage(redImage),
              let blueMetadata = try? moduleStore.saveImage(blueImage),
              let greenMetadata = try? moduleStore.saveImage(greenImage) else {
            failures.append("Failed to prepare module-level clipboard image tests")
            clipboard.stop()
            return
        }

        clipboard.recordImage(redMetadata)
        clipboard.recordImage(redDuplicate)
        expect(clipboard.entries.count == 1 && clipboard.entries[0].kind == .image, "Image deduplication should leave one entry")
        expect(clipboard.entries[0].image?.filename == redMetadata.filename, "Deduplication should reuse the original image files")
        expect(!FileManager.default.fileExists(atPath: moduleStore.fullImageURL(for: redDuplicate).path), "Deduplication should delete the redundant new files")
        if let imageEntry = clipboard.entries.first {
            expect(imageEntry.matches(query: "320 × 200", filter: .images), "Image search should match pixel dimensions")
            expect(imageEntry.matches(query: "PNG", filter: .all), "Image search should match format labels")
            expect(!imageEntry.matches(query: "", filter: .text), "Text filter should exclude image entries")
        }

        clipboard.togglePin(clipboard.entries[0])
        clipboard.renameEntry(clipboard.entries[0], title: "Pinned screenshot")
        clipboard.recordImage(redDuplicate)
        expect(clipboard.entries.count == 1 && clipboard.entries[0].isPinned && clipboard.entries[0].customTitle == "Pinned screenshot", "Recopying an image should preserve pin, title, and order")

        clipboard.recordImage(blueMetadata)
        clipboard.recordImage(greenMetadata)
        expect(clipboard.entries.filter { $0.kind == .image && !$0.isPinned }.count == 1, "maxImageItems should limit unpinned images independently of pinned images")
        expect(clipboard.entries.contains { $0.image?.sha256 == redMetadata.sha256 && $0.isPinned }, "Pinned image should survive image-limit eviction")
        expect(!clipboard.entries.contains { $0.image?.sha256 == blueMetadata.sha256 }, "Older unpinned image should be evicted")
        expect(!FileManager.default.fileExists(atPath: moduleStore.fullImageURL(for: blueMetadata).path), "Evicting an unreferenced image should delete its PNG")
        expect(FileManager.default.fileExists(atPath: moduleStore.fullImageURL(for: redMetadata).path), "Eviction must not delete pinned image files")

        clipboard.clearImageCache(keepPinned: true)
        expect(clipboard.entries.count == 1 && clipboard.entries[0].isPinned, "Clearing unpinned image cache should preserve pinned images")
        clipboard.clearImageCache(keepPinned: false)
        expect(clipboard.entries.isEmpty, "Clearing all image cache should remove pinned image entries too")
        expect(!FileManager.default.fileExists(atPath: moduleStore.fullImageURL(for: redMetadata).path), "Clearing all image cache should delete pinned image files")

        guard let sharedMetadata = try? moduleStore.saveImage(blueImage) else {
            failures.append("Failed to prepare shared image deletion test")
            clipboard.stop()
            return
        }
        cfg.clipboard.deduplicate = false
        cfg.clipboard.maxImageItems = 5
        clipboard.reload(with: cfg)
        clipboard.recordImage(sharedMetadata)
        clipboard.recordImage(sharedMetadata)
        let sharedEntries = clipboard.entries.filter { $0.image?.filename == sharedMetadata.filename }
        expect(sharedEntries.count == 2, "Disabled deduplication should allow entries sharing image files")
        if let firstShared = sharedEntries.first {
            clipboard.deleteEntry(firstShared)
        }
        expect(FileManager.default.fileExists(atPath: moduleStore.fullImageURL(for: sharedMetadata).path), "Deleting one entry must preserve image files still referenced by another")
        clipboard.clearHistory(keepPinned: false)
        expect(!FileManager.default.fileExists(atPath: moduleStore.fullImageURL(for: sharedMetadata).path), "Deleting the final reference should remove image files")

        guard let temporaryMetadata = try? moduleStore.saveImage(greenImage) else {
            failures.append("Failed to prepare nonpersistent image test")
            clipboard.stop()
            return
        }
        clipboard.recordImage(temporaryMetadata)
        cfg.clipboard.persistHistory = false
        clipboard.reload(with: cfg)
        expect(!clipboard.entries.contains { $0.image?.sha256 == temporaryMetadata.sha256 }, "Disabling history persistence should purge unpinned image entries")
        expect(!FileManager.default.fileExists(atPath: moduleStore.fullImageURL(for: temporaryMetadata).path), "Disabling history persistence should purge unpinned image files")

        let orphanedCacheURL = ConfigManager.shared.configURL
            .deletingLastPathComponent()
            .appendingPathComponent("clipboard-images", isDirectory: true)
            .appendingPathComponent("orphaned-cache.png")
        try? Data("orphan".utf8).write(to: orphanedCacheURL)
        clipboard.clearImageCache(keepPinned: true)
        expect(!FileManager.default.fileExists(atPath: orphanedCacheURL.path), "Clear Image Cache should sweep orphans even with no image entries")

        clipboard.clearHistory(keepPinned: false)
        clipboard.stop()
    }
    static func testClipboardPanelDoesNotHideOnDeactivate() {
        let clipboard = ClipboardModule()
        let panel = clipboard.ensurePanel(width: 360, height: 400)
        expect(!panel.hidesOnDeactivate, "Clipboard NSPanel must have hidesOnDeactivate = false")
        expect(panel.acceptsMouseMovedEvents, "Clipboard NSPanel must have acceptsMouseMovedEvents = true for row hover")
        expect(panel.styleMask.contains(.nonactivatingPanel), "Clipboard NSPanel must be nonactivatingPanel")
        clipboard.showPopover()
        expect(clipboard.isPopoverVisible, "Clipboard showPopover() should make panel visible")
        clipboard.hidePopover()
        expect(!clipboard.isPopoverVisible, "Clipboard hidePopover() should hide panel")
    }
    static func testClipboardDeleteAndPopoverUIState() {
        let clipboard = ClipboardModule()
        var cfg = ToolboxConfig()
        cfg.clipboard.maxItems = 5
        clipboard.reload(with: cfg)
        clipboard.clearHistory(keepPinned: false)
        clipboard.recordText("first item")
        clipboard.recordText("second item")
        expect(clipboard.entries.count == 2, "Expected 2 recorded clipboard entries")
        let e1 = clipboard.entries[0]
        let e2 = clipboard.entries[1]

        let uiState = ClipboardPopoverUIState()
        uiState.resetForOpen(entries: clipboard.entries)
        expect(uiState.selectedEntryID == e1.id, "resetForOpen should select first entry")
        expect(uiState.pendingDeleteEntry == nil, "resetForOpen should clear pendingDeleteEntry")
        expect(!uiState.pendingClearAll, "resetForOpen should clear pendingClearAll")

        uiState.pendingDeleteEntry = e1
        uiState.pendingClearAll = true
        uiState.previewEntryID = e2.id
        uiState.hoveredEntryID = e1.id
        uiState.resetForOpen(entries: clipboard.entries)
        expect(uiState.pendingDeleteEntry == nil, "resetForOpen must reset pendingDeleteEntry")
        expect(!uiState.pendingClearAll, "resetForOpen must reset pendingClearAll")
        expect(uiState.previewEntryID == nil, "resetForOpen must reset previewEntryID")
        expect(uiState.hoveredEntryID == nil, "resetForOpen must clear hoveredEntryID")

        let refNow = Date(timeIntervalSince1970: 1_700_000_000)
        let pinnedSingle = ClipboardEntry(text: "a", copiedAt: refNow, isPinned: true)
        let pinnedFive = ClipboardEntry(text: "hello", copiedAt: refNow, isPinned: true)
        let pinnedMultiline = ClipboardEntry(text: "one\ntwo\n3rd", copiedAt: refNow, isPinned: true)
        expect(ClipboardPopoverView.formatRowMetadata(for: pinnedSingle, now: refNow) == "1 char", "Singular pinned metadata mismatch")
        expect(ClipboardPopoverView.formatRowMetadata(for: pinnedFive, now: refNow) == "5 chars", "Single-line pinned metadata must omit redundant Pinned label")
        expect(ClipboardPopoverView.formatRowMetadata(for: pinnedMultiline, now: refNow) == "3 lines · 11 chars", "Multiline pinned metadata mismatch")

        let recentNow = ClipboardEntry(text: "hi", copiedAt: refNow.addingTimeInterval(-10), isPinned: false)
        let recentMinutes = ClipboardEntry(text: "hi", copiedAt: refNow.addingTimeInterval(-5 * 60), isPinned: false)
        let recentHours = ClipboardEntry(text: "hi", copiedAt: refNow.addingTimeInterval(-2 * 3600), isPinned: false)
        let recentDays = ClipboardEntry(text: "line1\nline2", copiedAt: refNow.addingTimeInterval(-3 * 86400), isPinned: false)
        expect(ClipboardPopoverView.formatRowMetadata(for: recentNow, now: refNow) == "Just now · 2 chars", "Just now metadata mismatch")
        expect(ClipboardPopoverView.formatRowMetadata(for: recentMinutes, now: refNow) == "5m ago · 2 chars", "Minutes ago metadata mismatch")
        expect(ClipboardPopoverView.formatRowMetadata(for: recentHours, now: refNow) == "2h ago · 2 chars", "Hours ago metadata mismatch")
        expect(ClipboardPopoverView.formatRowMetadata(for: recentDays, now: refNow) == "3d ago · 2 lines · 11 chars", "Days ago multiline metadata mismatch")

        clipboard.deleteEntry(e1)
        expect(clipboard.entries.map(\.id) == [e2.id], "deleteEntry should remove target entry")
        clipboard.clearHistory(keepPinned: false)
        clipboard.stop()
    }

    static func testClipboardDeleteEntryNow() {
        let clipboard = ClipboardModule()
        var cfg = ToolboxConfig()
        cfg.clipboard.enabled = false // keep the suite off the live pasteboard / hotkey
        cfg.clipboard.maxItems = 10
        clipboard.reload(with: cfg)
        clipboard.clearHistory(keepPinned: false)
        clipboard.recordText("one")
        clipboard.recordText("two")
        clipboard.recordText("three")

        let before = clipboard.entries
        expect(before.count == 3, "Expected 3 recorded entries before delete")
        let target = before[1]
        let idx = before.firstIndex { $0.id == target.id }!
        let expectedNext: UUID? = idx + 1 < before.count ? before[idx + 1].id : (idx > 0 ? before[idx - 1].id : nil)

        clipboard.popoverState.selectedEntryID = target.id
        clipboard.popoverState.previewEntryID = target.id
        clipboard.popoverState.pendingDeleteEntry = target
        clipboard.deleteEntryNow(target, in: before)

        expect(!clipboard.entries.contains { $0.id == target.id }, "deleteEntryNow should remove the target entry")
        expect(clipboard.popoverState.selectedEntryID == expectedNext, "deleteEntryNow should move selection to the next neighbor")
        expect(clipboard.popoverState.previewEntryID == nil, "deleteEntryNow should clear the preview of the deleted entry")
        expect(clipboard.popoverState.pendingDeleteEntry == nil, "deleteEntryNow should clear pendingDeleteEntry")

        // Delete down to a single entry, then remove it so the selection clears to nil.
        while clipboard.entries.count > 1 {
            let remaining = clipboard.entries
            clipboard.popoverState.selectedEntryID = remaining[0].id
            clipboard.deleteEntryNow(remaining[0], in: remaining)
        }
        let last = clipboard.entries
        clipboard.popoverState.selectedEntryID = last[0].id
        clipboard.deleteEntryNow(last[0], in: last)
        expect(clipboard.entries.isEmpty, "deleteEntryNow should remove the final entry")
        expect(clipboard.popoverState.selectedEntryID == nil, "deleteEntryNow should clear selection when nothing remains")

        clipboard.clearHistory(keepPinned: false)
        clipboard.stop()
    }
    static func testClipboardPinnedReordering() {
        let clipboard = ClipboardModule()
        var cfg = ToolboxConfig()
        cfg.clipboard.enabled = false // keep the suite off the live pasteboard / hotkey
        cfg.clipboard.maxItems = 10
        cfg.clipboard.deduplicate = true
        cfg.clipboard.persistHistory = true
        clipboard.reload(with: cfg)
        clipboard.clearHistory(keepPinned: false)

        clipboard.recordText("alpha")
        clipboard.recordText("beta")
        clipboard.recordText("gamma")
        expect(clipboard.entries.map(\.text) == ["gamma", "beta", "alpha"], "Unpinned entries should stay newest-first")

        // Pin the oldest, then the middle one: the most recently pinned item goes on top.
        let alpha = clipboard.entries[2]
        let beta = clipboard.entries[1]
        clipboard.togglePin(alpha)
        clipboard.togglePin(beta)
        expect(clipboard.entries.map(\.text) == ["beta", "alpha", "gamma"], "Newly pinned item should land at the top of the pinned group")
        let pinnedIndexes = clipboard.entries.filter(\.isPinned).map(\.sortIndex)
        expect(pinnedIndexes == [0, 1], "Pinned sortIndex values should be dense in display order (got \(pinnedIndexes))")

        // Keyboard move: ⌘ ↓ moves the top pinned item down one slot (swap).
        clipboard.movePinnedEntry(clipboard.entries[0], by: 1)
        expect(clipboard.entries.map(\.text) == ["alpha", "beta", "gamma"], "movePinnedEntry(by: 1) should swap with the next pinned item (got \(clipboard.entries.map(\.text)))")

        // Drag moves use the entries' IDs (captured up front so each step targets
        // the same items, regardless of how the list reorders between steps).
        let topID = clipboard.entries[0].id
        let secondID = clipboard.entries[1].id

        // Dropping over the top half of a row keeps the item above it.
        // Alpha is already above beta, so this must be a no-op (idempotency).
        clipboard.movePinnedEntry(topID, relativeTo: secondID, insertAfter: false)
        expect(clipboard.entries.map(\.text) == ["alpha", "beta", "gamma"], "Drag into the top half of a row should be a no-op when the item is already above it (got \(clipboard.entries.map(\.text)))")

        // Dropping over the bottom half of a row places the item below it.
        clipboard.movePinnedEntry(topID, relativeTo: secondID, insertAfter: true)
        expect(clipboard.entries.map(\.text) == ["beta", "alpha", "gamma"], "Drag into the bottom half of a row should place the item below it (got \(clipboard.entries.map(\.text)))")

        // The same hover decision re-applied (drop-updated fires continuously) is a no-op.
        clipboard.movePinnedEntry(topID, relativeTo: secondID, insertAfter: true)
        expect(clipboard.entries.map(\.text) == ["beta", "alpha", "gamma"], "Repeated drag moves with the same decision should be idempotent (got \(clipboard.entries.map(\.text)))")

        // Re-copying a pinned item keeps its explicit pinned slot instead of jumping to the top.
        clipboard.recordText("alpha")
        expect(clipboard.entries.map(\.text) == ["beta", "alpha", "gamma"], "Re-copying a pinned item should keep its pinned position (got \(clipboard.entries.map(\.text)))")

        // Moving an unpinned item is a no-op (its order is chronological).
        let gamma = clipboard.entries.last
        clipboard.movePinnedEntry(gamma!, by: -1)
        expect(clipboard.entries.map(\.text) == ["beta", "alpha", "gamma"], "Moving an unpinned item should be a no-op")

        // 3+ pinned items: non-adjacent drag moves and filtered keyboard moves.
        clipboard.togglePin(gamma!) // lands on top: [gamma, beta, alpha]
        expect(clipboard.entries.map(\.text) == ["gamma", "beta", "alpha"], "Pinning third item should put it on top (got \(clipboard.entries.map(\.text)))")
        let idGamma = clipboard.entries[0].id
        let idBeta = clipboard.entries[1].id
        let idAlpha = clipboard.entries[2].id

        // Regression check for the broken `alreadyAfter` guard:
        // Dragging bottom (alpha) after top (gamma) must move alpha to slot 1 -> [gamma, alpha, beta].
        clipboard.movePinnedEntry(idAlpha, relativeTo: idGamma, insertAfter: true)
        expect(clipboard.entries.map(\.text) == ["gamma", "alpha", "beta"], "Dragging bottom item after top item should insert at slot 1 (got \(clipboard.entries.map(\.text)))")

        // Symmetric regression check:
        // Dragging top (gamma) before bottom (beta) must move gamma to slot 1 -> [alpha, gamma, beta].
        clipboard.movePinnedEntry(idGamma, relativeTo: idBeta, insertAfter: false)
        expect(clipboard.entries.map(\.text) == ["alpha", "gamma", "beta"], "Dragging top item before bottom item should insert at slot 1 (got \(clipboard.entries.map(\.text)))")

        // Already-adjacent moves remain no-ops.
        clipboard.movePinnedEntry(idAlpha, relativeTo: idGamma, insertAfter: false)
        expect(clipboard.entries.map(\.text) == ["alpha", "gamma", "beta"], "Adjacent before-move should be a no-op")
        clipboard.movePinnedEntry(idGamma, relativeTo: idAlpha, insertAfter: true)
        expect(clipboard.entries.map(\.text) == ["alpha", "gamma", "beta"], "Adjacent after-move should be a no-op")

        // Filtered ⌘ ↑ / ⌘ ↓ moves operate within the visible filtered subset.
        clipboard.recordText("delta")
        clipboard.togglePin(clipboard.entries.last!) // [delta, alpha, gamma, beta]
        expect(clipboard.entries.map(\.text) == ["delta", "alpha", "gamma", "beta"], "Four pinned items should be ordered cleanly")
        let filteredSlice = [clipboard.entries[0], clipboard.entries[3]] // [delta, beta]
        clipboard.movePinnedEntry(filteredSlice[1], by: -1, within: filteredSlice)
        expect(clipboard.entries.map(\.text) == ["beta", "delta", "alpha", "gamma"], "Filtered move up should place beta before delta (got \(clipboard.entries.map(\.text)))")

        // Naming an unpinned item auto-pins it at slot 0 and keeps sortIndex dense.
        clipboard.recordText("unpinned-note")
        let unpinnedItem = clipboard.entries.last!
        expect(!unpinnedItem.isPinned, "Newly recorded item should start unpinned")
        clipboard.renameEntry(unpinnedItem, title: "Quick Note")
        expect(clipboard.entries.first?.text == "unpinned-note" && clipboard.entries.first?.isPinned == true, "Renaming an unpinned item should pin it at slot 0 (got \(clipboard.entries.map(\.text)))")
        let denseAfterRename = clipboard.entries.filter(\.isPinned).map(\.sortIndex)
        expect(denseAfterRename == [0, 1, 2, 3, 4], "Auto-pinning via rename should produce dense sortIndex values (got \(denseAfterRename))")

        // Reset back to [beta, alpha, gamma] before persistence check.
        clipboard.clearHistory(keepPinned: false)
        clipboard.recordText("alpha")
        clipboard.recordText("beta")
        clipboard.recordText("gamma")
        clipboard.togglePin(clipboard.entries[2]) // alpha
        clipboard.togglePin(clipboard.entries[2]) // beta -> [beta, alpha, gamma]

        // Persistence: a fresh module instance restores the user's pinned order.
        let restored = ClipboardModule()
        restored.reload(with: cfg)
        expect(restored.entries.map(\.text) == ["beta", "alpha", "gamma"], "Pinned order should persist across restarts (got \(restored.entries.map(\.text).joined(separator: ",")))")

        // Legacy pinned files (no sortIndex key) still decode, fall back to
        // most-recently-copied ordering, and immediately renumber in memory.
        let legacyJSON = """
        [
          {"id": "11111111-1111-1111-1111-111111111111", "text": "legacy-a", "copiedAt": 1000, "isPinned": true, "customTitle": "A"},
          {"id": "22222222-2222-2222-2222-222222222222", "text": "legacy-b", "copiedAt": 2000, "isPinned": true, "customTitle": null}
        ]
        """
        guard let legacyData = legacyJSON.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([ClipboardEntry].self, from: legacyData) else {
            failures.append("Legacy pinned_clipboard.json without sortIndex should still decode")
            return
        }
        expect(decoded.map(\.text) == ["legacy-a", "legacy-b"], "Legacy pinned entries should decode in file order")
        expect(decoded.allSatisfy { $0.sortIndex == 0 }, "Legacy pinned entries should default sortIndex to 0")

        // End-to-end legacy restore: write the file and construct a fresh module.
        let configDir = ConfigManager.shared.configURL.deletingLastPathComponent()
        let pinnedURL = configDir.appendingPathComponent("pinned_clipboard.json")
        do {
            try legacyData.write(to: pinnedURL, options: .atomic)
        } catch {
            failures.append("Failed to write legacy pinned_clipboard.json: \(error)")
            return
        }
        try? FileManager.default.removeItem(at: configDir.appendingPathComponent("clipboard_history.json"))
        let legacy = ClipboardModule()
        legacy.reload(with: cfg)
        expect(legacy.entries.map(\.text) == ["legacy-b", "legacy-a"], "Legacy pinned file without sortIndex should restore in most-recently-copied order (got \(legacy.entries.map(\.text).joined(separator: ",")))")
        expect(legacy.entries.filter(\.isPinned).map(\.sortIndex) == [0, 1], "Legacy pinned entries should be renumbered densely on load (got \(legacy.entries.filter(\.isPinned).map(\.sortIndex)))")
        legacy.recordText("legacy-a")
        expect(legacy.entries.map(\.text) == ["legacy-b", "legacy-a"], "Re-copying a legacy pinned item must keep its restored slot instead of jumping to top")

        // Drag layout geometry math with variable row heights.
        let p0 = UUID()
        let p1 = UUID()
        let p2 = UUID()
        expect(
            ClipboardPinnedDragLayout(pinnedIDs: [p0], heights: [p0: 50], draggedID: p0) == nil,
            "ClipboardPinnedDragLayout should return nil for a single pinned item"
        )
        let heights: [UUID: CGFloat] = [p0: 80, p1: 40, p2: 40]
        guard let dragTop = ClipboardPinnedDragLayout(pinnedIDs: [p0, p1, p2], heights: heights, draggedID: p0) else {
            failures.append("ClipboardPinnedDragLayout should initialize for 3 pinned items")
            return
        }
        expect(dragTop.slotTop(for: 0) == 8, "slotTop(0) should be topInset 8")
        expect(dragTop.slotTop(for: 1) == 53, "slotTop(1) with 40pt neighbor should be 53 (got \(dragTop.slotTop(for: 1)))")
        expect(dragTop.slotTop(for: 2) == 98, "slotTop(2) with two 40pt neighbors should be 98 (got \(dragTop.slotTop(for: 2)))")
        expect(dragTop.targetIndex(for: -200) == 0, "Dragging far above top should clamp targetIndex to 0")
        expect(dragTop.targetIndex(for: 300) == 2, "Dragging far below bottom should clamp targetIndex to 2")
        expect(dragTop.targetIndex(for: 45) == 1, "Dragging to slot 1 center should target index 1 (got \(dragTop.targetIndex(for: 45)))")
        expect(dragTop.clampedOffset(for: -200, overshoot: 10) == -10, "clampedOffset above top should honor overshoot")
        expect(dragTop.clampedOffset(for: 300, overshoot: 10) == 100, "clampedOffset below bottom should honor overshoot (got \(dragTop.clampedOffset(for: 300, overshoot: 10)))")
        expect(dragTop.restingShift(forRowAt: 0, targetIndex: 2) == 0, "Dragged row should have 0 restingShift")
        expect(dragTop.restingShift(forRowAt: 1, targetIndex: 2) == -85, "Row 1 shifting past 80pt card should shift -85 (got \(dragTop.restingShift(forRowAt: 1, targetIndex: 2)))")
        expect(dragTop.restingShift(forRowAt: 2, targetIndex: 2) == -85, "Row 2 shifting past 80pt card should shift -85 (got \(dragTop.restingShift(forRowAt: 2, targetIndex: 2)))")
        expect(dragTop.moveInstruction(for: 0) == nil, "moveInstruction at sourceIndex should be nil")
        expect(dragTop.moveInstruction(for: 2)?.targetID == p2 && dragTop.moveInstruction(for: 2)?.insertAfter == true, "Moving index 0 -> 2 should insert after p2")
        expect(dragTop.residualSettleOffset(releaseOffsetY: 30, committedTargetIndex: 1) == -15, "Residual offset from +30 to slot 1 (top 53) should be -15")

        guard let dragBottom = ClipboardPinnedDragLayout(pinnedIDs: [p0, p1, p2], heights: heights, draggedID: p2) else {
            failures.append("ClipboardPinnedDragLayout should initialize for bottom item")
            return
        }
        expect(dragBottom.targetIndex(for: -130) == 0, "Dragging bottom item over tall top row should target index 0")
        expect(dragBottom.restingShift(forRowAt: 0, targetIndex: 0) == 45, "Tall row shifting down past 40pt card should shift +45")
        expect(dragBottom.restingShift(forRowAt: 1, targetIndex: 0) == 45, "Middle row shifting down past 40pt card should shift +45")
        expect(dragBottom.moveInstruction(for: 0)?.targetID == p0 && dragBottom.moveInstruction(for: 0)?.insertAfter == false, "Moving index 2 -> 0 should insert before p0")

        // ClipboardPopoverUIState drag lifecycle (commit, cancel, reset).
        let uiState = ClipboardPopoverUIState()
        uiState.rowHeights = heights
        var externalCancelCount = 0
        var movedArgs: (UUID, UUID, Bool)?
        expect(
            uiState.beginDrag(entryID: p0, pinnedIDs: [p0, p1, p2], onExternalCancel: { externalCancelCount += 1 }),
            "beginDrag should succeed with multiple pinned items"
        )
        expect(uiState.isDragging && uiState.draggedEntryID == p0, "UI state should track active dragged entry")
        uiState.updateDrag(rawDeltaY: 90)
        expect(uiState.dragTargetIndex == 2, "updateDrag(+90) should select target slot 2 (got \(String(describing: uiState.dragTargetIndex)))")
        uiState.finishDrag { d, t, after in movedArgs = (d, t, after) }
        expect(!uiState.isDragging, "finishDrag should clear active drag")
        expect(movedArgs?.0 == p0 && movedArgs?.1 == p2 && movedArgs?.2 == true, "finishDrag should emit expected move instruction")
        expect(uiState.selectedEntryID == p0, "finishDrag should select moved item")

        expect(
            uiState.beginDrag(entryID: p2, pinnedIDs: [p0, p1, p2], onExternalCancel: { externalCancelCount += 1 }),
            "Second beginDrag should succeed"
        )
        uiState.updateDrag(rawDeltaY: -130)
        movedArgs = nil
        uiState.cancelActiveDrag()
        expect(!uiState.isDragging && externalCancelCount == 1 && movedArgs == nil, "cancelActiveDrag should invoke cancel hook without reordering")

        expect(uiState.beginDrag(entryID: p1, pinnedIDs: [p0, p1, p2]), "Third beginDrag should succeed")
        uiState.resetForOpen(entries: [])
        expect(!uiState.isDragging && uiState.settlingEntryID == nil, "resetForOpen should clear all drag and settle state")

        // Clean up shared state files for subsequent suites.
        legacy.clearHistory(keepPinned: false)
        restored.stop()
        clipboard.stop()
    }
}
