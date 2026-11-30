import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// AppKit `NSDraggingDestination` container hosting the Image Compressor popover SwiftUI tree
/// inside `PointerCursorHostingView` and materializing dragged files, folders, image bytes,
/// and `NSFilePromiseReceiver` drags into session temporary storage.
final class ImageCompressorDropHostView: NSView {
    var sessionDirectoryProvider: () -> URL
    var onHoverChanged: (Bool) -> Void
    var onDroppedURLs: ([URL]) -> Void
    var onDroppedImageData: (Data, String, String?) -> Void

    private let filePromiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 2
        return queue
    }()

    private var hostingView: NSView?

    init<Content: View>(
        rootView: Content,
        sessionDirectoryProvider: @escaping () -> URL,
        onHoverChanged: @escaping (Bool) -> Void,
        onDroppedURLs: @escaping ([URL]) -> Void,
        onDroppedImageData: @escaping (Data, String, String?) -> Void
    ) {
        self.sessionDirectoryProvider = sessionDirectoryProvider
        self.onHoverChanged = onHoverChanged
        self.onDroppedURLs = onDroppedURLs
        self.onDroppedImageData = onDroppedImageData
        super.init(frame: .zero)

        let host = PointerCursorHostingView(rootView: rootView)
        host.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: leadingAnchor),
            host.trailingAnchor.constraint(equalTo: trailingAnchor),
            host.topAnchor.constraint(equalTo: topAnchor),
            host.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        self.hostingView = host

        var types: [NSPasteboard.PasteboardType] = [
            .fileURL,
            .URL,
            .png,
            .tiff,
            NSPasteboard.PasteboardType(UTType.jpeg.identifier),
            NSPasteboard.PasteboardType(UTType.heic.identifier)
        ]
        for promisedType in NSFilePromiseReceiver.readableDraggedTypes {
            types.append(NSPasteboard.PasteboardType(promisedType))
        }
        registerForDraggedTypes(types)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - NSDraggingDestination

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = dragOperation(for: sender)
        onHoverChanged(operation != [])
        return operation
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = dragOperation(for: sender)
        onHoverChanged(operation != [])
        return operation
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onHoverChanged(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onHoverChanged(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onHoverChanged(false)
        let pb = sender.draggingPasteboard

        var handled = false

        // 1. File URLs (files or folders)
        if let urls = pb.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            onDroppedURLs(urls)
            handled = true
        }

        // 2. File promises (e.g. Photos, Safari, Mail)
        if let receivers = pb.readObjects(
            forClasses: [NSFilePromiseReceiver.self],
            options: nil
        ) as? [NSFilePromiseReceiver], !receivers.isEmpty {
            let destDir = sessionDirectoryProvider().appendingPathComponent("promises", isDirectory: true)
            try? FileManager.default.createDirectory(
                at: destDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            for receiver in receivers {
                receiver.receivePromisedFiles(atDestination: destDir, options: [:], operationQueue: filePromiseQueue) { [weak self] url, error in
                    guard let self, error == nil else { return }
                    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
                    Task { @MainActor in
                        self.onDroppedURLs([url])
                    }
                }
            }
            handled = true
        }

        if handled {
            return true
        }

        // 3. Raw image bytes on dragging pasteboard
        if let pngData = pb.data(forType: .png), !pngData.isEmpty {
            onDroppedImageData(pngData, "Dropped Image.png", "png")
            return true
        }
        if let tiffData = pb.data(forType: .tiff), !tiffData.isEmpty {
            onDroppedImageData(tiffData, "Dropped Image.tiff", "tiff")
            return true
        }
        if let jpegData = pb.data(forType: NSPasteboard.PasteboardType(UTType.jpeg.identifier)), !jpegData.isEmpty {
            onDroppedImageData(jpegData, "Dropped Image.jpg", "jpg")
            return true
        }
        if let heicData = pb.data(forType: NSPasteboard.PasteboardType(UTType.heic.identifier)), !heicData.isEmpty {
            onDroppedImageData(heicData, "Dropped Image.heic", "heic")
            return true
        }

        return false
    }

    private func dragOperation(for sender: NSDraggingInfo) -> NSDragOperation {
        let pb = sender.draggingPasteboard
        if pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
            return .copy
        }
        if pb.canReadObject(forClasses: [NSFilePromiseReceiver.self], options: nil) {
            return .copy
        }
        if pb.availableType(from: [.png, .tiff, NSPasteboard.PasteboardType(UTType.jpeg.identifier), NSPasteboard.PasteboardType(UTType.heic.identifier)]) != nil {
            return .copy
        }
        return []
    }
}
