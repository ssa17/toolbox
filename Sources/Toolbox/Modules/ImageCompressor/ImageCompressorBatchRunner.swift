import AppKit
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageBatchItemState: Equatable, Sendable {
    case queued
    case processing
    case previewed(isApproximate: Bool)
    case applied(summary: String)
    case error(String)
    case cancelled

    var isTerminalError: Bool {
        if case .error = self { return true }
        return false
    }
}

/// Undo/redo stack over `ImageCropTransform` for Mode 2 (Quick Crop & Rotate).
struct ImageCropUndoStack: Equatable, Sendable {
    private(set) var current: ImageCropTransform = .identity
    private var undoStack: [ImageCropTransform] = []
    private var redoStack: [ImageCropTransform] = []

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var canReset: Bool { !current.isIdentity }

    mutating func push(_ next: ImageCropTransform) {
        guard next != current else { return }
        undoStack.append(current)
        if undoStack.count > 64 {
            undoStack.removeFirst(undoStack.count - 64)
        }
        redoStack.removeAll()
        current = next
    }

    @discardableResult
    mutating func undo() -> ImageCropTransform? {
        guard let prev = undoStack.popLast() else { return nil }
        redoStack.append(current)
        current = prev
        return current
    }

    @discardableResult
    mutating func redo() -> ImageCropTransform? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        current = next
        return current
    }

    @discardableResult
    mutating func reset() -> ImageCropTransform {
        guard !current.isIdentity else { return current }
        undoStack.append(current)
        redoStack.removeAll()
        current = .identity
        return current
    }
}

struct ImageBatchItem: Identifiable {
    let id: UUID
    let displayName: String
    let sourceURL: URL?
    let dedupKey: String
    let pastedData: Data?
    let sourceExtension: String?
    let originalByteCount: Int
    var thumbnail: NSImage?
    let pixelSize: CGSize
    var undoStack: ImageCropUndoStack = ImageCropUndoStack()
    var state: ImageBatchItemState = .queued
    var result: ImageProcessingResult?
    var outputURL: URL?
    var cachedSettingsHash: Int?
    var cachedTransformHash: Int?
    var previewCacheURL: URL?
    var isStale: Bool = false

    var transform: ImageCropTransform {
        undoStack.current
    }

    nonisolated func loadInputData() throws -> Data {
        if let pastedData {
            return pastedData
        }
        if let sourceURL {
            return try Data(contentsOf: sourceURL)
        }
        throw ImageProcessingError.emptyFile
    }
}

struct BatchApplySummary: Equatable, Sendable {
    let processedCount: Int
    let errorCount: Int
    let cancelledCount: Int
    let totalBeforeBytes: Int
    let totalAfterBytes: Int
    let copiedCount: Int
    let savedURLs: [URL]
    let detailNotes: [String]
}

@MainActor
final class ImageCompressorBatchRunner: ObservableObject {
    @Published private(set) var items: [ImageBatchItem] = []
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var lastSummary: BatchApplySummary?
    @Published private(set) var folderTruncationNote: String?
    @Published private(set) var sessionID: UUID = UUID()

    let engine: ImageProcessingEngine
    internal var perItemTestingDelayNanoseconds: UInt64 = 0

    private var activeTask: Task<Void, Never>?
    private var previewDebounceTask: Task<Void, Never>?
    private var activePreviewWorkerTask: Task<(Result<ImageProcessingResult, ImageProcessingError>, URL?, NSImage?), Never>?
    private var previewGeneration: UInt64 = 0
    private var applyRunGeneration: UInt64 = 0

    init(engine: ImageProcessingEngine = .shared) {
        self.engine = engine
    }

    var sessionDirectoryURL: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("toolbox-imgcomp-\(sessionID.uuidString)", isDirectory: true)
    }

    var liveCacheByteCount: Int64 {
        let dir = sessionDirectoryURL
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        return entries.reduce(0) { sum, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(size)
        }
    }

    var totalBeforeBytes: Int {
        items.reduce(0) { $0 + $1.originalByteCount }
    }

    var totalEstimatedAfterBytes: Int {
        items.reduce(0) { sum, item in
            if let result = item.result {
                return sum + result.outputByteCount
            }
            return sum + item.originalByteCount
        }
    }

    var totalSavedPercent: Double {
        let before = totalBeforeBytes
        guard before > 0 else { return 0 }
        return (Double(before - totalEstimatedAfterBytes) / Double(before)) * 100.0
    }

    var errorCount: Int {
        items.filter { $0.state.isTerminalError }.count
    }

    var hasCompletedCleanApply: Bool {
        guard !items.isEmpty, let summary = lastSummary else { return false }
        return summary.processedCount > 0 && summary.errorCount == 0 && summary.cancelledCount == 0
    }

    // MARK: - Ingestion & Dedup

    @discardableResult
    func addFileURLs(
        _ urls: [URL],
        maxBatchItems: Int,
        recursiveFolders: Bool,
        options: ImageCompressionOptions
    ) -> (added: Int, rejectedByCap: Int) {
        let cap = ImageCompressorConfig.clampedMaxBatchItems(maxBatchItems)
        var expandedFiles: [URL] = []
        var truncatedNote: String?

        let fm = FileManager.default
        for url in urls {
            let resolved = url.resolvingSymlinksInPath()
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: resolved.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                let collected = Self.collectImageFiles(in: resolved, recursive: recursiveFolders, limit: cap + 1)
                if collected.count > cap {
                    expandedFiles.append(contentsOf: collected.prefix(cap))
                    truncatedNote = "Folder capped at \(cap) items (sorted by name)"
                } else {
                    expandedFiles.append(contentsOf: collected)
                }
            } else {
                expandedFiles.append(resolved)
            }
        }

        if let truncatedNote {
            folderTruncationNote = truncatedNote
        }

        var existingKeys = Set(items.map(\.dedupKey))
        var added = 0
        var rejectedByCap = 0

        for fileURL in expandedFiles {
            let dedupKey = "url:\(fileURL.path)"
            if existingKeys.contains(dedupKey) {
                continue
            }
            if items.count >= cap {
                rejectedByCap += 1
                continue
            }
            existingKeys.insert(dedupKey)

            let fileSize = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let previewMeta = Self.inspectMetadataAndThumbnail(url: fileURL, data: nil)

            let item = ImageBatchItem(
                id: UUID(),
                displayName: fileURL.lastPathComponent,
                sourceURL: fileURL,
                dedupKey: dedupKey,
                pastedData: nil,
                sourceExtension: fileURL.pathExtension.isEmpty ? nil : fileURL.pathExtension,
                originalByteCount: fileSize,
                thumbnail: previewMeta.thumbnail,
                pixelSize: previewMeta.pixelSize
            )
            items.append(item)
            added += 1
        }

        if added > 0 {
            lastSummary = nil
            statusMessage = rejectedByCap > 0
                ? "Added \(added) image(s); \(rejectedByCap) skipped (batch cap \(cap))"
                : nil
            scheduleLargestItemPreview(options: options, immediate: true)
        } else if rejectedByCap > 0 {
            statusMessage = "Batch limit of \(cap) items reached"
        }

        return (added, rejectedByCap)
    }

    @discardableResult
    func addPastedImageData(
        _ data: Data,
        suggestedName: String = "Pasted Image",
        sourceExtension: String? = "png",
        maxBatchItems: Int,
        options: ImageCompressionOptions
    ) -> Bool {
        let cap = ImageCompressorConfig.clampedMaxBatchItems(maxBatchItems)
        let digest = SHA256.hash(data: data)
        let hashHex = digest.map { String(format: "%02x", $0) }.joined()
        let dedupKey = "sha256:\(hashHex)"

        if items.contains(where: { $0.dedupKey == dedupKey }) {
            statusMessage = "Image already in batch"
            return false
        }
        guard items.count < cap else {
            statusMessage = "Batch limit of \(cap) items reached"
            return false
        }

        let previewMeta = Self.inspectMetadataAndThumbnail(url: nil, data: data)
        let item = ImageBatchItem(
            id: UUID(),
            displayName: suggestedName,
            sourceURL: nil,
            dedupKey: dedupKey,
            pastedData: data,
            sourceExtension: sourceExtension,
            originalByteCount: data.count,
            thumbnail: previewMeta.thumbnail,
            pixelSize: previewMeta.pixelSize
        )
        items.append(item)
        lastSummary = nil
        statusMessage = nil
        scheduleLargestItemPreview(options: options, immediate: true)
        return true
    }

    func removeItem(id: UUID) {
        if let idx = items.firstIndex(where: { $0.id == id }) {
            if let cacheURL = items[idx].previewCacheURL {
                try? FileManager.default.removeItem(at: cacheURL)
            }
            items.remove(at: idx)
        }
        if items.isEmpty {
            folderTruncationNote = nil
            lastSummary = nil
        }
    }

    func item(withID id: UUID) -> ImageBatchItem? {
        items.first { $0.id == id }
    }

    func pushTransform(_ transform: ImageCropTransform, for itemID: UUID, options: ImageCompressionOptions) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        items[idx].undoStack.push(transform)
        items[idx].isStale = true
        schedulePreviewForItem(id: itemID, options: options)
    }

    func undoTransform(for itemID: UUID, options: ImageCompressionOptions) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }),
              items[idx].undoStack.undo() != nil else { return }
        items[idx].isStale = true
        schedulePreviewForItem(id: itemID, options: options)
    }

    func redoTransform(for itemID: UUID, options: ImageCompressionOptions) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }),
              items[idx].undoStack.redo() != nil else { return }
        items[idx].isStale = true
        schedulePreviewForItem(id: itemID, options: options)
    }

    func resetTransform(for itemID: UUID, options: ImageCompressionOptions) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        _ = items[idx].undoStack.reset()
        items[idx].isStale = true
        schedulePreviewForItem(id: itemID, options: options)
    }

    // MARK: - Live Preview (Largest Item Only, Debounced ~150ms)

    func scheduleLargestItemPreview(options: ImageCompressionOptions, immediate: Bool = false) {
        let settingsHash = Self.settingsHash(for: options)
        for idx in items.indices {
            if items[idx].cachedSettingsHash != settingsHash || items[idx].cachedTransformHash != items[idx].transform.hashValue {
                items[idx].isStale = true
            }
        }
        guard let largest = items.max(by: { $0.originalByteCount < $1.originalByteCount }) else { return }
        schedulePreviewForItem(id: largest.id, options: options, immediate: immediate)
    }

    func schedulePreviewForItem(id: UUID, options: ImageCompressionOptions, immediate: Bool = false) {
        previewGeneration &+= 1
        let gen = previewGeneration
        previewDebounceTask?.cancel()
        activePreviewWorkerTask?.cancel()
        activePreviewWorkerTask = nil
        previewDebounceTask = Task { @MainActor [weak self] in
            if !immediate {
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            guard let self, !Task.isCancelled, self.previewGeneration == gen else { return }
            await self.runSinglePreview(itemID: id, baseOptions: options, generation: gen)
        }
    }

    private func runSinglePreview(itemID: UUID, baseOptions: ImageCompressionOptions, generation: UInt64) async {
        guard !Task.isCancelled, self.previewGeneration == generation,
              let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        var itemOptions = baseOptions
        itemOptions.transform = items[idx].transform

        let settingsHash = Self.settingsHash(for: itemOptions)
        let transformHash = items[idx].transform.hashValue
        if items[idx].cachedSettingsHash == settingsHash,
           items[idx].cachedTransformHash == transformHash,
           items[idx].result != nil {
            items[idx].isStale = false
            return
        }

        let itemSnapshot = items[idx]
        let engine = self.engine
        let sessionDir = self.sessionDirectoryURL
        let capturedSessionID = self.sessionID
        let itemUUID = itemSnapshot.id

        let workerTask = Task.detached(priority: .userInitiated) { () -> (Result<ImageProcessingResult, ImageProcessingError>, URL?, NSImage?) in
            do {
                let inputData = try itemSnapshot.loadInputData()
                let processed = engine.process(
                    data: inputData,
                    sourceExtension: itemSnapshot.sourceExtension,
                    options: itemOptions
                )
                switch processed {
                case .success(let result):
                    if Task.isCancelled {
                        return (.failure(.undecodable), nil, nil)
                    }
                    let cacheURL = try? Self.writePreviewCache(
                        data: result.outputData,
                        sessionDir: sessionDir,
                        itemID: itemUUID,
                        settingsHash: settingsHash,
                        transformHash: transformHash,
                        ext: result.outputExtension
                    )
                    let thumb = Self.makeThumbnail(from: result.outputData, maxPixelSize: 120)
                    return (.success(result), cacheURL, thumb)
                case .failure(let err):
                    return (.failure(err), nil, nil)
                }
            } catch let err as ImageProcessingError {
                return (.failure(err), nil, nil)
            } catch {
                return (.failure(.undecodable), nil, nil)
            }
        }
        activePreviewWorkerTask = workerTask
        let outcome = await workerTask.value
        if self.previewGeneration == generation {
            activePreviewWorkerTask = nil
        }

        guard !Task.isCancelled,
              self.previewGeneration == generation,
              self.sessionID == capturedSessionID,
              let liveIdx = items.firstIndex(where: { $0.id == itemID }) else {
            // The session was cleared (or the preview was superseded / item removed) while in flight.
            if let cacheURL = outcome.1 {
                try? FileManager.default.removeItem(at: cacheURL)
            }
            if sessionDir != sessionDirectoryURL {
                try? FileManager.default.removeItem(at: sessionDir)
            }
            return
        }
        switch outcome.0 {
        case .success(let result):
            if let oldCache = items[liveIdx].previewCacheURL, oldCache != outcome.1 {
                try? FileManager.default.removeItem(at: oldCache)
            }
            items[liveIdx].result = result
            items[liveIdx].cachedSettingsHash = settingsHash
            items[liveIdx].cachedTransformHash = transformHash
            items[liveIdx].previewCacheURL = outcome.1
            items[liveIdx].isStale = false
            items[liveIdx].state = .previewed(isApproximate: items.count > 1)
            if let thumb = outcome.2 {
                // Keep original thumbnail or refresh if cropped/rotated
                if !items[liveIdx].transform.isIdentity {
                    items[liveIdx].thumbnail = thumb
                }
            }
        case .failure(let error):
            items[liveIdx].state = .error(error.localizedDescription)
            items[liveIdx].isStale = false
        }
    }

    // MARK: - Sequential Single-Flight Batch Apply

    func applyAll(
        options: ImageCompressionOptions,
        saveBehavior: ImageSaveBehavior,
        filenameSuffix: String,
        saveDirectoryPath: String,
        trashBackupOnOverwrite: Bool,
        explicitTargetFolder: URL? = nil
    ) async -> BatchApplySummary {
        previewGeneration &+= 1
        previewDebounceTask?.cancel()
        activePreviewWorkerTask?.cancel()
        activePreviewWorkerTask = nil
        activeTask?.cancel()

        applyRunGeneration &+= 1
        let runGen = applyRunGeneration
        let runSessionID = sessionID

        isRunning = true
        lastSummary = nil
        statusMessage = nil

        let settingsHash = Self.settingsHash(for: options)
        let orderedIDs = items.map(\.id)
        for idx in items.indices {
            items[idx].state = .queued
        }

        let engine = self.engine
        let sessionDir = self.sessionDirectoryURL
        let expandedDefaultDir = URL(
            fileURLWithPath: (saveDirectoryPath as NSString).expandingTildeInPath,
            isDirectory: true
        )
        let targetFolder = explicitTargetFolder ?? expandedDefaultDir

        var processedCount = 0
        var errorCount = 0
        var cancelledCount = 0
        var totalBefore = 0
        var totalAfter = 0
        var copiedCount = 0
        var savedURLs: [URL] = []
        var detailNotes: [String] = []

        let task = Task<Void, Never> { @MainActor in
            for (index, itemID) in orderedIDs.enumerated() {
                if Task.isCancelled {
                    if let idx = self.items.firstIndex(where: { $0.id == itemID }) {
                        self.items[idx].state = .cancelled
                        cancelledCount += 1
                    }
                    continue
                }

                guard let idx = self.items.firstIndex(where: { $0.id == itemID }) else { continue }
                self.items[idx].state = .processing
                if self.perItemTestingDelayNanoseconds > 0 {
                    try? await Task.sleep(nanoseconds: self.perItemTestingDelayNanoseconds)
                }

                let snapshot = self.items[idx]
                var itemOptions = options
                itemOptions.transform = snapshot.transform
                let transformHash = snapshot.transform.hashValue
                let canReuseCached = snapshot.cachedSettingsHash == settingsHash
                    && snapshot.cachedTransformHash == transformHash
                    && snapshot.result != nil

                let resultOutcome: Result<ImageProcessingResult, ImageProcessingError>
                if canReuseCached, let cachedResult = snapshot.result {
                    resultOutcome = .success(cachedResult)
                } else {
                    resultOutcome = await Task.detached(priority: .userInitiated) {
                        do {
                            let inputData = try snapshot.loadInputData()
                            return engine.process(
                                data: inputData,
                                sourceExtension: snapshot.sourceExtension,
                                options: itemOptions
                            )
                        } catch let err as ImageProcessingError {
                            return .failure(err)
                        } catch {
                            return .failure(.undecodable)
                        }
                    }.value
                }

                guard let postIdx = self.items.firstIndex(where: { $0.id == itemID }) else { continue }

                switch resultOutcome {
                case .failure(let error):
                    self.items[postIdx].state = .error(error.localizedDescription)
                    self.items[postIdx].isStale = false
                    errorCount += 1

                case .success(let processed):
                    self.items[postIdx].result = processed
                    self.items[postIdx].cachedSettingsHash = settingsHash
                    self.items[postIdx].cachedTransformHash = transformHash
                    self.items[postIdx].isStale = false

                    let writeResult = Self.commitOutput(
                        result: processed,
                        item: self.items[postIdx],
                        saveBehavior: saveBehavior,
                        filenameSuffix: filenameSuffix,
                        targetFolder: targetFolder,
                        trashBackupOnOverwrite: trashBackupOnOverwrite,
                        isLastInBatch: index == orderedIDs.count - 1
                    )

                    switch writeResult {
                    case .success(let commitInfo):
                        processedCount += 1
                        totalBefore += processed.originalByteCount
                        totalAfter += processed.outputByteCount
                        if let outURL = commitInfo.writtenURL {
                            savedURLs.append(outURL)
                            self.items[postIdx].outputURL = outURL
                        }
                        if commitInfo.copiedToClipboard {
                            copiedCount += 1
                        }
                        if let note = commitInfo.note {
                            detailNotes.append("\(snapshot.displayName): \(note)")
                        }
                        self.items[postIdx].state = .applied(summary: commitInfo.summaryText)
                        if self.items[postIdx].previewCacheURL == nil {
                            self.items[postIdx].previewCacheURL = try? Self.writePreviewCache(
                                data: processed.outputData,
                                sessionDir: sessionDir,
                                itemID: itemID,
                                settingsHash: settingsHash,
                                transformHash: transformHash,
                                ext: processed.outputExtension
                            )
                        }
                    case .failure(let writeErr):
                        self.items[postIdx].state = .error(writeErr.localizedDescription)
                        errorCount += 1
                    }
                }
            }
        }

        activeTask = task
        await task.value

        let summary = BatchApplySummary(
            processedCount: processedCount,
            errorCount: errorCount,
            cancelledCount: cancelledCount,
            totalBeforeBytes: totalBefore,
            totalAfterBytes: totalAfter,
            copiedCount: copiedCount,
            savedURLs: savedURLs,
            detailNotes: detailNotes
        )
        if self.applyRunGeneration == runGen {
            activeTask = nil
            isRunning = false
            if self.sessionID == runSessionID {
                lastSummary = summary
            }
        }
        return summary
    }

    func cancelCurrentRun() {
        previewGeneration &+= 1
        previewDebounceTask?.cancel()
        activePreviewWorkerTask?.cancel()
        activePreviewWorkerTask = nil
        activeTask?.cancel()
    }

    func clearSession() {
        applyRunGeneration &+= 1
        cancelCurrentRun()
        activeTask = nil
        isRunning = false
        let oldDir = sessionDirectoryURL
        items.removeAll()
        lastSummary = nil
        statusMessage = nil
        folderTruncationNote = nil
        sessionID = UUID()
        try? FileManager.default.removeItem(at: oldDir)
    }

    // MARK: - Helpers

    private struct OutputCommitInfo {
        let writtenURL: URL?
        let copiedToClipboard: Bool
        let summaryText: String
        let note: String?
    }

    private static func commitOutput(
        result: ImageProcessingResult,
        item: ImageBatchItem,
        saveBehavior: ImageSaveBehavior,
        filenameSuffix: String,
        targetFolder: URL,
        trashBackupOnOverwrite: Bool,
        isLastInBatch: Bool
    ) -> Result<OutputCommitInfo, Error> {
        let fm = FileManager.default
        let fallbackStem = (item.displayName as NSString).deletingPathExtension

        switch saveBehavior {
        case .copyToClipboard:
            if isLastInBatch {
                _ = ImageOutputFileOps.copyToPasteboard(result: result)
            }
            return .success(OutputCommitInfo(
                writtenURL: nil,
                copiedToClipboard: isLastInBatch,
                summaryText: "Copied to clipboard",
                note: nil
            ))

        case .saveAlongsideWithSuffix:
            let destURL = ImageOutputFileOps.resolveSaveAlongsideURL(
                originalURL: item.sourceURL,
                fallbackStem: fallbackStem,
                suffix: filenameSuffix,
                outputExtension: result.outputExtension,
                fallbackDirectory: targetFolder
            )
            do {
                try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try result.outputData.write(to: destURL, options: .atomic)
                return .success(OutputCommitInfo(
                    writtenURL: destURL,
                    copiedToClipboard: false,
                    summaryText: destURL.lastPathComponent,
                    note: nil
                ))
            } catch {
                return .failure(error)
            }

        case .saveToFolder:
            let destURL = ImageOutputFileOps.resolveSaveToFolderURL(
                folderURL: targetFolder,
                originalStem: fallbackStem,
                suffix: filenameSuffix,
                outputExtension: result.outputExtension
            )
            do {
                try fm.createDirectory(at: targetFolder, withIntermediateDirectories: true)
                try result.outputData.write(to: destURL, options: .atomic)
                return .success(OutputCommitInfo(
                    writtenURL: destURL,
                    copiedToClipboard: false,
                    summaryText: destURL.lastPathComponent,
                    note: nil
                ))
            } catch {
                return .failure(error)
            }

        case .overwriteOriginals:
            guard let originalURL = item.sourceURL else {
                // Pasted items have no original file; save alongside into targetFolder instead.
                let destURL = ImageOutputFileOps.resolveSaveToFolderURL(
                    folderURL: targetFolder,
                    originalStem: fallbackStem,
                    suffix: filenameSuffix,
                    outputExtension: result.outputExtension
                )
                do {
                    try fm.createDirectory(at: targetFolder, withIntermediateDirectories: true)
                    try result.outputData.write(to: destURL, options: .atomic)
                    return .success(OutputCommitInfo(
                        writtenURL: destURL,
                        copiedToClipboard: false,
                        summaryText: destURL.lastPathComponent,
                        note: "Saved to folder (pasted item has no source path)"
                    ))
                } catch {
                    return .failure(error)
                }
            }

            switch ImageOutputFileOps.atomicOverwrite(
                originalURL: originalURL,
                newData: result.outputData,
                effectiveUTI: result.outputUTI,
                detectedSourceUTI: result.detectedSourceUTI,
                trashBackup: trashBackupOnOverwrite,
                filenameSuffix: filenameSuffix
            ) {
            case .success(let outcome):
                let note = outcome.degradedToSaveAlongside
                    ? "Format changed → saved alongside as \(outcome.writtenURL.lastPathComponent)"
                    : nil
                let summaryText: String
                if outcome.degradedToSaveAlongside {
                    summaryText = "Saved \(outcome.writtenURL.lastPathComponent)"
                } else if outcome.trashedBackupURL != nil {
                    summaryText = "Overwrote \(outcome.writtenURL.lastPathComponent) (backup in Trash)"
                } else {
                    summaryText = "Overwrote \(outcome.writtenURL.lastPathComponent)"
                }
                return .success(OutputCommitInfo(
                    writtenURL: outcome.writtenURL,
                    copiedToClipboard: false,
                    summaryText: summaryText,
                    note: note
                ))
            case .failure(let err):
                return .failure(err)
            }
        }
    }

    private static func settingsHash(for options: ImageCompressionOptions) -> Int {
        var hasher = Hasher()
        hasher.combine(options.outputFormat)
        hasher.combine(Int((options.quality * 1000).rounded()))
        hasher.combine(options.sizingMode)
        hasher.combine(options.maxDimensionPixels)
        hasher.combine(options.resizePercent)
        hasher.combine(options.exactWidthPixels)
        hasher.combine(options.exactHeightPixels)
        hasher.combine(options.exactMaintainAspect)
        hasher.combine(options.allowUpscale)
        hasher.combine(options.targetSizeBytes)
        hasher.combine(options.stripMetadata)
        hasher.combine(options.keepIPTCCopyright)
        hasher.combine(options.jpegAlphaBackground)
        return hasher.finalize()
    }

    private nonisolated static func writePreviewCache(
        data: Data,
        sessionDir: URL,
        itemID: UUID,
        settingsHash: Int,
        transformHash: Int,
        ext: String
    ) throws -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: sessionDir.path) {
            try fm.createDirectory(
                at: sessionDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        let filename = "\(itemID.uuidString)-\(UInt(bitPattern: settingsHash))-\(UInt(bitPattern: transformHash)).\(ext)"
        let url = sessionDir.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return url
    }

    private static func collectImageFiles(in dirURL: URL, recursive: Bool, limit: Int) -> [URL] {
        let fm = FileManager.default
        var results: [URL] = []

        if recursive {
            guard let enumerator = fm.enumerator(
                at: dirURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else {
                return []
            }
            var candidates: [URL] = []
            for case let url as URL in enumerator {
                if Self.isLikelyImageURL(url) {
                    candidates.append(url)
                }
            }
            candidates.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            results = Array(candidates.prefix(limit))
        } else {
            let contents = (try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )) ?? []
            let sorted = contents
                .filter { Self.isLikelyImageURL($0) }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            results = Array(sorted.prefix(limit))
        }
        return results
    }

    private static func isLikelyImageURL(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return false
        }
        let ext = url.pathExtension.lowercased()
        if let type = UTType(filenameExtension: ext), type.conforms(to: .image) {
            return true
        }
        return ["png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif", "gif", "bmp", "avif", "apng"].contains(ext)
    }

    private static func inspectMetadataAndThumbnail(url: URL?, data: Data?) -> (thumbnail: NSImage?, pixelSize: CGSize) {
        let source: CGImageSource?
        if let data {
            source = CGImageSourceCreateWithData(data as CFData, nil)
        } else if let url {
            source = CGImageSourceCreateWithURL(url as CFURL, nil)
        } else {
            source = nil
        }
        guard let source else { return (nil, .zero) }

        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        var width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
        var height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
        let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        if (5...8).contains(orientation) {
            swap(&width, &height)
        }

        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 120
        ]
        let thumbCG = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary)
        let thumbNS = thumbCG.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        return (thumbNS, CGSize(width: width, height: height))
    }

    private nonisolated static func makeThumbnail(from data: Data, maxPixelSize: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}
