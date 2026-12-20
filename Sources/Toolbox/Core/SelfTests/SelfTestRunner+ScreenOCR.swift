import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testScreenOCRConfigAndLifecycle() {
        // Defaults
        let cfg = ToolboxConfig()
        expect(!cfg.screenOCR.enabled, "ScreenOCR should default to disabled")
        expect(cfg.screenOCR.preserveLineBreaks, "ScreenOCR should default to preserving line breaks")
        expect(cfg.screenOCR.detectQRCodes, "ScreenOCR should default to detecting QR/barcodes")
        expect(cfg.screenOCR.showToast, "ScreenOCR should default to showing toasts")
        expect(
            cfg.screenOCR.shortcut == ShortcutSpec(key: "0", modifiers: [.control, .option, .command]),
            "ScreenOCR default shortcut should be ⌃ ⌥ ⌘ 0"
        )

        // Codable round-trip
        var customCfg = ToolboxConfig()
        customCfg.screenOCR.enabled = true
        customCfg.screenOCR.preserveLineBreaks = false
        customCfg.screenOCR.detectQRCodes = false
        customCfg.screenOCR.showToast = false
        customCfg.screenOCR.shortcut = ShortcutSpec(key: "s", modifiers: [.control, .option, .command])
        if let data = try? JSONEncoder().encode(customCfg),
           let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(decoded.screenOCR == customCfg.screenOCR, "ScreenOCRConfig Codable round-trip mismatch")
            expect(decoded.schemaVersion == 22, "ToolboxConfig schemaVersion should be 22")
        } else {
            failures.append("ToolboxConfig with screenOCR failed Codable encode/decode")
        }

        // A config written by the previous build (schema 9, no screenOCR key) must decode
        // with the safe defaults and upgrade the schema.
        let legacyJSON = "{\"schemaVersion\": 9, \"general\": {\"appEnabled\": true}}"
        if let data = legacyJSON.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(migrated.schemaVersion == 22, "Legacy v9 config should upgrade to schemaVersion 22")
            expect(!migrated.screenOCR.enabled, "Legacy config must migrate screenOCR.enabled = false")
        } else {
            failures.append("Failed to decode pre-ScreenOCR JSON config")
        }

        // A partial screenOCR object (including removed legacy keys like recognitionLevel)
        // must decode cleanly and fill missing keys with safe defaults.
        let partialJSON = "{\"schemaVersion\": 10, \"screenOCR\": {\"enabled\": true, \"recognitionLevel\": \"fast\"}}"
        if let data = partialJSON.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(decoded.screenOCR.enabled, "Partial screenOCR decode mismatch")
            expect(
                decoded.screenOCR.preserveLineBreaks && decoded.screenOCR.detectQRCodes && decoded.screenOCR.showToast,
                "Partial screenOCR should fill missing fields with defaults"
            )
            expect(
                decoded.screenOCR.shortcut == ShortcutSpec(key: "0", modifiers: [.control, .option, .command]),
                "Partial screenOCR shortcut should default to ⌃ ⌥ ⌘ 0"
            )
        } else {
            failures.append("Failed to decode partial screenOCR JSON")
        }

        // In-app hotkey conflict detection & one-click resolution
        let manager = HotKeyManager.shared
        var conflictCfg = ToolboxConfig()
        conflictCfg.screenOCR.enabled = true
        conflictCfg.clipboard.enabled = true
        conflictCfg.clipboard.shortcut = conflictCfg.screenOCR.shortcut
        let conflict = manager.inAppConflictDescription(
            for: conflictCfg.screenOCR.shortcut,
            excludingSourceID: "screen_ocr",
            in: conflictCfg
        )
        expect(conflict != nil, "HotKeyManager should detect collision between Screen OCR and Clipboard")
        manager.clearConflictingShortcuts(
            matching: conflictCfg.screenOCR.shortcut,
            excludingSourceID: "screen_ocr",
            in: &conflictCfg
        )
        expect(conflictCfg.clipboard.shortcut.isEmpty, "clearConflictingShortcuts should clear colliding Clipboard shortcut")
        expect(!conflictCfg.screenOCR.shortcut.isEmpty, "clearConflictingShortcuts must preserve excluded Screen OCR shortcut")

        // Registry & lifecycle (shortcut .none so no global hotkey is armed in the test process)
        let module = ModuleRegistry.shared.screenOCR
        expect(ModuleRegistry.shared.module(withID: "screen_ocr") === module, "Registry must resolve screen_ocr")
        expect(!module.requiresAccessibility, "ScreenOCR must not require Accessibility")
        expect(module.category == .developer, "ScreenOCR should be in the Developer Tools category")
        expect(!module.supportsEnableToggle, "ScreenOCR must be an always-ready tool without an enable toggle")

        var moduleCfg = ToolboxConfig()
        moduleCfg.screenOCR.enabled = true
        moduleCfg.screenOCR.shortcut = .none
        module.reload(with: moduleCfg)
        expect(module.isRunning, "Module should start when shortcut enabled")

        moduleCfg.screenOCR.enabled = false
        module.reload(with: moduleCfg)
        expect(!module.isRunning, "Module should stop when shortcut disabled")

        moduleCfg.screenOCR.enabled = true
        moduleCfg.general.appEnabled = false
        module.reload(with: moduleCfg)
        expect(!module.isRunning, "Module must stop when the whole app is paused")

        module.stop()
        expect(!module.isRunning, "stop() should clear isRunning")

        // Deterministic status text across permission states
        var statusCfg = ToolboxConfig()
        expect(module.isEnabled(in: statusCfg), "ScreenOCR must always report isEnabled == true")
        expect(module.statusText(in: statusCfg, accessibilityGranted: true) == "On Demand", "On Demand statusText mismatch")
        expect(module.shortcutText(in: statusCfg) == nil, "shortcutText must be nil when shortcut is disabled")
        statusCfg.screenOCR.enabled = true
        statusCfg.general.appEnabled = false
        expect(module.statusText(in: statusCfg, accessibilityGranted: true) == "Paused", "Paused statusText mismatch")
        statusCfg.general.appEnabled = true
        module.setScreenRecordingGrantedForTesting(false)
        expect(
            module.statusText(in: statusCfg, accessibilityGranted: true) == "Needs Screen Access",
            "Enabled shortcut without Screen Recording permission must report Needs Screen Access"
        )
        module.setScreenRecordingGrantedForTesting(true)
        moduleCfg.general.appEnabled = true
        module.reload(with: moduleCfg)
        expect(module.statusText(in: moduleCfg, accessibilityGranted: true) == "Active", "Running module with permission must report Active")
        module.stop()
        PermissionsManager.shared.setSimulatedScreenRecordingGranted(nil)

        // shortcutText formatting
        expect(
            module.shortcutText(in: statusCfg) == ShortcutSpec(key: "0", modifiers: [.control, .option, .command]).displayString,
            "shortcutText should format the default shortcut"
        )
        statusCfg.screenOCR.shortcut = .none
        expect(module.shortcutText(in: statusCfg) == nil, "shortcutText should be nil for .none")

        // Recent captures: newest first, capped at 10, clearable
        module.replaceRecentCaptures([])
        for idx in 0..<12 {
            module.appendRecent(OCRResult(text: "line \(idx)", qrPayloads: []))
        }
        expect(module.recentCaptures.count == ScreenOCRModule.maxRecentCaptures, "Recent captures should cap at 10")
        expect(module.recentCaptures.first?.text == "line 11", "Newest capture should be first")
        expect(module.recentCaptures.first?.lineCount == 1, "Single-line capture should report 1 line")
        module.clearRecentCaptures()
        expect(module.recentCaptures.isEmpty, "clearRecentCaptures should empty the session list")

        // Developer self-check lifecycle: renders the synthetic sample, runs the real
        // engine path off the main thread, and stores the result. Shortcut .none keeps
        // the global hotkey un-armed in the test process.
        var selfCheckCfg = ToolboxConfig()
        selfCheckCfg.screenOCR.enabled = true
        selfCheckCfg.screenOCR.shortcut = .none
        selfCheckCfg.screenOCR.detectQRCodes = true
        module.reload(with: selfCheckCfg)
        module.clearSelfCheckResults()
        expect(module.lastSelfCheck == nil, "clearSelfCheckResults must clear the stored result")
        module.runSelfCheck()
        expect(module.isRunningSelfCheck, "runSelfCheck must mark the check in flight")
        let selfCheckDeadline = Date().addingTimeInterval(10)
        while module.isRunningSelfCheck && Date() < selfCheckDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        expect(!module.isRunningSelfCheck, "runSelfCheck must finish within the deadline")
        expect(
            module.lastSelfCheck?.recognizedText.contains("Toolbox OCR self-check") == true,
            "Self-check must recognize the sample headline (got: \(module.lastSelfCheck?.recognizedText ?? "nil"))"
        )
        expect(
            module.lastSelfCheck?.qrPayloads.contains(ScreenOCREngine.selfCheckQRPayload) == true,
            "Self-check must decode the sample QR payload (got: \(module.lastSelfCheck?.qrPayloads ?? []))"
        )
        module.stop()

        // Developer pipeline test: report struct semantics, then a real full-screen
        // control run. Content-dependent stages (vision/output) may legitimately fail on
        // a machine without Screen Recording permission, so assert completion + launch,
        // never the recognition outcome.
        var reportProbe = OCRPipelineReport(
            kind: .fullScreen,
            stages: [
                OCRPipelineStage(id: "a", name: "A", status: .pass, detail: "ok"),
                OCRPipelineStage(id: "b", name: "B")
            ],
            startedAt: Date(),
            artifactPath: nil,
            outputPreview: nil
        )
        expect(!reportProbe.isComplete && !reportProbe.hasFailure, "Pending stage must block completion and not count as failure")
        reportProbe.stages[1].status = .fail
        expect(reportProbe.isComplete && reportProbe.hasFailure, "Fail stage must complete the report and flag failure")

        module.runPipelineTest(interactive: false)
        expect(module.isRunningPipelineTest, "runPipelineTest must mark the run in flight")
        let pipelineDeadline = Date().addingTimeInterval(20)
        while module.isRunningPipelineTest && Date() < pipelineDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        expect(!module.isRunningPipelineTest, "Pipeline test must finish within the deadline")
        if let report = module.pipelineReport {
            let stageSummary = report.stages.map { "\($0.id)=\(String(describing: $0.status))" }.joined(separator: ", ")
            expect(report.isComplete, "Pipeline report must resolve every stage (got: \(stageSummary))")
            let launch = report.stages.first { $0.id == "launch" }
            expect(launch?.status == .pass, "screencapture must launch in the pipeline test")
        } else {
            failures.append("Pipeline report missing after run")
        }
        module.cancelPipelineTest()
        module.clearPipelineReport()

        // Recognition loading toast: the slow-path threshold must exist and the
        // synchronous test hook must fire the scheduled upgrade without a timing race.
        // (Toasts themselves are suppressed under --self-test; this exercises the module
        // logic, not the panel.)
        expect(
            ScreenOCRModule.slowRecognitionToastDelay > 0 && ScreenOCRModule.slowRecognitionToastDelay <= 10,
            "slowRecognitionToastDelay must be a sane positive duration (got \(ScreenOCRModule.slowRecognitionToastDelay))"
        )
        expect(!module.recognitionToastSlowPathFired, "Slow-path toast flag must start false")
        module.fireRecognitionToastSlowPathForTesting()
        expect(!module.recognitionToastSlowPathFired, "Firing with no scheduled toast work item must be a no-op")

        // Stale temp sweep (launch hygiene): previous-session capture artifacts must be
        // removed, unrelated files must survive.
        let tempDir = FileManager.default.temporaryDirectory
        let staleURL = tempDir.appendingPathComponent("toolbox-ocr-selftest-sweep-\(UUID().uuidString).png")
        let keepURL = tempDir.appendingPathComponent("not-toolbox-selftest-\(UUID().uuidString).txt")
        try? Data([1]).write(to: staleURL)
        try? Data([1]).write(to: keepURL)
        ScreenOCRModule.sweepStaleTempFiles()
        expect(!FileManager.default.fileExists(atPath: staleURL.path), "sweepStaleTempFiles must remove stale toolbox-ocr-* artifacts")
        expect(FileManager.default.fileExists(atPath: keepURL.path), "sweepStaleTempFiles must leave unrelated files alone")
        try? FileManager.default.removeItem(at: keepURL)
    }
    static func testScreenOCREngineRecognition() {
        // 1. Pure formatting: top-to-bottom ordering, same-row grouping, line-break joining
        let lines = [
            RecognizedTextLine(text: "right", normalizedY: 0.80, normalizedX: 0.60, confidence: 0.9),
            RecognizedTextLine(text: "alpha", normalizedY: 0.90, normalizedX: 0.10, confidence: 0.9),
            RecognizedTextLine(text: "bottom", normalizedY: 0.20, normalizedX: 0.30, confidence: 0.9),
            RecognizedTextLine(text: "left", normalizedY: 0.805, normalizedX: 0.05, confidence: 0.9)
        ]
        let lineBreaks = ScreenOCREngine.formattedText(from: lines, preserveLineBreaks: true)
        expect(lineBreaks == "alpha\nleft right\nbottom", "formattedText top-to-bottom + same-row grouping mismatch: \(lineBreaks)")
        let joined = ScreenOCREngine.formattedText(from: lines, preserveLineBreaks: false)
        expect(joined == "alpha left right bottom", "formattedText with preserveLineBreaks=false must join rows with spaces: \(joined)")
        expect(ScreenOCREngine.formattedText(from: [], preserveLineBreaks: true) == "", "Empty input must format to an empty string")

        // 1b. Height-relative same-row tolerance: adjacent lines in a dense document must
        // stay separate rows even when their spacing is well under the fixed 2% fallback
        // (regression: the old image-height tolerance merged them in large selections).
        let denseLines = (0..<6).map { i in
            RecognizedTextLine(
                text: "line \(i)",
                normalizedY: 0.95 - 0.015 * CGFloat(i),
                normalizedX: 0.20,
                normalizedHeight: 0.015,
                confidence: 0.9
            )
        }
        let denseOut = ScreenOCREngine.formattedText(from: denseLines, preserveLineBreaks: true)
        let denseRowCount = denseOut.components(separatedBy: "\n").count
        expect(denseRowCount == 6, "Dense lines (spacing 0.015, height 0.015) must stay 6 rows (got \(denseRowCount): \(denseOut.replacingOccurrences(of: "\n", with: " | ")))" )

        // Same visual line: two columns whose origins differ by less than half the line
        // height share one row and are joined left-to-right.
        let columnLines = [
            RecognizedTextLine(text: "colA", normalizedY: 0.800, normalizedX: 0.10, normalizedHeight: 0.015, confidence: 0.9),
            RecognizedTextLine(text: "colB", normalizedY: 0.806, normalizedX: 0.55, normalizedHeight: 0.015, confidence: 0.9)
        ]
        expect(
            ScreenOCREngine.formattedText(from: columnLines, preserveLineBreaks: true) == "colA colB",
            "Columns within half a line height must share one row"
        )

        // Paragraph gaps: a vertical gap wider than one median line height becomes a blank
        // line (line-breaks mode only); gaps exactly one height stay inside the paragraph.
        let paraLines = [
            RecognizedTextLine(text: "para one A", normalizedY: 0.94, normalizedX: 0.10, normalizedHeight: 0.02, confidence: 0.9),
            RecognizedTextLine(text: "para one B", normalizedY: 0.90, normalizedX: 0.10, normalizedHeight: 0.02, confidence: 0.9),
            RecognizedTextLine(text: "para two", normalizedY: 0.80, normalizedX: 0.10, normalizedHeight: 0.02, confidence: 0.9)
        ]
        let paraOut = ScreenOCREngine.formattedText(from: paraLines, preserveLineBreaks: true)
        expect(paraOut == "para one A\npara one B\n\npara two", "Paragraph gap must add a blank line only for the wide gap (got: \(paraOut.debugDescription))")
        let paraJoined = ScreenOCREngine.formattedText(from: paraLines, preserveLineBreaks: false)
        expect(paraJoined == "para one A para one B para two", "preserveLineBreaks=false must never emit blank lines (got: \(paraJoined.debugDescription))")

        // Textual paragraph break: Vision emitted a blank line inside the observation.
        let blankParaLines = [
            RecognizedTextLine(text: "first", normalizedY: 0.90, normalizedX: 0.10, normalizedHeight: 0.02, confidence: 0.9),
            RecognizedTextLine(text: "second", normalizedY: 0.86, normalizedX: 0.10, normalizedHeight: 0.02, confidence: 0.9, hadBlankBefore: true)
        ]
        expect(
            ScreenOCREngine.formattedText(from: blankParaLines, preserveLineBreaks: true) == "first\n\nsecond",
            "hadBlankBefore must re-emit the paragraph break"
        )

        // Unknown heights (legacy/test lines) must fall back to the fixed 2% tolerance.
        expect(
            ScreenOCREngine.sameRowTolerance(for: [RecognizedTextLine(text: "a", normalizedY: 0.5, normalizedX: 0.1, confidence: 0.9)]) == ScreenOCREngine.sameRowYtolerance,
            "sameRowTolerance without heights must fall back to sameRowYtolerance"
        )

        // 2. Pure text + QR combination
        expect(ScreenOCREngine.combinedOutput(text: "", qrPayloads: []) == "", "Empty text + empty QR must produce empty output")
        expect(ScreenOCREngine.combinedOutput(text: "  hello ", qrPayloads: []) == "hello", "Text-only output should be trimmed")
        expect(
            ScreenOCREngine.combinedOutput(text: "", qrPayloads: ["https://toolbox.dev", "https://toolbox.dev", " "]) == "https://toolbox.dev",
            "QR-only output should trim and dedupe payloads"
        )
        expect(
            ScreenOCREngine.combinedOutput(text: "hello", qrPayloads: ["https://x.dev", "https://y.dev"]) == "hello\nhttps://x.dev\nhttps://y.dev",
            "Combined text + QR output mismatch"
        )

        // 3. OCRResult helpers
        let multiLine = OCRResult(text: "A\nB\n\nC", qrPayloads: [])
        expect(multiLine.lineCount == 3, "lineCount should ignore blank lines (got \(multiLine.lineCount))")
        expect(multiLine.toastSummary == "Copied 3 lines", "toastSummary for multi-line text mismatch: \(multiLine.toastSummary)")
        let singleLine = OCRResult(text: "one", qrPayloads: [])
        expect(singleLine.toastSummary == "Copied 1 line", "toastSummary for single line mismatch: \(singleLine.toastSummary)")
        let qrOnly = OCRResult(text: "", qrPayloads: ["https://a.dev", "https://b.dev"])
        expect(qrOnly.toastSummary == "Copied 2 QR codes", "QR toastSummary mismatch: \(qrOnly.toastSummary)")
        expect(qrOnly.clipboardString == "https://a.dev\nhttps://b.dev", "QR-only clipboardString mismatch")
        expect(OCRResult(text: "  ", qrPayloads: []).isEmpty, "Whitespace-only result must count as empty")

        // 4. Small-region upscaling (spec: heights < 32 px get a 2x render)
        if let small = Self.drawTestImage(width: 120, height: 20, lines: ["tiny"], fontSize: 12) {
            let prepared = ScreenOCREngine.prepareImage(small)
            expect(prepared.width == 240 && prepared.height == 40, "prepareImage must upscale sub-32px images 2x (got \(prepared.width)x\(prepared.height))")
        } else {
            failures.append("Could not render small test bitmap")
        }
        if let normal = Self.drawTestImage(width: 400, height: 200, lines: ["normal"], fontSize: 40) {
            expect(ScreenOCREngine.prepareImage(normal) === normal, "prepareImage must leave >= 32px images untouched")
        }

        // 5. Real on-device Vision OCR over an offscreen-rendered bitmap
        if let image = Self.drawTestImage(
            width: 900,
            height: 300,
            lines: ["Toolbox Vision OCR 42", "second line here", "third line here"],
            fontSize: 64
        ) {
            let result = ScreenOCREngine.recognize(in: image, preserveLineBreaks: true, detectBarcodes: false)
            expect(result.text.contains("Toolbox Vision OCR 42"), "Vision OCR must recognize the rendered headline (got: \(result.text))")
            expect(result.text.contains("second line here"), "Vision OCR must recognize the second line (got: \(result.text))")
            expect(result.lineCount == 3, "Vision OCR should produce 3 lines (got: \(result.lineCount): \(result.text))")
            expect(!result.text.contains("third line here") || result.lineCount == 3, "Recognized output should stay on 3 lines")

            let joinedResult = ScreenOCREngine.recognize(in: image, preserveLineBreaks: false, detectBarcodes: false)
            expect(
                !joinedResult.text.contains("\n") && joinedResult.text.contains("Toolbox Vision OCR 42"),
                "preserveLineBreaks=false must join lines with spaces (got: \(joinedResult.text))"
            )

            // Empty image (blank white bitmap) must recognize as empty, not crash — and a
            // bright blank is NOT the near-black permission signature.
            if let blank = Self.drawTestImage(width: 300, height: 200, lines: [""], fontSize: 40) {
                let blankResult = ScreenOCREngine.recognize(in: blank, preserveLineBreaks: true, detectBarcodes: true)
                expect(blankResult.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Blank image must produce no text (got: \(blankResult.text))")
                expect(blankResult.isEmpty, "Blank image must produce an empty result")
                expect(!blankResult.looksBlank, "Bright blank image must not flag looksBlank")
            }

            // A near-black image is the classic Screen Recording permission failure
            // signature: empty result + looksBlank must both be true.
            if let black = Self.drawTestImage(width: 300, height: 200, lines: [""], fontSize: 40, background: .black) {
                let blackResult = ScreenOCREngine.recognize(in: black, preserveLineBreaks: true, detectBarcodes: true)
                expect(blackResult.isEmpty, "Black image must produce an empty result")
                expect(blackResult.looksBlank, "Near-black image must flag looksBlank")
            }
        } else {
            failures.append("Could not render offscreen OCR test bitmap")
        }

        // 6. Missing / cancelled capture file handling
        let missingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("toolbox-ocr-selftest-missing-\(UUID().uuidString).png")
        let cancelled = ScreenOCREngine.loadCapturedImage(at: missingURL)
        expect(cancelled.kind == .cancelled && cancelled.image == nil, "Missing capture file must map to .cancelled")
        expect(
            ScreenOCREngine.recognizeFile(at: missingURL, preserveLineBreaks: true, detectBarcodes: true) == nil,
            "recognizeFile on a missing file must return nil (clean Esc cancellation)"
        )

        // 7. Full file round-trip: render -> PNG on disk -> loadCapturedImage -> recognizeFile
        if let image = Self.drawTestImage(width: 700, height: 200, lines: ["toolbox file round trip"], fontSize: 56) {
            let rep = NSBitmapImageRep(cgImage: image)
            let fileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("toolbox-ocr-selftest-\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: fileURL) }
            guard let pngData = rep.representation(using: .png, properties: [:]) else {
                failures.append("Could not encode test bitmap as PNG")
                return
            }
            do {
                try pngData.write(to: fileURL)
            } catch {
                failures.append("Could not write test PNG: \(error)")
                return
            }

            let loaded = ScreenOCREngine.loadCapturedImage(at: fileURL)
            expect(loaded.kind == .loaded && loaded.image != nil, "Valid capture PNG must map to .loaded")

            let fileResult = ScreenOCREngine.recognizeFile(
                at: fileURL,
                preserveLineBreaks: true,
                detectBarcodes: true
            )
            expect(fileResult?.text.contains("toolbox file round trip") == true, "recognizeFile must OCR the on-disk capture (got: \(fileResult?.text ?? "nil"))")
        } else {
            failures.append("Could not build round-trip test bitmap")
        }

        // 8. End-to-end QR/barcode path: generate a real QR code (CoreImage) and decode
        // it with Vision's VNDetectBarcodesRequest. Previously only the pure
        // combinedOutput helper was tested, never the barcode request itself.
        if let qr = ScreenOCREngine.qrCodeImage(payload: "https://toolbox.dev/self-test", targetSize: 240) {
            if let framed = Self.frameImage(qr, in: 320, margin: 16) {
                let qrResult = ScreenOCREngine.recognize(in: framed, preserveLineBreaks: true, detectBarcodes: true)
                expect(
                    qrResult.qrPayloads.contains("https://toolbox.dev/self-test"),
                    "Vision must decode the generated QR code (got: \(qrResult.qrPayloads))"
                )
                expect(
                    qrResult.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "QR-only bitmap must not produce spurious text lines (got: \(qrResult.text))"
                )
            } else {
                failures.append("Could not frame QR test bitmap")
            }
        } else {
            failures.append("CoreImage could not generate the QR test code")
        }

        // 9. Developer self-check sample: the exact image the Developer Tools button
        // renders must round-trip through the engine (3 text lines + 1 QR payload).
        if let sample = ScreenOCREngine.makeSelfCheckSample() {
            let sampleResult = ScreenOCREngine.recognize(
                in: ScreenOCREngine.prepareImage(sample),
                preserveLineBreaks: true,
                detectBarcodes: true
            )
            expect(
                sampleResult.text.contains("Toolbox OCR self-check"),
                "Self-check sample text must be recognized (got: \(sampleResult.text))"
            )
            expect(
                sampleResult.qrPayloads.contains(ScreenOCREngine.selfCheckQRPayload),
                "Self-check sample QR must be decoded (got: \(sampleResult.qrPayloads))"
            )
        } else {
            failures.append("Could not render the developer self-check sample")
        }

        // 10. Transparent images must not false-positive as uniform black.
        if let srgb = CGColorSpace(name: CGColorSpace.sRGB),
           let transparentCtx = CGContext(
               data: nil,
               width: 64,
               height: 64,
               bitsPerComponent: 8,
               bytesPerRow: 0,
               space: srgb,
               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
           ),
           let transparentImage = transparentCtx.makeImage() {
            expect(
                !ScreenOCREngine.imageLooksBlank(transparentImage),
                "Transparent image must not trip the uniform-black permission gate"
            )
        }
    }

    /// Centers `image` on a white `size`×`size` bitmap with a `margin` quiet zone.
    static func frameImage(_ image: CGImage, in size: Int, margin: Int) -> CGImage? {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep, let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: size, height: size).fill()
        let inner = CGFloat(size) - CGFloat(margin) * 2
        let nsImage = NSImage(cgImage: image, size: NSSize(width: inner, height: inner))
        nsImage.draw(in: NSRect(x: CGFloat(margin), y: CGFloat(margin), width: inner, height: inner))
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }

    /// Renders high-contrast text lines into an offscreen bitmap for engine tests.
    static func drawTestImage(width: Int, height: Int, lines: [String], fontSize: CGFloat, background: NSColor = .white) -> CGImage? {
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
        guard let rep, let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        background.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: NSColor.black
        ]
        let lineHeight = fontSize * 1.7
        for (idx, line) in lines.enumerated() where !line.isEmpty {
            let y = CGFloat(height) - lineHeight * CGFloat(idx + 1) + fontSize * 0.25
            (line as NSString).draw(at: NSPoint(x: CGFloat(width) * 0.1, y: y), withAttributes: attributes)
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }
}
