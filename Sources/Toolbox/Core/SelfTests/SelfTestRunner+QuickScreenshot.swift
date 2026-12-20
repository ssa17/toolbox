import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testQuickScreenshotConfigAndMigration() {
        let defaults = ToolboxConfig()
        expect(defaults.schemaVersion == 22, "ToolboxConfig schemaVersion must be 22")
        expect(!defaults.quickScreenshot.enabled, "QuickScreenshot must default to disabled")
        expect(
            defaults.quickScreenshot.shortcut == ShortcutSpec(key: "5", modifiers: [.control, .option, .command]),
            "QuickScreenshot default shortcut must be ⌃ ⌥ ⌘ 5"
        )
        expect(defaults.quickScreenshot.openEditorAfterCapture, "openEditorAfterCapture must default to true")
        expect(defaults.quickScreenshot.closeEditorAfterCopy, "closeEditorAfterCopy must default to true")
        expect(!defaults.quickScreenshot.omitWindowShadow, "omitWindowShadow must default to false")
        expect(defaults.quickScreenshot.defaultRedactMode == .pixelate, "defaultRedactMode must default to .pixelate")
        expect(defaults.quickScreenshot.defaultTool == .arrow, "defaultTool must default to .arrow")
        expect(defaults.quickScreenshot.lastUsedTool == .arrow, "lastUsedTool must default to .arrow")
        expect(defaults.quickScreenshot.rememberLastToolSettings, "rememberLastToolSettings must default to true")
        expect(defaults.quickScreenshot.toolPresets.highlighter.color == .yellow, "Highlighter preset must default to yellow")
        expect(defaults.quickScreenshot.toolPresets.step.color == .white, "Number preset must default to white")
        expect(defaults.quickScreenshot.toolPresets.text.color == .black, "Text preset must default to black")
        expect(defaults.quickScreenshot.toolPresets.text.backgroundStyle == .filled, "Text preset background must default to .filled (pill)")
        expect(defaults.quickScreenshot.toolPresets.text.cornerRadius == .rounded, "Text preset cornerRadius must default to .rounded")
        expect(defaults.quickScreenshot.toolPresets.redact.style == .pixelate, "Redact preset must default to pixelate")
        expect(defaults.quickScreenshot.toolPresets.redact.strength == .medium, "Redact strength must default to medium")
        expect(defaults.quickScreenshot.toolPresets.redact.solidColor == .black, "Redact solid color must default to black")
        expect(!defaults.quickScreenshot.toolPresets.beautify.enabled, "Beautify must default to disabled")
        expect(defaults.quickScreenshot.defaultSaveDirectory == "~/Desktop", "defaultSaveDirectory must default to ~/Desktop")
        expect(defaults.quickScreenshot.saveFormat == .png, "saveFormat must default to .png")
        expect(abs(defaults.quickScreenshot.jpegQuality - 0.9) < 0.001, "jpegQuality must default to 0.9")
        expect(defaults.quickScreenshot.showToast, "showToast must default to true")
        expect(
            defaults.general.menuBarModuleOrder.contains("quick_screenshot"),
            "defaultMenuBarModuleOrder must include quick_screenshot"
        )

        var custom = ToolboxConfig()
        custom.quickScreenshot.enabled = true
        custom.quickScreenshot.shortcut = ShortcutSpec(key: "6", modifiers: [.control, .option, .command])
        custom.quickScreenshot.openEditorAfterCapture = false
        custom.quickScreenshot.closeEditorAfterCopy = false
        custom.quickScreenshot.omitWindowShadow = true
        custom.quickScreenshot.defaultRedactMode = .blur
        expect(custom.quickScreenshot.toolPresets.redact.style == .blur, "defaultRedactMode didSet must sync toolPresets.redact.style")
        custom.quickScreenshot.toolPresets.redact.style = .smartErase
        expect(custom.quickScreenshot.defaultRedactMode == .smartErase, "toolPresets.redact.style didSet must sync defaultRedactMode")
        custom.quickScreenshot.defaultTool = .lastUsed
        custom.quickScreenshot.lastUsedTool = .redact
        expect(custom.quickScreenshot.resolvedStartingTool() == .redact, "resolvedStartingTool must return lastUsedTool when .lastUsed")
        custom.quickScreenshot.rememberLastToolSettings = false
        custom.quickScreenshot.toolPresets.arrow.style = .tapered
        custom.quickScreenshot.toolPresets.arrow.dashStyle = .dashed
        custom.quickScreenshot.toolPresets.highlighter.mode = .box
        custom.quickScreenshot.toolPresets.text.cornerRadius = .large
        custom.quickScreenshot.toolPresets.beautify = BeautifyConfig(enabled: true, backdrop: .sunset, padding: 24, cornerRadius: 12, shadowEnabled: true)
        custom.quickScreenshot.defaultSaveDirectory = "~/Pictures/Screenshots"
        custom.quickScreenshot.saveFormat = .jpeg
        custom.quickScreenshot.jpegQuality = 0.75
        custom.quickScreenshot.showToast = false

        if let data = try? JSONEncoder().encode(custom),
           let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(decoded.quickScreenshot == custom.quickScreenshot, "QuickScreenshotConfig Codable round-trip mismatch")
            expect(decoded.schemaVersion == 22, "Encoded QuickScreenshot config must preserve schemaVersion 22")
        } else {
            failures.append("QuickScreenshotConfig Codable encode/decode failed")
        }

        let legacyV17 = "{\"schemaVersion\": 17, \"general\": {\"appEnabled\": true}}"
        if let data = legacyV17.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(migrated.schemaVersion == 22, "v17 config must upgrade to schemaVersion 22")
            expect(migrated.quickScreenshot == QuickScreenshotConfig(), "Migrated quickScreenshot must equal defaults")
        } else {
            failures.append("Failed to decode legacy v17 config")
        }

        let partialJSON = """
        {"schemaVersion": 18, "quickScreenshot": {"enabled": true, "defaultRedactMode": "solid_black", "jpegQuality": 2.5, "defaultSaveDirectory": "   "}}
        """
        if let data = partialJSON.data(using: .utf8),
           let decodedPartial = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(decodedPartial.quickScreenshot.enabled, "Partial quickScreenshot.enabled must decode")
            expect(decodedPartial.quickScreenshot.defaultRedactMode == .solidBlack, "Legacy defaultRedactMode must decode")
            expect(decodedPartial.quickScreenshot.toolPresets.redact.style == .solidBlack, "Legacy defaultRedactMode must migrate into toolPresets.redact.style")
            expect(decodedPartial.quickScreenshot.jpegQuality == 1.0, "Out-of-range jpegQuality must clamp to 1.0")
            expect(decodedPartial.quickScreenshot.defaultSaveDirectory == "~/Desktop", "Blank defaultSaveDirectory must fall back to ~/Desktop")
            expect(decodedPartial.quickScreenshot.saveFormat == .png, "Omitted saveFormat must default to .png")
        } else {
            failures.append("Partial QuickScreenshotConfig JSON decode failed")
        }
    }
    static func makeSyntheticScreenshotImage(width: Int = 400, height: Int = 300) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        // Paint top-left half blue, bottom-right half green, with a bright white band across the middle
        ctx.setFillColor(CGColor(srgbRed: 0.15, green: 0.45, blue: 0.90, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.80, blue: 0.20, alpha: 1.0))
        ctx.fill(CGRect(x: 40, y: 60, width: 160, height: 120))
        ctx.setFillColor(CGColor(srgbRed: 0.10, green: 0.82, blue: 0.45, alpha: 1.0))
        ctx.fill(CGRect(x: 220, y: 40, width: 140, height: 180))
        return ctx.makeImage()
    }
    static func testQuickScreenshotAnnotationModelUndoRedoAndCoordinates() {
        guard let image = makeSyntheticScreenshotImage(width: 1600, height: 1200) else {
            failures.append("Could not create synthetic image for QuickScreenshot model tests")
            return
        }

        // Non-1.0 scale Retina coordinate mapper test (1600x1200 image rendered into 800x600 view rect offset at (20, 40))
        let mapper = CanvasCoordinateMapper(
            imageSize: CGSize(width: 1600, height: 1200),
            renderedImageRect: CGRect(x: 20, y: 40, width: 800, height: 600)
        )
        let mappedPx = mapper.viewPointToImagePixel(CGPoint(x: 420, y: 340))
        expect(abs(mappedPx.x - 800) < 0.01 && abs(mappedPx.y - 600) < 0.01, "Non-1.0 scale center mapping failed: \(mappedPx)")
        let roundTripView = mapper.imagePixelToViewPoint(mappedPx)
        expect(abs(roundTripView.x - 420) < 0.01 && abs(roundTripView.y - 340) < 0.01, "Coordinate round-trip mismatch: \(roundTripView)")
        let mappedRect = mapper.viewRectToImagePixel(CGRect(x: 120, y: 140, width: 200, height: 150))
        expect(mappedRect == CGRect(x: 200, y: 200, width: 400, height: 300), "Non-1.0 scale rect mapping failed: \(mappedRect)")

        let session = ScreenshotEditorSession(image: image, defaultRedactStyle: .solidBlack)
        expect(!session.canUndo && !session.canRedo && !session.hasUnexportedChanges, "Fresh editor session must be clean")

        // Auto-increment step counter 1, 2, 3
        let s1 = session.addStepBadge(at: CGPoint(x: 100, y: 100))
        let s2 = session.addStepBadge(at: CGPoint(x: 200, y: 150))
        let s3 = session.addStepBadge(at: CGPoint(x: 300, y: 200))
        expect(s1.stepNumber == 1 && s2.stepNumber == 2 && s3.stepNumber == 3, "Step badges must auto-increment 1, 2, 3")
        expect(session.annotations.count == 3 && session.canUndo && session.hasUnexportedChanges, "Adding annotations must mark session dirty and undoable")

        // Move & delete + multi-step Undo / Redo
        session.moveAnnotation(id: s2.id, by: CGSize(width: 40, height: -20))
        expect(session.annotations[1].startPoint == CGPoint(x: 240, y: 130), "moveAnnotation must translate step point")

        session.deleteAnnotation(id: s1.id)
        expect(session.annotations.count == 2, "deleteAnnotation must remove item")

        session.undo() // restores s1
        expect(session.annotations.count == 3, "Undo delete must restore item")
        session.undo() // undoes move
        expect(session.annotations[1].startPoint == CGPoint(x: 200, y: 150), "Undo move must restore original point")
        session.undo() // removes s3 and restores nextStepNumber == 3
        expect(session.annotations.count == 2 && session.nextStepNumber == 3, "Undo step must restore nextStepNumber")
        session.redo()
        expect(session.annotations.count == 3 && session.nextStepNumber == 4, "Redo step must advance nextStepNumber")

        // Undo everything -> clean state
        while session.canUndo {
            session.undo()
        }
        expect(session.annotations.isEmpty && !session.hasUnexportedChanges && session.canRedo, "Undoing all edits must restore clean state")

        // New text callout starts empty and auto-discards cleanly if left blank without polluting undo history
        let emptyCallout = session.beginTextCallout(at: CGPoint(x: 90, y: 90))
        expect(emptyCallout.text.isEmpty, "New text callout must start with empty string instead of 'Note'")
        expect(session.editingTextAnnotationID == emptyCallout.id, "beginTextCallout must focus editingTextAnnotationID")
        session.finishTextEditing()
        expect(session.annotations.isEmpty && !session.hasUnexportedChanges, "Finishing blank new text callout must discard it cleanly without dirtying session")
        session.undo()
        expect(session.annotations.isEmpty, "Discarding blank new text callout must not leave bogus undo state")

        // Coalesced text callout undo: 30 keystrokes on a newly created callout must undo in 1 step
        let t1 = session.beginTextCallout(at: CGPoint(x: 120, y: 120), initialText: "")
        var typed = ""
        for i in 1...30 {
            typed.append(Character(UnicodeScalar(65 + (i % 26))!))
            session.updateTextAnnotation(id: t1.id, text: typed)
        }
        expect(session.annotations.last?.text == typed, "Text callout should hold final 30-char string")
        session.undo()
        expect(!session.annotations.contains(where: { $0.id == t1.id }), "Single undo after 30 keystrokes on new text callout must remove callout in 1 step")

        // Coalesced text re-edit undo: 15 keystrokes during beginEditingTextAnnotation -> finishTextEditing -> 1 undo step
        let t2 = session.beginTextCallout(at: CGPoint(x: 160, y: 200), initialText: "Initial")
        session.finishTextEditing()
        session.beginEditingTextAnnotation(id: t2.id)
        var editedText = "Initial"
        for i in 1...15 {
            editedText.append("\(i % 10)")
            session.updateTextAnnotation(id: t2.id, text: editedText)
        }
        session.finishTextEditing()
        expect(session.annotations.first(where: { $0.id == t2.id })?.text == editedText, "Re-edited text callout should hold updated string")
        session.undo()
        expect(session.annotations.first(where: { $0.id == t2.id })?.text == "Initial", "Single undo after re-edit must restore pre-edit text")

        // State-based hasUnexportedChanges relative to lastExportedState
        session.markExported()
        expect(!session.hasUnexportedChanges, "markExported must clear hasUnexportedChanges")
        session.addStepBadge(at: CGPoint(x: 240, y: 260))
        expect(session.hasUnexportedChanges, "Adding annotation after export must mark hasUnexportedChanges = true")
        session.undo()
        expect(!session.hasUnexportedChanges, "Undoing back to last exported state must clear hasUnexportedChanges")
        session.undo()
        expect(session.hasUnexportedChanges, "Undoing past last exported state must mark hasUnexportedChanges = true")

        // Action-letter shortcuts must all be unique and round-trip cleanly
        let keys = ScreenshotTool.allCases.map { $0.shortcutKey.lowercased() }
        expect(Set(keys).count == ScreenshotTool.allCases.count, "All ScreenshotTool shortcut keys must be unique: \(keys)")
        expect(ScreenshotTool.tool(forKeyCharacter: "s") == .select, "S must map to Select")
        expect(ScreenshotTool.tool(forKeyCharacter: "a") == .arrow, "A must map to Arrow")
        expect(ScreenshotTool.tool(forKeyCharacter: "r") == .rectangle, "R must map to Rect")
        expect(ScreenshotTool.tool(forKeyCharacter: "e") == .ellipse, "E must map to Ellipse")
        expect(ScreenshotTool.tool(forKeyCharacter: "h") == .highlighter, "H must map to Highlight")
        expect(ScreenshotTool.tool(forKeyCharacter: "t") == .text, "T must map to Text")
        expect(ScreenshotTool.tool(forKeyCharacter: "n") == .step, "N must map to Number")
        expect(ScreenshotTool.tool(forKeyCharacter: "x") == .redact, "X must map to Redact")
        expect(ScreenshotTool.tool(forKeyCharacter: "c") == .crop, "C must map to Crop")

        // Updating color/stroke while an annotation is selected must update that annotation and undo cleanly
        let rectItem = session.addAnnotation(
            AnnotationItem(kind: .rectangle, rect: CGRect(x: 50, y: 50, width: 100, height: 80), color: .red, strokeWidth: 4),
            selectAfterAdd: true
        )
        session.updateColorForExistingSelectionOrTool(.green)
        session.updateStrokeWidthForExistingSelectionOrTool(11)
        expect(session.annotations.first(where: { $0.id == rectItem.id })?.color == .green, "Selected annotation color must update")
        expect(session.annotations.first(where: { $0.id == rectItem.id })?.strokeWidth == 11, "Selected annotation strokeWidth must update")
        session.undo()
        expect(session.annotations.first(where: { $0.id == rectItem.id })?.strokeWidth == 4, "Undo must restore strokeWidth")

        // Switching tools must clear selectedAnnotationID so the contextual menu updates immediately
        _ = session.addAnnotation(
            AnnotationItem(kind: .arrow, startPoint: CGPoint(x: 20, y: 20), endPoint: CGPoint(x: 120, y: 60), color: .red),
            selectAfterAdd: true
        )
        expect(session.selectedAnnotationID != nil, "Adding arrow selects it")
        session.selectTool(.redact)
        expect(session.activeTool == .redact && session.selectedAnnotationID == nil,
               "Switching to .redact must clear selectedAnnotationID so Redact options appear immediately")
        _ = session.addAnnotation(
            AnnotationItem(kind: .redact, rect: CGRect(x: 30, y: 90, width: 90, height: 30), redactStyle: .blur),
            selectAfterAdd: true
        )
        session.selectTool(.arrow)
        expect(session.activeTool == .arrow && session.selectedAnnotationID == nil,
               "Switching to .arrow must clear selectedAnnotationID so Color/Stroke options appear immediately")

        // Undo must restore the tool that performed the undone action so the user can retry cleanly
        let toolUndoSession = ScreenshotEditorSession(image: image, defaultRedactStyle: .solidBlack)
        toolUndoSession.activeTool = .redact
        let redactForToolTest = toolUndoSession.addAnnotation(
            AnnotationItem(kind: .redact, rect: CGRect(x: 40, y: 40, width: 80, height: 30), redactStyle: .solidBlack)
        )
        toolUndoSession.activeTool = .select
        toolUndoSession.undo()
        expect(toolUndoSession.activeTool == .redact && !toolUndoSession.annotations.contains(where: { $0.id == redactForToolTest.id }),
               "Undo must restore activeTool (.redact) from before the undone action")
        toolUndoSession.redo()
        expect(toolUndoSession.annotations.contains(where: { $0.id == redactForToolTest.id }),
               "Redo must restore redaction annotation")

        // Deleting a step badge resets nextStepNumber cleanly, while Undo restores original sequence
        let stepSeqSession = ScreenshotEditorSession(image: image, defaultRedactStyle: .solidBlack)
        _ = stepSeqSession.addStepBadge(at: CGPoint(x: 80, y: 80))
        _ = stepSeqSession.addStepBadge(at: CGPoint(x: 160, y: 80))
        let step3 = stepSeqSession.addStepBadge(at: CGPoint(x: 240, y: 80))
        stepSeqSession.deleteAnnotation(id: step3.id)
        expect(stepSeqSession.nextStepNumber == 3, "Deleting highest step badge must reset nextStepNumber to 3")
        stepSeqSession.undo()
        expect(stepSeqSession.annotations.count == 3 && stepSeqSession.nextStepNumber == 4,
               "Undo after deleting step badge must restore [1, 2, 3] and nextStepNumber == 4")

        // Hollow rectangle/ellipse hit-testing targets borders, while redact targets filled interior
        let hollowRect = AnnotationItem(kind: .rectangle, rect: CGRect(x: 100, y: 100, width: 200, height: 140), strokeWidth: 4)
        expect(hollowRect.contains(pixelPoint: CGPoint(x: 100, y: 150)), "Rectangle border must hit-test true")
        expect(!hollowRect.contains(pixelPoint: CGPoint(x: 200, y: 170)), "Hollow rectangle interior center must hit-test false")

        let hollowEllipse = AnnotationItem(kind: .ellipse, rect: CGRect(x: 100, y: 100, width: 200, height: 140), strokeWidth: 4)
        expect(hollowEllipse.contains(pixelPoint: CGPoint(x: 200, y: 100)), "Ellipse perimeter must hit-test true")
        expect(!hollowEllipse.contains(pixelPoint: CGPoint(x: 200, y: 170)), "Hollow ellipse interior center must hit-test false")

        let redactHitItem = AnnotationItem(kind: .redact, rect: CGRect(x: 100, y: 100, width: 120, height: 40), redactStyle: .blur)
        expect(redactHitItem.contains(pixelPoint: CGPoint(x: 150, y: 120), directEditMode: true), "Redact filled interior must hit-test true")
        expect(!redactHitItem.contains(pixelPoint: CGPoint(x: 95, y: 120), directEditMode: true), "Point 5px outside redact in directEditMode must hit-test false")

        // Filled shapes & Box highlighter hit-test interiors
        let solidRectHit = AnnotationItem(kind: .rectangle, rect: CGRect(x: 100, y: 100, width: 200, height: 140), fillStyle: .solid)
        expect(solidRectHit.contains(pixelPoint: CGPoint(x: 200, y: 170)), "Solid filled rectangle interior must hit-test true")
        let boxHLHit = AnnotationItem(kind: .highlighter, rect: CGRect(x: 100, y: 100, width: 180, height: 40), highlighterMode: .box)
        expect(boxHLHit.contains(pixelPoint: CGPoint(x: 180, y: 120)), "Box highlighter interior must hit-test true")

        // Per-tool independent presets, duplicate, nudge, reorder, step reset, beautify undo/redo
        let presetSession = ScreenshotEditorSession(image: image, config: QuickScreenshotConfig())
        presetSession.selectTool(.highlighter)
        expect(presetSession.selectedColor == .yellow, "Highlighter tool must default to yellow independently")
        presetSession.updateColorForExistingSelectionOrTool(.green)
        presetSession.selectTool(.arrow)
        expect(presetSession.selectedColor == .red, "Changing highlighter color must not change arrow default color")

        let a1 = presetSession.addAnnotation(
            AnnotationItem(kind: .rectangle, rect: CGRect(x: 80, y: 80, width: 100, height: 60), color: .blue),
            selectAfterAdd: true
        )
        let dup = presetSession.duplicateSelected()
        expect(dup != nil && presetSession.annotations.count == 2, "duplicateSelected must clone selected annotation")
        if let dup {
            presetSession.nudgeSelected(dx: 10, dy: -5)
            expect(presetSession.annotations.last?.rect.origin == CGPoint(x: dup.rect.origin.x + 10, y: dup.rect.origin.y - 5),
                   "nudgeSelected must translate selected annotation")
            presetSession.sendSelectedToBack()
            expect(presetSession.annotations.first?.id == dup.id, "sendSelectedToBack must move item to index 0")
            presetSession.bringSelectedToFront()
            expect(presetSession.annotations.last?.id == dup.id && presetSession.annotations.first?.id == a1.id,
                   "bringSelectedToFront must move item to top")
        }
        presetSession.setNextStepNumber(5)
        let s5 = presetSession.addStepBadge(at: CGPoint(x: 300, y: 300))
        expect(s5.stepNumber == 5 && presetSession.nextStepNumber == 6, "setNextStepNumber must control next badge")
        presetSession.resetStepNumber()
        expect(presetSession.nextStepNumber == 1, "resetStepNumber must reset counter to 1")
        presetSession.updateBeautify {
            $0.enabled = true
            $0.backdrop = .sunset
            $0.padding = 48
        }
        expect(presetSession.beautify.enabled && presetSession.hasUnexportedChanges, "Beautify update must mark session dirty")
        presetSession.undo()
        expect(!presetSession.beautify.enabled, "Undo must revert Beautify change")

        // Text corner rounding preset + anchored zoom up to 6.0x
        let txt = presetSession.beginTextCallout(at: CGPoint(x: 200, y: 200), initialText: "Zoom & Pill")
        presetSession.finishTextEditing()
        presetSession.selectedAnnotationID = txt.id
        presetSession.updateTextCornerRadius(.large)
        expect(presetSession.annotations.first(where: { $0.id == txt.id })?.textCornerRadius == .large,
               "updateTextCornerRadius must update selected text callout rounding")
        presetSession.setZoomAnchored(to: 5.5, anchorViewPoint: CGPoint(x: 320, y: 240), viewportSize: CGSize(width: 800, height: 600), fitScale: 1.0)
        if case .custom(let zoomFactor) = presetSession.zoomMode {
            expect(abs(zoomFactor - 5.5) < 0.01, "setZoomAnchored must support zooming past 4x up to 6x (got \(zoomFactor))")
        } else {
            failures.append("setZoomAnchored must switch zoomMode to .custom")
        }
        presetSession.setZoomAnchored(to: 12.0, anchorViewPoint: CGPoint(x: 320, y: 240), viewportSize: CGSize(width: 800, height: 600), fitScale: 1.0)
        if case .custom(let clampedZoom) = presetSession.zoomMode {
            expect(abs(clampedZoom - 6.0) < 0.01, "setZoomAnchored must clamp at 6.0x (got \(clampedZoom))")
        }

        // Unified text layout metrics: sleek pill height, zero single-line wrapping at 120pt, clamped custom padding
        let sleekPill = AnnotationItem(
            kind: .text,
            startPoint: CGPoint(x: 100, y: 100),
            color: .black,
            text: "API Response",
            textFontSize: 22,
            textBackgroundStyle: .filled,
            textWeightStyle: .semibold,
            textCornerRadius: .large
        ).textLayout()
        expect(sleekPill.pillRect.height <= 37, "Default 22pt text pill should stay sleek without excess height (got \(sleekPill.pillRect.height))")

        let giantLine = AnnotationItem(
            kind: .text,
            startPoint: .zero,
            color: .black,
            text: "Very Long Headline Text Example",
            textFontSize: 120,
            textBackgroundStyle: .filled,
            textWeightStyle: .semibold,
            textCornerRadius: .rounded
        ).textLayout()
        expect(giantLine.textSize.height < 180 && giantLine.textSize.width > 1200,
               "120pt long single-line text must never wrap (got \(giantLine.textSize))")
        expect(giantLine.pillRect.width >= giantLine.textSize.width + giantLine.padX * 2,
               "Pill width must always accommodate giant 120pt text + horizontal padding")

        let compactPill = AnnotationItem(
            kind: .text,
            startPoint: .zero,
            color: .black,
            text: "Hi",
            textFontSize: 24,
            textBackgroundStyle: .filled,
            textCornerRadius: .large,
            textPaddingXRatio: 0.01,
            textPaddingYRatio: -1.0
        ).textLayout()
        expect(compactPill.padY == 0 && compactPill.padX >= 24 * AnnotationItem.minTextPaddingXRatio(backgroundStyle: .filled, cornerRadius: .large) - 0.01,
               "Custom pill padding must shrink cleanly without going below readable minimums (got padX=\(compactPill.padX), padY=\(compactPill.padY))")

        // Auto-Redact deduplication + redaction protection when non-redact tool is active
        let dedupSession = ScreenshotEditorSession(image: image, config: QuickScreenshotConfig())
        let secretCandidate = AutoRedactCandidate(
            category: .secretCode,
            rect: CGRect(x: 120, y: 140, width: 180, height: 32),
            maskedSnippet: "K6••••",
            confidence: 0.99
        )
        let firstAdded = dedupSession.applyAutoRedactSuggestions([secretCandidate])
        let secondAdded = dedupSession.applyAutoRedactSuggestions([secretCandidate])
        expect(firstAdded == 1 && secondAdded == 0 && dedupSession.annotations.count == 1 && dedupSession.reviewItems.count == 1,
               "Re-running Auto-Redact must skip already-redacted secrets (added1=\(firstAdded), added2=\(secondAdded))")
        expect(dedupSession.hitTestAnnotation(at: CGPoint(x: 180, y: 155), includeRedactions: false) == nil,
               "Non-redact tools must ignore existing redaction boxes to prevent accidental moves")
        expect(dedupSession.hitTestAnnotation(at: CGPoint(x: 180, y: 155), includeRedactions: true) != nil,
               "Select and Redact tools must still hit existing redaction boxes")

        // Auto-Redact boxes are locked against moving/nudging, while manual redactions remain movable
        let autoRedactItem = dedupSession.annotations[0]
        expect(autoRedactItem.isAutoRedacted, "Auto-Redact suggestion must report isAutoRedacted == true")
        dedupSession.moveAnnotation(id: autoRedactItem.id, by: CGSize(width: 40, height: 40))
        expect(dedupSession.annotations[0].rect == secretCandidate.rect,
               "Auto-Redact box must remain locked in position on moveAnnotation/nudge")

        let manualRedact = dedupSession.addAnnotation(
            AnnotationItem(kind: .redact, rect: CGRect(x: 20, y: 20, width: 80, height: 30), redactStyle: .pixelate),
            selectAfterAdd: true
        )
        expect(!manualRedact.isAutoRedacted, "Manual redaction box must report isAutoRedacted == false")
        dedupSession.moveAnnotation(id: manualRedact.id, by: CGSize(width: 15, height: 10))
        expect(dedupSession.annotations.last?.rect == CGRect(x: 35, y: 30, width: 80, height: 30),
               "Manual redaction box must still move normally")
    }
    static func pixelRGBA(in image: CGImage, topLeftX x: Int, topLeftY y: Int) -> (UInt8, UInt8, UInt8, UInt8)? {
        guard x >= 0, y >= 0, x < image.width, y < image.height,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let offset = (y * image.width + x) * 4
        return (ptr[offset], ptr[offset + 1], ptr[offset + 2], ptr[offset + 3])
    }
    static func testQuickScreenshotRendererFlatteningAndExport() {
        guard let base = makeSyntheticScreenshotImage(width: 400, height: 300) else {
            failures.append("Could not create 400x300 synthetic image")
            return
        }

        // 1. Solid redaction sets every pixel inside the target rect to pure opaque black (0, 0, 0, 255)
        let solidRect = CGRect(x: 50, y: 40, width: 60, height: 50)
        let solidItem = AnnotationItem(kind: .redact, rect: solidRect, redactStyle: .solidBlack)
        guard let solidOut = ScreenshotRenderer.render(baseImage: base, annotations: [solidItem], cropRect: nil) else {
            failures.append("ScreenshotRenderer failed to render solid redaction")
            return
        }
        expect(solidOut.width == 400 && solidOut.height == 300, "Uncropped output dimensions must stay 400x300")
        for sampleY in stride(from: 42, to: 88, by: 6) {
            for sampleX in stride(from: 52, to: 108, by: 6) {
                if let px = pixelRGBA(in: solidOut, topLeftX: sampleX, topLeftY: sampleY) {
                    expect(px.0 == 0 && px.1 == 0 && px.2 == 0 && px.3 == 255, "Solid redaction pixel at (\(sampleX),\(sampleY)) must be opaque black, got \(px)")
                }
            }
        }
        if let outsidePx = pixelRGBA(in: solidOut, topLeftX: 10, topLeftY: 10),
           let baseOutside = pixelRGBA(in: base, topLeftX: 10, topLeftY: 10) {
            expect(outsidePx == baseOutside, "Pixels outside solid redaction must remain untouched")
        }

        // 2. Pixelate redaction modifies pixels inside rect without touching pixels outside rect
        let pixRect = CGRect(x: 200, y: 120, width: 90, height: 70)
        let pixItem = AnnotationItem(kind: .redact, rect: pixRect, redactStyle: .pixelate)
        guard let pixOut = ScreenshotRenderer.render(baseImage: base, annotations: [pixItem], cropRect: nil) else {
            failures.append("ScreenshotRenderer failed to render pixelate redaction")
            return
        }
        if let outsideBefore = pixelRGBA(in: base, topLeftX: 195, topLeftY: 125),
           let outsideAfter = pixelRGBA(in: pixOut, topLeftX: 195, topLeftY: 125) {
            expect(outsideBefore == outsideAfter, "Pixelate redaction must not bleed outside target rect")
        }
        var changedInside = false
        for sampleY in stride(from: 130, to: 185, by: 10) {
            for sampleX in stride(from: 202, to: 288, by: 2) {
                if let before = pixelRGBA(in: base, topLeftX: sampleX, topLeftY: sampleY),
                   let after = pixelRGBA(in: pixOut, topLeftX: sampleX, topLeftY: sampleY),
                   before != after {
                    changedInside = true
                }
            }
        }
        expect(changedInside, "Pixelate redaction must alter heterogeneous pixels inside target rect")

        // 2b. Smooth blur redaction modifies pixels inside rect without touching pixels outside rect
        let blurItem = AnnotationItem(kind: .redact, rect: pixRect, redactStyle: .blur)
        guard let blurOut = ScreenshotRenderer.render(baseImage: base, annotations: [blurItem], cropRect: nil) else {
            failures.append("ScreenshotRenderer failed to render blur redaction")
            return
        }
        if let outsideBefore = pixelRGBA(in: base, topLeftX: 195, topLeftY: 125),
           let outsideAfter = pixelRGBA(in: blurOut, topLeftX: 195, topLeftY: 125) {
            expect(outsideBefore == outsideAfter, "Blur redaction must not bleed outside target rect")
        }
        var blurChangedInside = false
        for sampleY in stride(from: 130, to: 185, by: 10) {
            for sampleX in stride(from: 202, to: 288, by: 2) {
                if let before = pixelRGBA(in: base, topLeftX: sampleX, topLeftY: sampleY),
                   let after = pixelRGBA(in: blurOut, topLeftX: sampleX, topLeftY: sampleY),
                   before != after {
                    blurChangedInside = true
                }
            }
        }
        expect(blurChangedInside, "Blur redaction must alter heterogeneous pixels inside target rect")

        // 3. Vector annotations (arrow, rectangle, step badge, text) + crop exact dimensions
        let annotations: [AnnotationItem] = [
            solidItem,
            AnnotationItem(kind: .arrow, startPoint: CGPoint(x: 30, y: 30), endPoint: CGPoint(x: 180, y: 140), color: .red, strokeWidth: 4),
            AnnotationItem(kind: .rectangle, rect: CGRect(x: 120, y: 110, width: 120, height: 80), color: .orange, strokeWidth: 4),
            AnnotationItem(kind: .step, startPoint: CGPoint(x: 150, y: 80), color: .blue, strokeWidth: 4, stepNumber: 1),
            AnnotationItem(kind: .text, startPoint: CGPoint(x: 160, y: 210), color: .white, strokeWidth: 4, text: "API Endpoint")
        ]
        let cropRect = CGRect(x: 20, y: 30, width: 220, height: 150)
        guard let croppedOut = ScreenshotRenderer.render(baseImage: base, annotations: annotations, cropRect: cropRect) else {
            failures.append("ScreenshotRenderer failed to render cropped annotated image")
            return
        }
        expect(croppedOut.width == 220 && croppedOut.height == 150, "Cropped render must yield exact 220x150 dimensions (got \(croppedOut.width)x\(croppedOut.height))")

        // 4. PNG + JPEG export (including JPEG alpha-over-white compositing on transparent base)
        let pngData = ScreenshotRenderer.encodePNG(croppedOut)
        expect(pngData != nil && (pngData?.count ?? 0) > 100, "PNG encoding must produce valid image data")

        if let alphaCS = CGColorSpace(name: CGColorSpace.sRGB),
           let alphaCtx = CGContext(
            data: nil,
            width: 80,
            height: 80,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: alphaCS,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
           ),
           let transparentImg = alphaCtx.makeImage(),
           let jpegData = ScreenshotRenderer.encodeJPEG(transparentImg, quality: 0.85),
           let src = CGImageSourceCreateWithData(jpegData as CFData, nil),
           let decodedJPEG = CGImageSourceCreateImageAtIndex(src, 0, nil),
           let centerPx = pixelRGBA(in: decodedJPEG, topLeftX: 40, topLeftY: 40) {
            expect(centerPx.0 > 245 && centerPx.1 > 245 && centerPx.2 > 245, "Transparent image exported as JPEG must composite onto opaque white (got \(centerPx))")
        } else {
            failures.append("JPEG alpha compositing export test failed")
        }

        // 5. End-to-end session: Arrow -> selectTool(.redact) -> Pixelate -> render -> isolated NSPasteboard PNG + TIFF verification
        let arrowPixelateSession = ScreenshotEditorSession(image: base, defaultRedactStyle: .solidBlack)
        arrowPixelateSession.selectTool(.arrow)
        _ = arrowPixelateSession.addAnnotation(
            AnnotationItem(kind: .arrow, startPoint: CGPoint(x: 50, y: 50), endPoint: CGPoint(x: 150, y: 50), color: .red, strokeWidth: 4),
            selectAfterAdd: true
        )
        arrowPixelateSession.selectTool(.redact)
        arrowPixelateSession.updateRedactStyleForExistingSelectionOrTool(.pixelate)
        _ = arrowPixelateSession.addAnnotation(
            AnnotationItem(kind: .redact, rect: pixRect, redactStyle: arrowPixelateSession.redactStyle),
            selectAfterAdd: true
        )
        guard let flattenedExport = ScreenshotRenderer.render(
            baseImage: base,
            annotations: arrowPixelateSession.annotations,
            cropRect: arrowPixelateSession.cropRect
        ) else {
            failures.append("Arrow + Pixelate end-to-end render returned nil")
            return
        }
        let testPB = NSPasteboard.withUniqueName()
        defer { testPB.releaseGlobally() }
        expect(ScreenshotRenderer.copyToPasteboard(flattenedExport, pasteboard: testPB),
               "copyToPasteboard must succeed for Arrow + Pixelate export")

        for pbType in [NSPasteboard.PasteboardType.png, NSPasteboard.PasteboardType.tiff] {
            guard let rawData = testPB.data(forType: pbType),
                  let src = CGImageSourceCreateWithData(rawData as CFData, nil),
                  let decoded = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                failures.append("Pasteboard payload for \(pbType.rawValue) failed to decode")
                continue
            }
            if let outsideBefore = pixelRGBA(in: base, topLeftX: 195, topLeftY: 125),
               let outsideAfter = pixelRGBA(in: decoded, topLeftX: 195, topLeftY: 125) {
                expect(outsideBefore == outsideAfter, "Pasteboard \(pbType.rawValue) pixelate redaction must not bleed outside rect")
            }
            var decodedPixChanged = false
            for sampleY in stride(from: 130, to: 185, by: 10) {
                for sampleX in stride(from: 202, to: 288, by: 2) {
                    if let before = pixelRGBA(in: base, topLeftX: sampleX, topLeftY: sampleY),
                       let after = pixelRGBA(in: decoded, topLeftX: sampleX, topLeftY: sampleY),
                       before != after {
                        decodedPixChanged = true
                    }
                }
            }
            expect(decodedPixChanged, "Pasteboard \(pbType.rawValue) must persist pixelated redaction pixels")

            var sawRedArrow = false
            for sampleX in stride(from: 80, to: 120, by: 4) {
                if let px = pixelRGBA(in: decoded, topLeftX: sampleX, topLeftY: 50),
                   px.0 > 180 && px.1 < 100 && px.2 < 100 {
                    sawRedArrow = true
                }
            }
            expect(sawRedArrow, "Pasteboard \(pbType.rawValue) must also contain red arrow annotation")
        }

        // 6. Smart Erase samples surrounding blue background over yellow box
        let eraseRect = CGRect(x: 50, y: 70, width: 60, height: 40) // sits inside yellow (40,60,160,120) or blue border
        let blueBorderEraseRect = CGRect(x: 10, y: 10, width: 24, height: 24)
        let eraseItem = AnnotationItem(kind: .redact, rect: blueBorderEraseRect, redactStyle: .smartErase)
        if let eraseOut = ScreenshotRenderer.render(baseImage: base, annotations: [eraseItem], cropRect: nil),
           let erasedPx = pixelRGBA(in: eraseOut, topLeftX: 22, topLeftY: 22),
           let expectedBlue = pixelRGBA(in: base, topLeftX: 6, topLeftY: 6) {
            expect(abs(Int(erasedPx.0) - Int(expectedBlue.0)) <= 4
                   && abs(Int(erasedPx.1) - Int(expectedBlue.1)) <= 4
                   && abs(Int(erasedPx.2) - Int(expectedBlue.2)) <= 4,
                   "Smart Erase must sample surrounding background color (expected \(expectedBlue), got \(erasedPx))")
        } else {
            failures.append("Smart Erase render test failed")
        }
        _ = eraseRect

        // 7. Solid white redaction color
        let whiteSolid = AnnotationItem(kind: .redact, rect: CGRect(x: 50, y: 40, width: 40, height: 30), redactStyle: .solidBlack, redactSolidColor: .white)
        if let whiteOut = ScreenshotRenderer.render(baseImage: base, annotations: [whiteSolid]),
           let whitePx = pixelRGBA(in: whiteOut, topLeftX: 65, topLeftY: 55) {
            expect(whitePx == (255, 255, 255, 255), "Solid white redaction must paint opaque white, got \(whitePx)")
        }

        // 8. Spotlight dims exterior while keeping interior bright
        let spotItem = AnnotationItem(
            kind: .rectangle,
            rect: CGRect(x: 50, y: 70, width: 100, height: 80),
            color: .yellow,
            strokeWidth: 3,
            fillStyle: .spotlight
        )
        if let spotOut = ScreenshotRenderer.render(baseImage: base, annotations: [spotItem]),
           let insideBefore = pixelRGBA(in: base, topLeftX: 100, topLeftY: 110),
           let insideAfter = pixelRGBA(in: spotOut, topLeftX: 100, topLeftY: 110),
           let outsideBefore = pixelRGBA(in: base, topLeftX: 10, topLeftY: 10),
           let outsideAfter = pixelRGBA(in: spotOut, topLeftX: 10, topLeftY: 10) {
            expect(insideBefore == insideAfter, "Spotlight interior pixels must remain un-dimmed")
            expect(outsideAfter.2 < outsideBefore.2 / 2 + 25, "Spotlight exterior pixels must be dimmed (before \(outsideBefore), after \(outsideAfter))")
        }

        // 9. Tapered arrow, box highlighter, plain/filled text, outlined step badge, and Beautify padding
        let richAnnotations: [AnnotationItem] = [
            AnnotationItem(kind: .arrow, startPoint: CGPoint(x: 20, y: 20), endPoint: CGPoint(x: 140, y: 90), color: .red, strokeWidth: 4, arrowStyle: .tapered),
            AnnotationItem(kind: .highlighter, rect: CGRect(x: 60, y: 120, width: 120, height: 28), color: .yellow, highlighterMode: .box, highlighterOpacity: .bold),
            AnnotationItem(kind: .text, startPoint: CGPoint(x: 40, y: 180), color: .black, text: "Filled Pill", textFontSize: 22, textBackgroundStyle: .filled, textWeightStyle: .semibold, textCornerRadius: .large),
            AnnotationItem(kind: .step, startPoint: CGPoint(x: 280, y: 80), color: .white, stepNumber: 7, stepSize: 22, stepStyle: .filled)
        ]
        let beautifyCfg = BeautifyConfig(enabled: true, backdrop: .sunset, padding: 24, cornerRadius: 12, shadowEnabled: true)
        if let beautified = ScreenshotRenderer.render(baseImage: base, annotations: richAnnotations, cropRect: nil, beautify: beautifyCfg) {
            expect(beautified.width == 448 && beautified.height == 348,
                   "Beautify with 24px padding on 400x300 image must yield 448x348 (got \(beautified.width)x\(beautified.height))")
            if let cornerPx = pixelRGBA(in: beautified, topLeftX: 4, topLeftY: 4) {
                expect(cornerPx.0 > 180 && cornerPx.3 == 255, "Beautify sunset backdrop corner must be warm opaque gradient, got \(cornerPx)")
            }
        } else {
            failures.append("Beautify rich render returned nil")
        }
    }
    static func testQuickScreenshotAutoRedactorPatterns() {
        let sample = """
        Contact support at alice.dev@acme-corp.io or call (415) 555-0192.
        OPENAI_KEY=sk-proj-abc1234567890XYZ999
        GITHUB=ghp_1234567890abcdefghijklmnop
        AWS=AKIAIOSFODNN7EXAMPLE
        Authorization: Bearer tok_live_998877665544332211
        JWT=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c
        CARD=4111 1111 1111 1111
        """
        let matches = ScreenshotAutoRedactor.detectSensitiveMatches(in: sample)
        let categories = Set(matches.map(\.category))
        expect(categories.contains(.email), "AutoRedactor must detect email addresses")
        expect(categories.contains(.phone), "AutoRedactor must detect formatted phone numbers")
        expect(categories.contains(.apiKey), "AutoRedactor must detect sk- API keys")
        expect(categories.contains(.githubToken), "AutoRedactor must detect GitHub tokens")
        expect(categories.contains(.awsKey), "AutoRedactor must detect AWS keys")
        expect(categories.contains(.bearerToken), "AutoRedactor must detect Bearer tokens")
        expect(categories.contains(.jwt), "AutoRedactor must detect JWTs")
        expect(categories.contains(.creditCard), "AutoRedactor must detect Luhn-valid credit cards")

        // Reject invalid Luhn card numbers and ordinary prose / bare timestamps
        expect(!ScreenshotAutoRedactor.passesLuhnCheck("4111 1111 1111 1112"), "Invalid Luhn checksum must be rejected")
        expect(!ScreenshotAutoRedactor.passesLuhnCheck("0000 0000 0000 0000"), "All-zero sequence must be rejected")

        let prose = "Deployed build 1732700000 on macOS 15.2 with 120ms latency and zero errors."
        let proseMatches = ScreenshotAutoRedactor.detectSensitiveMatches(in: prose)
        expect(proseMatches.isEmpty, "Ordinary prose and bare timestamps must not false-positive (got \(proseMatches))")

        // Recovery / verification / OTP codes including OCR spellcheck-dot & diacritic artifacts
        let cleanCodeText = "Your code is: kcob-ueah-rzlo-nwmu-fyfn"
        let cleanCodeMatches = ScreenshotAutoRedactor.detectSensitiveMatches(in: cleanCodeText)
        expect(cleanCodeMatches.contains(where: { $0.category == .secretCode && $0.rawValue.contains("kcob-ueah-rzlo-nwmu-fyfn") }),
               "AutoRedactor must detect recovery code groups (got \(cleanCodeMatches))")

        let ocrArtifactCode = "Your code is: Kçob.-ueah-rzlo-nwmu.-fyfn"
        let ocrArtifactMatches = ScreenshotAutoRedactor.detectSensitiveMatches(in: ocrArtifactCode)
        expect(ocrArtifactMatches.contains(where: { $0.category == .secretCode && $0.rawValue.contains("Kçob.-ueah") }),
               "AutoRedactor must detect segmented codes even with OCR spellcheck-dot artifacts (got \(ocrArtifactMatches))")

        let otpMatches = ScreenshotAutoRedactor.detectSensitiveMatches(in: "One-time OTP: 849201")
        expect(otpMatches.contains(where: { $0.category == .secretCode }), "AutoRedactor must detect labeled OTP codes")

        let falsePositiveCodeProse = "Status code is: valid and Password is: required for staging-branch-merge-check"
        let fpCodeMatches = ScreenshotAutoRedactor.detectSensitiveMatches(in: falsePositiveCodeProse)
        expect(fpCodeMatches.isEmpty, "Common English words after 'code is:' / 'password is:' must not trigger secretCode (got \(fpCodeMatches))")

        // End-to-end OCR + AutoRedact scan on a small 554x44 banner containing a recovery code
        if let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
           let ctx = CGContext(
                data: nil,
                width: 554,
                height: 44,
                bitsPerComponent: 8,
                bytesPerRow: 554 * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
           ) {
            ctx.setFillColor(NSColor(white: 0.12, alpha: 1).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: 554, height: 44))
            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsCtx
            let bannerAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 22, weight: .medium),
                .foregroundColor: NSColor.white
            ]
            NSAttributedString(string: "Your code is: kcob-ueah-rzlo-nwmu-fyfn", attributes: bannerAttrs)
                .draw(at: NSPoint(x: 16, y: 10))
            NSGraphicsContext.restoreGraphicsState()
            if let bannerImage = ctx.makeImage() {
                let candidates = ScreenshotAutoRedactor.scanImage(bannerImage)
                expect(candidates.contains(where: { $0.category == .secretCode && $0.rect.width > 120 && $0.rect.minX > 150 }),
                       "ScreenshotAutoRedactor.scanImage must locate secretCode inside small 554x44 banners (got \(candidates))")
            }
        }

        // Hybrid key filenames: generic-prefix keys redact only key ID; custom filenames redact the full file name
        let p8Matches = ScreenshotAutoRedactor.detectSensitiveMatches(in: "SubscriptionKey_K6DYNDNLJC.p8")
        expect(p8Matches.count == 1 && p8Matches[0].category == .secretCode && p8Matches[0].rawValue == "K6DYNDNLJC",
               "AutoRedactor must redact only key ID on generic-prefix .p8 files (got \(p8Matches))")

        let customKeyMatches = ScreenshotAutoRedactor.detectSensitiveMatches(in: "acme_prod_signing.p12 server.key")
        expect(customKeyMatches.contains(where: { $0.category == .secretCode && $0.rawValue == "acme_prod_signing.p12" })
               && customKeyMatches.contains(where: { $0.category == .secretCode && $0.rawValue == "server.key" }),
               "AutoRedactor must redact full custom key/certificate filenames (got \(customKeyMatches))")

        let keyTokenMatches = ScreenshotAutoRedactor.detectSensitiveMatches(in: "Using key AuthKey_9X8Y7Z6W5V for APNs")
        expect(keyTokenMatches.contains(where: { $0.category == .secretCode && $0.rawValue == "9X8Y7Z6W5V" }),
               "AutoRedactor must detect key-prefixed tokens (got \(keyTokenMatches))")

        let fakeStripeKey = "sk_" + "live_51Nx92kL8mQ3pR7vW2yZ4cB6nM"
        let fakeGoogleKey = "AIza" + "SyD4k9xP2mN8qR5vW7yZ3cB1nM6jH0fG2"
        let cloudKeys = """
        STRIPE=\(fakeStripeKey)
        GOOGLE=\(fakeGoogleKey)
        POSTGRES=postgres://admin:S3cr3tP4ss!@db.internal:5432/prod
        """
        let cloudMatches = ScreenshotAutoRedactor.detectSensitiveMatches(in: cloudKeys)
        expect(cloudMatches.filter({ $0.category == .apiKey }).count >= 2,
               "AutoRedactor must detect Stripe live & Google API keys (got \(cloudMatches))")
        expect(cloudMatches.contains(where: { $0.rawValue == "S3cr3tP4ss!" }),
               "AutoRedactor must detect URL-embedded passwords (got \(cloudMatches))")

        let nonSecrets = "QuickScreenshotEditorView package.json api_key_settings auth_token_expired 2026-11-27T21:52:56Z"
        let nonSecretMatches = ScreenshotAutoRedactor.detectSensitiveMatches(in: nonSecrets)
        expect(nonSecretMatches.isEmpty, "Code identifiers and timestamps must not false-positive (got \(nonSecretMatches))")

        // End-to-end OCR + AutoRedact scan on a 502x64 Finder row showing SubscriptionKey_K6DYNDNLJC.p8 (redacts key ID only)
        if let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
           let ctx = CGContext(
                data: nil,
                width: 502,
                height: 64,
                bitsPerComponent: 8,
                bytesPerRow: 502 * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
           ) {
            ctx.setFillColor(NSColor(white: 0.14, alpha: 1).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: 502, height: 64))
            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsCtx
            let fileAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 28, weight: .medium),
                .foregroundColor: NSColor(white: 0.88, alpha: 1)
            ]
            NSAttributedString(string: "SubscriptionKey_K6DYNDNLJC.p8", attributes: fileAttrs)
                .draw(at: NSPoint(x: 44, y: 14))
            NSGraphicsContext.restoreGraphicsState()
            if let fileRowImage = ctx.makeImage() {
                let candidates = ScreenshotAutoRedactor.scanImage(fileRowImage)
                expect(candidates.contains(where: { $0.category == .secretCode && $0.rect.minX > 180 && $0.rect.width > 60 }),
                       "ScreenshotAutoRedactor.scanImage must isolate K6DYNDNLJC inside SubscriptionKey_K6DYNDNLJC.p8 (got \(candidates))")
            }
        }
    }
    static func testQuickScreenshotModuleLifecycleAndChordTap() {
        let registry = ModuleRegistry.shared
        guard let registered = registry.module(withID: "quick_screenshot") as? QuickScreenshotModule else {
            failures.append("ModuleRegistry must expose QuickScreenshotModule under id 'quick_screenshot'")
            return
        }
        expect(registered.category == .productivity, "QuickScreenshot category must be .productivity")
        expect(!registered.requiresAccessibility, "QuickScreenshot must not require Accessibility by default")
        expect(registered.supportsMenuBar && !registered.supportsEnableToggle, "QuickScreenshot must support menu bar as an always-ready tool")

        var cfg = ToolboxConfig()
        expect(registered.isEnabled(in: cfg), "QuickScreenshot must always be enabled on demand")
        expect(registered.statusText(in: cfg, accessibilityGranted: true) == "On Demand", "On Demand status mismatch")
        expect(registered.shortcutText(in: cfg) == nil, "Disabled shortcut must yield nil shortcutText")

        registered.setEnabled(true, in: &cfg)
        expect(cfg.quickScreenshot.enabled, "setEnabled(true) must mutate config.quickScreenshot.enabled")
        expect(registered.shortcutText(in: cfg) == "⌃ ⌥ ⌘ 5", "Enabled shortcutText must be ⌃ ⌥ ⌘ 5")

        registered.setScreenRecordingGrantedForTesting(true)
        expect(
            registered.statusText(in: cfg, accessibilityGranted: false) == "Standby",
            "QuickScreenshot does not require Accessibility and must report Standby when enabled/not started"
        )
        PermissionsManager.shared.setSimulatedScreenRecordingGranted(nil)
        cfg.general.appEnabled = false
        expect(registered.statusText(in: cfg, accessibilityGranted: true) == "Paused", "Paused status text mismatch")

        // Module lifecycle: reload enable -> hotkey registered -> master pause unregisters
        let testModule = QuickScreenshotModule()
        var activeCfg = ToolboxConfig()
        activeCfg.general.appEnabled = true
        activeCfg.quickScreenshot.enabled = true
        testModule.reload(with: activeCfg)
        expect(testModule.isRunning, "QuickScreenshotModule must run when enabled")
        expect(HotKeyManager.shared.isRegistered(name: testModule.hotKeyName), "QuickScreenshot hotkey must register when active")

        activeCfg.general.appEnabled = false
        testModule.reload(with: activeCfg)
        expect(!testModule.isRunning, "Master pause must stop QuickScreenshotModule")
        expect(!HotKeyManager.shared.isRegistered(name: testModule.hotKeyName), "Master pause must unregister QuickScreenshot hotkey")

        testModule.stop()
        expect(!testModule.isRunning, "stop() must leave QuickScreenshotModule inactive")

        // Private temp directory (0700) + stale file sweep
        do {
            let privateDir = try QuickScreenshotModule.ensurePrivateTempDirectory()
            let attrs = try FileManager.default.attributesOfItem(atPath: privateDir.path)
            let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
            expect((perms & 0o777) == 0o700, "Private screenshot temp folder must have 0700 permissions (got \(String(perms, radix: 8)))")

            let staleRoot = FileManager.default.temporaryDirectory.appendingPathComponent("toolbox-shot-stale-\(UUID().uuidString).png")
            let stalePrivate = privateDir.appendingPathComponent("toolbox-shot-inner-\(UUID().uuidString).png")
            let keepFile = FileManager.default.temporaryDirectory.appendingPathComponent("toolbox-unrelated-\(UUID().uuidString).txt")
            try Data([1, 2, 3]).write(to: staleRoot)
            try Data([4, 5, 6]).write(to: stalePrivate)
            try Data([7, 8, 9]).write(to: keepFile)
            defer { try? FileManager.default.removeItem(at: keepFile) }

            QuickScreenshotModule.sweepStaleTempFiles()
            expect(!FileManager.default.fileExists(atPath: staleRoot.path), "sweepStaleTempFiles must remove root toolbox-shot-* files")
            expect(!FileManager.default.fileExists(atPath: stalePrivate.path), "sweepStaleTempFiles must remove files inside toolbox-shot-private")
            var isDir: ObjCBool = false
            let dirStillExists = FileManager.default.fileExists(atPath: privateDir.path, isDirectory: &isDir) && isDir.boolValue
            let postSweepPerms = ((try? FileManager.default.attributesOfItem(atPath: privateDir.path)[.posixPermissions]) as? NSNumber)?.intValue ?? 0
            expect(dirStillExists && (postSweepPerms & 0o777) == 0o700, "sweepStaleTempFiles must preserve toolbox-shot-private directory with 0700 permissions")
            expect(FileManager.default.fileExists(atPath: keepFile.path), "sweepStaleTempFiles must leave unrelated temp files untouched")
        } catch {
            failures.append("Private temp directory test failed: \(error)")
        }

        // Concurrent editor cap (maxOpenEditors == 5) & origin app focus preservation
        if let sampleImg = makeSyntheticScreenshotImage(width: 240, height: 180) {
            let originController = testModule.openEditor(
                for: sampleImg,
                previousFrontmostApp: NSRunningApplication.current
            )
            expect(originController?.previousFrontmostApp?.processIdentifier == ProcessInfo.processInfo.processIdentifier,
                   "openEditor(for:previousFrontmostApp:) must store origin app reference")
            originController?.forceClose()

            var openedControllers: [QuickScreenshotEditorWindowController] = []
            for _ in 0..<QuickScreenshotModule.maxOpenEditors {
                if let c = testModule.openEditor(for: sampleImg) {
                    expect(c.previousFrontmostApp == nil, "openEditor(for:) must default previousFrontmostApp to nil")
                    openedControllers.append(c)
                }
            }
            expect(testModule.openEditorCount == QuickScreenshotModule.maxOpenEditors, "Opening 5 editors must yield openEditorCount == 5 (got \(testModule.openEditorCount))")

            // 6th open when unmodified closes oldest clean editor and keeps count at 5
            if let sixth = testModule.openEditor(for: sampleImg) {
                openedControllers.append(sixth)
            } else {
                failures.append("Opening 6th editor while an unmodified editor exists should succeed")
            }
            expect(testModule.openEditorCount == QuickScreenshotModule.maxOpenEditors, "6th editor must evict oldest clean editor (count == 5)")

            // Mark all live editors dirty -> 6th open returns nil without discarding unsaved work
            let liveControllers = openedControllers.filter { $0.session.baseImage != nil }
            expect(liveControllers.count == QuickScreenshotModule.maxOpenEditors, "Expected 5 live editors after eviction")
            for c in liveControllers {
                c.session.addStepBadge(at: CGPoint(x: 40, y: 40))
            }
            let blocked = testModule.openEditor(for: sampleImg)
            expect(blocked == nil, "Opening a new editor when all 5 have unsaved edits must return nil")
            expect(testModule.openEditorCount == QuickScreenshotModule.maxOpenEditors, "openEditorCount must remain 5 when blocked")

            for c in liveControllers {
                c.forceClose()
            }
            expect(testModule.openEditorCount == 0, "Force-closing all editors must reset openEditorCount to 0")

            // Pin on Screen cap & cleanup in diagnostic mode
            for _ in 0..<(QuickScreenshotModule.maxPinnedWindows + 2) {
                testModule.pinScreenshot(sampleImg)
            }
            expect(testModule.pinnedWindowCount == QuickScreenshotModule.maxPinnedWindows,
                   "Pinned window count must cap at \(QuickScreenshotModule.maxPinnedWindows) (got \(testModule.pinnedWindowCount))")
            testModule.closeAllPinnedScreenshots()
            expect(testModule.pinnedWindowCount == 0, "closeAllPinnedScreenshots must reset pinnedWindowCount to 0")
        }
    }

    // MARK: - Image Compressor & Cropper Tests
}
