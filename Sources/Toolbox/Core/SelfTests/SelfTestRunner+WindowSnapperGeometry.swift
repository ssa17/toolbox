import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func testWindowSnapperGeometryAndCoordinateConversion() {
        // 1. Primary-screen height invariant round-trip across asymmetric multi-display geometries
        let primaryHeight: CGFloat = 1117
        let primaryRectAppKit = CGRect(x: 0, y: 78, width: 1728, height: 1007)
        let primaryAX = SnapGeometry.appKitToAX(primaryRectAppKit, primaryScreenHeight: primaryHeight)
        expect(primaryAX == CGRect(x: 0, y: 32, width: 1728, height: 1007), "Primary AX conversion mismatch: \(primaryAX)")
        expect(SnapGeometry.axToAppKit(primaryAX, primaryScreenHeight: primaryHeight) == primaryRectAppKit, "Primary round-trip mismatch")

        // Secondary display positioned ABOVE primary (y > primaryHeight in AppKit -> negative y in AX)
        let aboveAppKit = CGRect(x: -200, y: 1117, width: 2560, height: 1415)
        let aboveAX = SnapGeometry.appKitToAX(aboveAppKit, primaryScreenHeight: primaryHeight)
        expect(aboveAX == CGRect(x: -200, y: -1415, width: 2560, height: 1415), "Above-primary AX conversion mismatch: \(aboveAX)")
        expect(SnapGeometry.axToAppKit(aboveAX, primaryScreenHeight: primaryHeight) == aboveAppKit, "Above-primary round-trip mismatch")

        // Secondary display positioned BELOW primary (negative y in AppKit -> y > primaryHeight in AX)
        let belowAppKit = CGRect(x: 100, y: -900, width: 1440, height: 875)
        let belowAX = SnapGeometry.appKitToAX(belowAppKit, primaryScreenHeight: primaryHeight)
        expect(belowAX == CGRect(x: 100, y: 1142, width: 1440, height: 875), "Below-primary AX conversion mismatch: \(belowAX)")
        expect(SnapGeometry.axToAppKit(belowAX, primaryScreenHeight: primaryHeight) == belowAppKit, "Below-primary round-trip mismatch")

        // 2. Usable rect calculation: visibleFrame + notch safeAreaInsets + Stage Manager strip
        let notchedScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let autoHideMenuVisible = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let usableNotchSM = SnapGeometry.usableAppKitRect(
            screenFrame: notchedScreen,
            visibleFrame: autoHideMenuVisible,
            safeAreaInsets: SafeAreaInsets(top: 38, left: 0, bottom: 0, right: 0),
            stageManagerActive: true,
            stageManagerEdge: .left,
            stageManagerReservePoints: 78
        )
        expect(
            usableNotchSM == CGRect(x: 78, y: 0, width: 1434, height: 944),
            "Usable rect with notch + left Stage Manager strip mismatch: \(usableNotchSM)"
        )

        // When visibleFrame already excluded menu bar, safeAreaInsets must NOT double-subtract
        let shownMenuVisible = CGRect(x: 0, y: 78, width: 1512, height: 866)
        let usableNoDoubleSubtract = SnapGeometry.usableAppKitRect(
            screenFrame: notchedScreen,
            visibleFrame: shownMenuVisible,
            safeAreaInsets: SafeAreaInsets(top: 38, left: 0, bottom: 0, right: 0),
            stageManagerActive: false
        )
        expect(usableNoDoubleSubtract == shownMenuVisible, "Shown menu bar visibleFrame must not double-subtract notch safe area (got \(usableNoDoubleSubtract))")

        expect(
            SnapGeometry.isStageManagerStripVisible(windowManagerDefaults: ["GloballyEnabled": true, "AutoHide": false]),
            "Stage Manager enabled + non-autohide must report strip visible"
        )
        expect(
            !SnapGeometry.isStageManagerStripVisible(windowManagerDefaults: ["GloballyEnabled": true, "AutoHide": true]),
            "Stage Manager with AutoHide=true must report strip hidden"
        )

        // 3. Outer margin (P_out) & inner gap (G_in) division formulas across all built-in presets
        let usableAX = CGRect(x: 100, y: 50, width: 1800, height: 1000)
        let pOut: CGFloat = 10
        let gIn: CGFloat = 12
        let gaps = GapConfig(outerMarginPoints: Double(pOut), innerGapPoints: Double(gIn))

        for preset in DisplayPresetKind.allCases where preset != .custom {
            let layout = DisplayLayoutConfig(
                display: DisplaySignature(localizedName: "Test"),
                presetID: preset.rawValue,
                division: preset.defaultDivision
            )
            let zones = SnapGeometry.resolveZones(
                layout: layout,
                usableAXRect: usableAX,
                primaryScreenHeight: 1100,
                gaps: gaps
            )
            let expectedCount = preset.zoneCount
            expect(zones.count == expectedCount, "Preset \(preset.rawValue) zone count mismatch: \(zones.count) vs \(expectedCount)")

            // No zone overflows outer margins
            for z in zones {
                expect(z.frameInAX.minX >= usableAX.minX + pOut - 0.5, "\(preset.rawValue) minX overflow: \(z.frameInAX)")
                expect(z.frameInAX.maxX <= usableAX.maxX - pOut + 0.5, "\(preset.rawValue) maxX overflow: \(z.frameInAX)")
                expect(z.frameInAX.minY >= usableAX.minY + pOut - 0.5, "\(preset.rawValue) minY overflow: \(z.frameInAX)")
                expect(z.frameInAX.maxY <= usableAX.maxY - pOut + 0.5, "\(preset.rawValue) maxY overflow: \(z.frameInAX)")
            }

            if preset == .leftMainRightStack {
                let leftMain = zones[0]
                let topRight = zones[1]
                let bottomRight = zones[2]
                expect(abs((topRight.frameInAX.minX - leftMain.frameInAX.maxX) - gIn) <= 1.0, "leftMainRightStack horizontal gap mismatch")
                expect(abs((bottomRight.frameInAX.minY - topRight.frameInAX.maxY) - gIn) <= 1.0, "leftMainRightStack vertical gap mismatch")
                expect(abs(leftMain.frameInAX.height - (bottomRight.frameInAX.maxY - topRight.frameInAX.minY)) <= 1.0, "leftMainRightStack Left Main must span full usable height")
            } else if preset == .leftStackRightMain {
                let topLeft = zones[0]
                let bottomLeft = zones[1]
                let rightMain = zones[2]
                expect(abs((rightMain.frameInAX.minX - topLeft.frameInAX.maxX) - gIn) <= 1.0, "leftStackRightMain horizontal gap mismatch")
                expect(abs((bottomLeft.frameInAX.minY - topLeft.frameInAX.maxY) - gIn) <= 1.0, "leftStackRightMain vertical gap mismatch")
                expect(abs(rightMain.frameInAX.height - (bottomLeft.frameInAX.maxY - topLeft.frameInAX.minY)) <= 1.0, "leftStackRightMain Right Main must span full usable height")
            } else {
                // Adjacent horizontal & vertical cells maintain exact G_in gap
                let cols = preset.defaultDivision.columnWeights.count
                let rows = preset.defaultDivision.rowWeights.count
                if cols > 1 {
                    for c in 0..<(cols - 1) {
                        let leftCell = zones.first { $0.gridCoord == GridCellCoord(col: c, row: 0) }!
                        let rightCell = zones.first { $0.gridCoord == GridCellCoord(col: c + 1, row: 0) }!
                        let actualGap = rightCell.frameInAX.minX - leftCell.frameInAX.maxX
                        expect(abs(actualGap - gIn) <= 1.0, "\(preset.rawValue) col gap mismatch: \(actualGap) vs \(gIn)")
                    }
                }
                if rows > 1 {
                    for r in 0..<(rows - 1) {
                        let topCell = zones.first { $0.gridCoord == GridCellCoord(col: 0, row: r) }!
                        let bottomCell = zones.first { $0.gridCoord == GridCellCoord(col: 0, row: r + 1) }!
                        let actualGap = bottomCell.frameInAX.minY - topCell.frameInAX.maxY
                        expect(abs(actualGap - gIn) <= 1.0, "\(preset.rawValue) row gap mismatch: \(actualGap) vs \(gIn)")
                    }
                }
            }
        }

        // 4. Multi-cell span union collapses internal seams cleanly while preserving outer margins
        let thirds = DisplayPresetKind.thirds.defaultDivision
        if let spannedLeftTwoThirds = SnapGeometry.resolveSpannedZone(
            span: GridSpan(startCol: 0, endCol: 1, startRow: 0, endRow: 0),
            division: thirds,
            usableAXRect: usableAX,
            primaryScreenHeight: 1100,
            outerMargin: pOut,
            innerGap: gIn
        ), let rightOneThird = SnapGeometry.resolveSpannedZone(
            span: GridSpan(startCol: 2, endCol: 2, startRow: 0, endRow: 0),
            division: thirds,
            usableAXRect: usableAX,
            primaryScreenHeight: 1100,
            outerMargin: pOut,
            innerGap: gIn
        ) {
            expect(spannedLeftTwoThirds.frameInAX.minX == usableAX.minX + pOut, "Spanned left 2/3 must align with outer margin")
            expect(abs((rightOneThird.frameInAX.minX - spannedLeftTwoThirds.frameInAX.maxX) - gIn) <= 1.0, "Gap after spanned 2/3 to right 1/3 must equal gIn")
            expect(spannedLeftTwoThirds.id == "span:0:1:0:0", "Spanned zoneID mismatch: \(spannedLeftTwoThirds.id)")
        } else {
            failures.append("Failed to resolve spanned 2/3 zone")
        }

        // 5. Repeat-direction cycling steps (1/2 -> 2/3 -> 1/3 -> centered 1/3)
        expect(abs(SnapDirectionAction.leftHalf.normalizedRect(forStep: 0).width - 0.5) < 0.01, "Step 0 width must be 1/2")
        expect(abs(SnapDirectionAction.leftHalf.normalizedRect(forStep: 1).width - (2.0 / 3.0)) < 0.01, "Step 1 width must be 2/3")
        expect(abs(SnapDirectionAction.leftHalf.normalizedRect(forStep: 2).width - (1.0 / 3.0)) < 0.01, "Step 2 width must be 1/3")
        expect(abs(SnapDirectionAction.leftHalf.normalizedRect(forStep: 3).width - (1.0 / 3.0)) < 0.01, "Step 3 width must be 1/3")
        expect(abs(SnapDirectionAction.leftHalf.normalizedRect(forStep: 3).x - (1.0 - 1.0 / 3.0) / 2.0) < 0.01, "Step 3 must center the third horizontally")
        expect(abs(SnapDirectionAction.topHalf.normalizedRect(forStep: 3).y - (1.0 - 1.0 / 3.0) / 2.0) < 0.01, "Step 3 must center the third vertically")
        expect(SnapDirectionAction.leftHalf.fractionName(for: 3) == "Centered Third", "Step 3 name must be Centered Third")
    }
    static func testWindowSnapperMinSizeClampingAndDragLogic() {
        // 1. Normal shrink snap (1400 -> 700) succeeds; min-size overflow clamps origin strictly inside usable rect
        let usable = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let rightZone = CGRect(x: 724, y: 33, width: 708, height: 859)
        let normalShrink = SnapGeometry.clampFrameForMinimumSize(
            targetFrame: rightZone,
            actualSize: CGSize(width: 708, height: 859),
            usableRect: usable
        )
        expect(normalShrink == rightZone, "Normal shrink snap to 708pt wide must keep exact target origin (got \(normalShrink))")

        // App enforces 900x920 min size inside a 708x859 right-edge zone: origin must shift left/up to stay inside usable rect
        let minConstrained = SnapGeometry.clampFrameForMinimumSize(
            targetFrame: rightZone,
            actualSize: CGSize(width: 900, height: 920),
            usableRect: usable
        )
        expect(minConstrained.maxX <= usable.maxX, "Clamped maxX must not overflow right screen edge (got \(minConstrained.maxX) > \(usable.maxX))")
        expect(minConstrained.minX >= usable.minX, "Clamped minX must stay inside left screen edge")
        expect(minConstrained.minY >= usable.minY, "Clamped minY must stay below menu bar")

        // 2. Confirmed window-drag gate
        let initialWin = CGRect(x: 200, y: 150, width: 900, height: 600)
        expect(
            WindowDragMonitor.evaluateConfirmedWindowDrag(
                initialFrameAX: initialWin,
                currentFrameAX: CGRect(x: 215, y: 158, width: 900, height: 600)
            ) == .confirmedMove,
            "Origin movement with constant size must confirm window drag"
        )
        expect(
            WindowDragMonitor.evaluateConfirmedWindowDrag(
                initialFrameAX: initialWin,
                currentFrameAX: CGRect(x: 200, y: 150, width: 940, height: 600)
            ) == .rejectedResizeOrSelection,
            "Width change must reject drag snapping (window resize)"
        )
        expect(
            WindowDragMonitor.evaluateConfirmedWindowDrag(
                initialFrameAX: initialWin,
                currentFrameAX: initialWin
            ) == .pending,
            "Unchanged frame with zero pointer movement must stay pending"
        )
        expect(
            WindowDragMonitor.evaluateConfirmedWindowDrag(
                initialFrameAX: initialWin,
                currentFrameAX: initialWin,
                pointerDistance: 28
            ) == .pending,
            "Unchanged frame after >= 18pt pointer movement must remain pending so delayed Electron/custom-titlebar drags can confirm once the window moves"
        )
        expect(
            !MainWindowController.shared.ensureWindow().isMovableByWindowBackground,
            "ToolboxWindow must keep isMovableByWindowBackground=false so text selection never moves the window"
        )
        let snappedFrameForRestoreTest = CGRect(x: 0, y: 25, width: 720, height: 875)
        let preSnapFrameForRestoreTest = CGRect(x: 200, y: 150, width: 900, height: 600)
        expect(
            WindowDragMonitor.shouldTriggerMidDragSizeRestore(
                currentFrameAX: snappedFrameForRestoreTest,
                preSnapFrameAX: preSnapFrameForRestoreTest,
                dragDistance: 6
            ),
            "Confirmed drag >= 3pt away from a differently sized snapped frame must trigger mid-drag animated size restore"
        )
        expect(
            !WindowDragMonitor.shouldTriggerMidDragSizeRestore(
                currentFrameAX: snappedFrameForRestoreTest,
                preSnapFrameAX: preSnapFrameForRestoreTest,
                dragDistance: 2.5
            ),
            "Drag distance < 3pt must not trigger mid-drag size restore yet"
        )
        expect(
            !WindowDragMonitor.shouldTriggerMidDragSizeRestore(
                currentFrameAX: CGRect(x: 0, y: 25, width: 902, height: 598),
                preSnapFrameAX: preSnapFrameForRestoreTest,
                dragDistance: 12
            ),
            "Window already within 4pt of pre-snap size must skip mid-drag size restore"
        )
        expect(
            !WindowDragMonitor.shouldReleaseTopPullAwaySuppression(
                downPointAX: CGPoint(x: 600, y: 30),
                pointerAX: CGPoint(x: 620, y: 33),
                velocityY: 120,
                usableMinY: 25,
                topTriggerBand: 18
            ),
            "Diagonal downward pull away from top edge must keep top-edge suppression active"
        )
        expect(
            !WindowDragMonitor.shouldReleaseTopPullAwaySuppression(
                downPointAX: CGPoint(x: 600, y: 30),
                pointerAX: CGPoint(x: 625, y: 30),
                velocityY: 0,
                usableMinY: 25,
                topTriggerBand: 18
            ),
            "Horizontal drag inside top band must not prematurely activate Top Edge Panel"
        )
        expect(
            WindowDragMonitor.shouldReleaseTopPullAwaySuppression(
                downPointAX: CGPoint(x: 600, y: 30),
                pointerAX: CGPoint(x: 600, y: 55),
                velocityY: 150,
                usableMinY: 25,
                topTriggerBand: 18
            ),
            "Pulling clearly below top trigger band must release top pull-away suppression"
        )
        expect(
            WindowDragMonitor.shouldReleaseTopPullAwaySuppression(
                downPointAX: CGPoint(x: 600, y: 36),
                pointerAX: CGPoint(x: 600, y: 31),
                velocityY: -90,
                usableMinY: 25,
                topTriggerBand: 18
            ),
            "Intentionally pushing upward toward the top edge must release top pull-away suppression"
        )

        // 3. Inter-display pass-through suppression across shared seams vs outer boundaries
        let leftDisp = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let rightDisp = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
        let bothDisplays = [leftDisp, rightDisp]
        expect(
            WindowDragMonitor.shouldSuppressSharedEdgeSnap(
                pointerAX: CGPoint(x: 1502, y: 400),
                velocityX: 920,
                velocityY: 0,
                displayFrameAX: leftDisp,
                allDisplayFramesAX: bothDisplays
            ),
            "Fast rightward transit across shared seam into rightDisp must suppress outgoing edge snap"
        )
        expect(
            !WindowDragMonitor.shouldSuppressSharedEdgeSnap(
                pointerAX: CGPoint(x: 1502, y: 400),
                velocityX: 120,
                velocityY: 0,
                displayFrameAX: leftDisp,
                allDisplayFramesAX: bothDisplays
            ),
            "Slow deliberate approach near shared seam must allow edge snap"
        )
        expect(
            !WindowDragMonitor.shouldSuppressSharedEdgeSnap(
                pointerAX: CGPoint(x: 5, y: 400),
                velocityX: -1100,
                velocityY: 0,
                displayFrameAX: leftDisp,
                allDisplayFramesAX: bothDisplays
            ),
            "Fast transit against outer unshared left edge must NOT suppress snap"
        )

        // 4. Built-in template -> cell resolution & Maximize edge-to-edge behavior
        let dropDispSig = DisplaySignature(localizedName: "Drop Test Display")
        let dropDisp = ConnectedDisplay(
            displayID: 91,
            signature: dropDispSig,
            frameAppKit: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrameAppKit: CGRect(x: 0, y: 0, width: 1440, height: 875),
            frameAX: CGRect(x: 0, y: 0, width: 1440, height: 900),
            usableAppKit: CGRect(x: 0, y: 0, width: 1440, height: 875),
            usableAX: usable,
            safeAreaInsets: SafeAreaInsets(),
            isMain: true,
            primaryScreenHeight: 900
        )
        let halvesLayout = DisplayLayoutConfig(
            display: dropDispSig,
            presetID: DisplayPresetKind.halves.rawValue,
            division: DisplayPresetKind.halves.defaultDivision
        )
        for preset in DisplayPresetKind.builtInTemplates {
            for spacing in [GapConfig(), GapConfig(outerMarginPoints: 12, innerGapPoints: 12)] {
                let cells = SnapGeometry.resolveTemplateZones(
                    preset: preset,
                    usableAXRect: dropDisp.usableAX,
                    primaryScreenHeight: 900,
                    gaps: spacing
                )
                expect(
                    cells.count == preset.zoneCount,
                    "Template \(preset.label) must resolve to \(preset.zoneCount) cells (got \(cells.count))"
                )
                for (i, cell) in cells.enumerated() {
                    expect(
                        dropDisp.usableAX.insetBy(dx: -1, dy: -1).contains(cell.frameInAX),
                        "Template \(preset.label) cell \(i) must stay inside usableAXRect"
                    )
                    for j in (i + 1)..<cells.count {
                        let inter = cell.frameInAX.intersection(cells[j].frameInAX)
                        expect(
                            inter.isNull || inter.width <= 1 || inter.height <= 1,
                            "Template \(preset.label) cells \(i) and \(j) must not overlap"
                        )
                    }
                }
            }
        }
        let maximizeWithSpacing = SnapGeometry.resolveUniversalOrBuiltInZone(
            id: "universal:maximize",
            usableAXRect: dropDisp.usableAX,
            primaryScreenHeight: 900,
            gaps: GapConfig(outerMarginPoints: 16, innerGapPoints: 16)
        )
        expect(
            maximizeWithSpacing?.frameInAX == dropDisp.usableAX,
            "Maximize must always fill usableAXRect edge-to-edge even with 16pt Tile Spacing"
        )

        // 5. Top edge always Maximizes and bottom edge stays inert (while bottom corners still snap)
        let defaultDragCfg = DragSnapConfig()
        let topEdgeDefault = SnapGeometry.hitTestEdgeOrCorner(
            pointerAX: CGPoint(x: 720, y: 2),
            screenFrameAX: dropDisp.frameAX,
            usableAXRect: dropDisp.usableAX,
            primaryScreenHeight: 900,
            dragConfig: defaultDragCfg,
            gaps: GapConfig(),
            layout: halvesLayout
        )
        let bottomEdgeDefault = SnapGeometry.hitTestEdgeOrCorner(
            pointerAX: CGPoint(x: 720, y: 896),
            screenFrameAX: dropDisp.frameAX,
            usableAXRect: dropDisp.usableAX,
            primaryScreenHeight: 900,
            dragConfig: defaultDragCfg,
            gaps: GapConfig(),
            layout: halvesLayout
        )
        let bottomRightCorner = SnapGeometry.hitTestEdgeOrCorner(
            pointerAX: CGPoint(x: 1435, y: 895),
            screenFrameAX: dropDisp.frameAX,
            usableAXRect: dropDisp.usableAX,
            primaryScreenHeight: 900,
            dragConfig: defaultDragCfg,
            gaps: GapConfig(),
            layout: halvesLayout
        )
        expect(topEdgeDefault?.id == "universal:maximize", "Top edge drag must always target Maximize")
        expect(bottomEdgeDefault == nil, "Bottom edge drag must always stay inert")
        expect(bottomRightCorner?.id == "preset:bottom_right", "Bottom-right corner drag must still target Bottom Right")

        let leftDockUsable = CGRect(x: 80, y: 25, width: 1360, height: 875)
        let leftDockEdgeHit = SnapGeometry.hitTestEdgeOrCorner(
            pointerAX: CGPoint(x: 84, y: 450),
            screenFrameAX: dropDisp.frameAX,
            usableAXRect: leftDockUsable,
            primaryScreenHeight: 900,
            dragConfig: defaultDragCfg,
            gaps: GapConfig(),
            layout: halvesLayout
        )
        expect(leftDockEdgeHit?.id == "cell:0:0", "Left Dock boundary drag must snap to left zone (got \(String(describing: leftDockEdgeHit?.id)))")

        let rightDockUsable = CGRect(x: 0, y: 25, width: 1360, height: 875)
        let rightDockEdgeHit = SnapGeometry.hitTestEdgeOrCorner(
            pointerAX: CGPoint(x: 1354, y: 450),
            screenFrameAX: dropDisp.frameAX,
            usableAXRect: rightDockUsable,
            primaryScreenHeight: 900,
            dragConfig: defaultDragCfg,
            gaps: GapConfig(),
            layout: halvesLayout
        )
        expect(rightDockEdgeHit?.id == "cell:1:0", "Right Dock boundary drag must snap to right zone (got \(String(describing: rightDockEdgeHit?.id)))")

        expect(
            SnapGeometry.easeOutCubic(0) == 0
                && SnapGeometry.easeOutCubic(1) == 1
                && abs(SnapGeometry.easeOutCubic(0.5) - 0.875) < 0.0001,
            "easeOutCubic must match cubic ease-out curve at 0, 0.5, and 1"
        )
        let animRectStart = CGRect(x: 0, y: 25, width: 720, height: 875)
        let animRectEnd = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let animRectMid = SnapGeometry.interpolatedRect(from: animRectStart, to: animRectEnd, progress: 0.5)
        expect(
            SnapGeometry.interpolatedRect(from: animRectStart, to: animRectEnd, progress: 0) == animRectStart
                && animRectMid.width == 1350
                && SnapGeometry.interpolatedRect(from: animRectStart, to: animRectEnd, progress: 1) == animRectEnd,
            "interpolatedRect must interpolate smoothly between start and end frames"
        )
        expect(
            SnapGeometry.interpolatedSize(from: animRectStart.size, to: CGSize(width: 900, height: 600), progress: 1) == CGSize(width: 900, height: 600),
            "interpolatedSize at progress 1.0 must reach target size"
        )

        // 6. Zone min-size pre-flight evaluation (large-min-size app vs shrinkable 340x328 Toolbox window)
        let laptopUsable = CGRect(x: 0, y: 32, width: 1728, height: 1017)
        let largeMinApp = CGSize(width: 820, height: 588)
        let toolboxCompactMin = CGSize(width: 340, height: 328)
        let halfTarget = CGRect(x: 8, y: 40, width: 852, height: 1001)
        let thirdTarget = CGRect(x: 8, y: 40, width: 565, height: 1001)
        let bottomRightQuarterTarget = CGRect(x: 868, y: 545, width: 852, height: 496)
        expect(
            SnapGeometry.evaluateMinSizeFit(targetFrameAX: halfTarget, minSize: largeMinApp, usableAXRect: laptopUsable) == nil,
            "Half zone (852x1001) must fit 820x588 window without min-size warning"
        )
        expect(
            SnapGeometry.evaluateMinSizeFit(targetFrameAX: thirdTarget, minSize: toolboxCompactMin, usableAXRect: laptopUsable) == nil
                && SnapGeometry.evaluateMinSizeFit(targetFrameAX: bottomRightQuarterTarget, minSize: toolboxCompactMin, usableAXRect: laptopUsable) == nil,
            "Toolbox 340x328 min size must fit cleanly in laptop thirds and quarters"
        )
        let thirdWarning = SnapGeometry.evaluateMinSizeFit(targetFrameAX: thirdTarget, minSize: largeMinApp, usableAXRect: laptopUsable)
        expect(
            thirdWarning != nil && thirdWarning!.exceedsWidth && !thirdWarning!.exceedsHeight && thirdWarning!.clampedFrameAX.width == 820,
            "Third zone (565pt wide) must warn on width for 820x588 window (got \(String(describing: thirdWarning)))"
        )
        let quarterWarning = SnapGeometry.evaluateMinSizeFit(targetFrameAX: bottomRightQuarterTarget, minSize: largeMinApp, usableAXRect: laptopUsable)
        expect(
            quarterWarning != nil && !quarterWarning!.exceedsWidth && quarterWarning!.exceedsHeight && quarterWarning!.clampedFrameAX.height == 588 && quarterWarning!.clampedFrameAX.maxY <= laptopUsable.maxY,
            "Quarter zone (496pt tall) must warn on height and clamp inside usable rect (got \(String(describing: quarterWarning)))"
        )

        // 7. Hold-to-preview keyboard state cycling and modifier release checks
        let chord: [KeyModifier] = [.control, .option, .command]
        var kbState = KeyboardPreviewState(target: .directional(.leftHalf), requiredModifiers: chord)
        expect(kbState.directionalStep == 0, "Initial directional preview step must be 0")
        kbState.apply(nextTarget: .directional(.leftHalf), requiredModifiers: chord, cycleEnabled: true)
        expect(kbState.directionalStep == 1, "Second Left tap must advance preview step to 1 (2/3)")
        kbState.apply(nextTarget: .directional(.leftHalf), requiredModifiers: chord, cycleEnabled: true)
        expect(kbState.directionalStep == 2, "Third Left tap must advance preview step to 2 (1/3)")
        kbState.apply(nextTarget: .directional(.leftHalf), requiredModifiers: chord, cycleEnabled: true)
        expect(kbState.directionalStep == 3, "Fourth Left tap must advance preview step to 3 (centered 1/3)")
        kbState.apply(nextTarget: .directional(.leftHalf), requiredModifiers: chord, cycleEnabled: true)
        expect(kbState.directionalStep == 0, "Fifth Left tap must wrap back to step 0 (1/2)")
        kbState.apply(nextTarget: .directional(.rightHalf), requiredModifiers: chord, cycleEnabled: true)
        expect(kbState.directionalAction == .rightHalf && kbState.directionalStep == 0, "Switching direction must reset step to 0")
        kbState.apply(nextTarget: .preset(id: "universal:maximize", fallbackName: "Maximize"), requiredModifiers: chord, cycleEnabled: true)
        expect(kbState.directionalAction == nil, "Preset target must clear directionalAction")
        expect(
            KeyboardPreviewState.modifiersStillHeld(chord, liveFlags: [.maskControl, .maskAlternate, .maskCommand]),
            "modifiersStillHeld must return true while all chord modifiers remain held"
        )
        expect(
            !KeyboardPreviewState.modifiersStillHeld(chord, liveFlags: [.maskControl, .maskCommand]),
            "modifiersStillHeld must return false when any chord modifier is released"
        )
        expect(
            !KeyboardPreviewState.modifiersStillHeld([], liveFlags: [.maskControl]),
            "modifiersStillHeld must return false for unmodified shortcuts"
        )
        expect(
            KeyboardSnapPreviewTap.isCancelKeyCode(UInt16(kVK_Delete))
                && KeyboardSnapPreviewTap.isCancelKeyCode(UInt16(kVK_ForwardDelete))
                && KeyboardSnapPreviewTap.isCancelKeyCode(UInt16(kVK_Escape))
                && KeyboardSnapPreviewTap.isCancelKeyCode(UInt16(kVK_ANSI_KeypadClear)),
            "KeyboardSnapPreviewTap.isCancelKeyCode must accept Delete, Forward Delete, Escape, and Keypad Clear"
        )
        expect(
            !KeyboardSnapPreviewTap.isCancelKeyCode(UInt16(kVK_LeftArrow))
                && !KeyboardSnapPreviewTap.isCancelKeyCode(UInt16(kVK_Return)),
            "KeyboardSnapPreviewTap.isCancelKeyCode must ignore directional and snap keys"
        )
        expect(
            WindowSnapperModule.shouldSuppressPostCancelRestore(now: 100.1, cancelUptime: 100.0)
                && !WindowSnapperModule.shouldSuppressPostCancelRestore(now: 100.5, cancelUptime: 100.0)
                && !WindowSnapperModule.shouldSuppressPostCancelRestore(now: 100.1, cancelUptime: 0),
            "shouldSuppressPostCancelRestore must guard briefly after cancel and expire after grace interval"
        )
    }
    static func testWindowSnapperDisplayRegistryAndUndoStack() {
        // 1. DisplayRegistry matching: exact UUID, identical-monitor collision fallback, topology matching
        let builtin = DisplaySignature(
            uuidString: "UUID-BUILTIN",
            vendorNumber: 1552,
            modelNumber: 40998,
            serialNumber: 0,
            localizedName: "Built-in Retina Display",
            arrangementIndex: 0
        )
        let dellLeft = DisplaySignature(
            uuidString: "UUID-DELL-1",
            vendorNumber: 4268,
            modelNumber: 16800,
            serialNumber: 0,
            localizedName: "DELL U2723QE",
            arrangementIndex: 1
        )
        let dellRight = DisplaySignature(
            uuidString: "UUID-DELL-2",
            vendorNumber: 4268,
            modelNumber: 16800,
            serialNumber: 0,
            localizedName: "DELL U2723QE",
            arrangementIndex: 2
        )

        let candidates = [builtin, dellLeft, dellRight]
        expect(DisplayRegistry.matchDisplay(for: dellRight, among: candidates) == dellRight, "Exact UUID match must resolve dellRight")

        // Simulated Apple Silicon identical-monitor UUID swap after wake: UUID changed, slot/hardware matches
        let dellRightSwapped = DisplaySignature(
            uuidString: "UUID-NEW-SWAPPED",
            vendorNumber: 4268,
            modelNumber: 16800,
            serialNumber: 0,
            localizedName: "DELL U2723QE",
            arrangementIndex: 2
        )
        expect(
            DisplayRegistry.matchDisplay(for: dellRightSwapped, among: candidates) == dellRight,
            "Hardware tuple + arrangementIndex fallback must resolve right-side identical Dell monitor"
        )
        expect(
            DisplayRegistry.topologiesMatch(bound: [builtin, dellLeft], connected: [dellLeft, builtin]),
            "topologiesMatch must match connected displays regardless of array order"
        )
        expect(
            !DisplayRegistry.topologiesMatch(bound: [builtin, dellLeft, dellRight], connected: [builtin]),
            "topologiesMatch must return false when external displays are unplugged"
        )

        // 2. Atomic Undo stack: single snap, grouped Profile batch, drag-away lookup, maxDepth eviction
        var stack = WindowSnapUndoStack(maxDepth: 5)
        let preDragRect = CGRect(x: 120, y: 120, width: 1000, height: 700)
        let snappedRect = CGRect(x: 0, y: 32, width: 720, height: 900)
        let item1 = WindowSnapUndoItem(
            pid: 1001,
            bundleIdentifier: "com.apple.Safari",
            appName: "Safari",
            windowTitle: "Docs",
            initialFrameAX: preDragRect,
            afterFrameAX: snappedRect,
            zoneName: "Left Half"
        )
        stack.pushSingle(item1)

        if let foundPreSnap = stack.latestPreSnapItem(forPID: 1001, windowTitle: "Docs", currentFrameAX: snappedRect) {
            expect(foundPreSnap.initialFrameAX == preDragRect, "Pre-snap drag-away lookup must return initialFrameAX captured before drag")
        } else {
            failures.append("latestPreSnapItem failed to match recently snapped window")
        }

        let profA = WindowSnapUndoItem(
            pid: 2001,
            bundleIdentifier: "com.microsoft.VSCode",
            appName: "VS Code",
            windowTitle: "Toolbox",
            initialFrameAX: CGRect(x: 50, y: 50, width: 900, height: 650),
            afterFrameAX: CGRect(x: 0, y: 32, width: 1100, height: 900),
            zoneName: "Left 2/3"
        )
        let profB = WindowSnapUndoItem(
            pid: 2002,
            bundleIdentifier: "com.apple.Terminal",
            appName: "Terminal",
            windowTitle: "zsh",
            initialFrameAX: CGRect(x: 300, y: 200, width: 600, height: 400),
            afterFrameAX: CGRect(x: 1108, y: 32, width: 540, height: 900),
            zoneName: "Right 1/3"
        )
        stack.pushBatch(title: "Profile 'Coding'", isProfileBatch: true, items: [profA, profB])
        expect(stack.batches.count == 2, "Stack should hold single + profile batch")

        let poppedProfile = stack.popUndo()
        expect(poppedProfile?.isProfileBatch == true && poppedProfile?.items.count == 2, "popUndo must pop entire multi-window profile batch atomically")
        expect(stack.popUndo()?.items.first?.initialFrameAX == preDragRect, "Second popUndo must return Safari pre-drag frame")
        expect(stack.popUndo() == nil, "Empty stack must return nil")

        // Eviction at maxDepth = 5
        for i in 0..<8 {
            stack.pushSingle(WindowSnapUndoItem(
                pid: Int32(3000 + i),
                bundleIdentifier: "com.test.app",
                appName: "App \(i)",
                windowTitle: "W\(i)",
                initialFrameAX: preDragRect,
                afterFrameAX: snappedRect,
                zoneName: "Zone \(i)"
            ))
        }
        expect(stack.batches.count == 5, "Undo stack must enforce maxDepth=5 (got \(stack.batches.count))")
        expect(stack.batches.first?.items.first?.zoneName == "Zone 7", "Newest batch must stay at top of undo stack")

        // 3. PreSnapFrameStore: remembers original unsnapped size across chained snaps, origin shift & title change
        var preSnapStore = PreSnapFrameStore()
        let origRect = CGRect(x: 180, y: 140, width: 800, height: 600)
        let leftHalfRect = CGRect(x: 0, y: 25, width: 720, height: 900)
        let topMaxRect = CGRect(x: 0, y: 25, width: 1440, height: 900)
        let testBox = AXElementBox(AXUIElementCreateApplication(4242), selfWindowNumber: 777)

        let snap1Win = DiscoveredAXWindow(
            pid: 4242,
            windowNumber: 777,
            bundleIdentifier: "com.apple.Safari",
            appName: "Safari",
            title: "Original Tab",
            frameAX: origRect,
            isFullscreen: false,
            isMinimized: false,
            elementBox: testBox
        )
        let effOrig1 = preSnapStore.lookupOriginalFrameIfSnapped(for: snap1Win) ?? snap1Win.frameAX
        preSnapStore.recordSnap(window: snap1Win, preSnapFrameAX: effOrig1, appliedFrameAX: leftHalfRect)

        // Chained second snap from Left Half -> Top Maximize must preserve original 800x600 size
        let snap2Win = DiscoveredAXWindow(
            pid: 4242,
            windowNumber: 777,
            bundleIdentifier: "com.apple.Safari",
            appName: "Safari",
            title: "Original Tab",
            frameAX: leftHalfRect,
            isFullscreen: false,
            isMinimized: false,
            elementBox: testBox
        )
        let effOrig2 = preSnapStore.lookupOriginalFrameIfSnapped(for: snap2Win) ?? snap2Win.frameAX
        expect(effOrig2 == origRect, "Chained snap must preserve initial 800x600 frame (got \(effOrig2))")
        preSnapStore.recordSnap(window: snap2Win, preSnapFrameAX: effOrig2, appliedFrameAX: topMaxRect)

        // Dragging away: origin moved by 120pt and title changed, size still Top Maximize -> must return 800x600
        let draggedAwayWin = DiscoveredAXWindow(
            pid: 4242,
            windowNumber: 777,
            bundleIdentifier: "com.apple.Safari",
            appName: "Safari",
            title: "Renamed Tab",
            frameAX: CGRect(x: topMaxRect.minX + 120, y: topMaxRect.minY + 120, width: topMaxRect.width, height: topMaxRect.height),
            isFullscreen: false,
            isMinimized: false,
            elementBox: testBox
        )
        expect(
            preSnapStore.lookupOriginalFrameIfSnapped(for: draggedAwayWin) == origRect,
            "PreSnapFrameStore must look up original 800x600 frame despite 120pt origin shift and title change"
        )

        preSnapStore.clearRecord(for: draggedAwayWin)
        expect(
            preSnapStore.lookupOriginalFrameIfSnapped(for: draggedAwayWin) == nil,
            "PreSnapFrameStore.clearRecord must clear restored window record"
        )

        // 4. Detached release origin alignment & idempotent hideDragOverlays
        let usableArea = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let inBoundsFrame = CGRect(x: -100, y: 120, width: 800, height: 600)
        expect(
            WindowDragMonitor.detachedReleaseOriginIfNeeded(
                liveFrameAX: inBoundsFrame,
                releasePointAX: CGPoint(x: 420, y: 140),
                horizontalGrabRatio: 0.5,
                usableAXRect: usableArea
            ) == nil,
            "detachedReleaseOriginIfNeeded must return nil when pointer remains within restored window bounds"
        )

        let shrunkLeftFrame = CGRect(x: 0, y: 160, width: 600, height: 500)
        let detachedAligned = WindowDragMonitor.detachedReleaseOriginIfNeeded(
            liveFrameAX: shrunkLeftFrame,
            releasePointAX: CGPoint(x: 1220, y: 180),
            horizontalGrabRatio: 0.85,
            usableAXRect: usableArea
        )
        expect(
            detachedAligned == CGPoint(x: 710, y: 160),
            "detachedReleaseOriginIfNeeded must re-center horizontally under detached cursor while preserving liveFrameAX.minY (got \(String(describing: detachedAligned)))"
        )

        ZoneOverlayController.shared.hideDragOverlays()
        ZoneOverlayController.shared.hideDragOverlays()
        expect(
            !ZoneOverlayController.shared.anyPassivePanelIsVisibleForTesting(),
            "Repeated hideDragOverlays must leave passive overlay panels hidden"
        )
    }
    static func testWindowDragMonitorEndToEndLifecycle() {
        DisplayRegistry.shared.refresh()
        let usable = DisplayRegistry.shared.mainDisplay()?.usableAX ?? CGRect(x: 0, y: 25, width: 1440, height: 875)
        let originalFrame = CGRect(
            x: usable.minX + 120,
            y: usable.minY + 120,
            width: max(400, round(usable.width * 0.45)),
            height: max(300, round(usable.height * 0.55))
        )
        let leftHalfFrame = CGRect(
            x: usable.minX,
            y: usable.minY,
            width: round(usable.width * 0.5),
            height: usable.height
        )
        let fakePID: pid_t = ProcessInfo.processInfo.processIdentifier + 50001
        let fakeBox = AXElementBox(AXUIElementCreateApplication(fakePID))

        let makeWindow: (Int, CGRect) -> DiscoveredAXWindow = { winNum, frame in
            DiscoveredAXWindow(
                pid: fakePID,
                windowNumber: winNum,
                bundleIdentifier: "com.example.testapp",
                appName: "TestApp",
                title: "Document",
                frameAX: frame,
                isFullscreen: false,
                isMinimized: false,
                elementBox: fakeBox
            )
        }

        var store = PreSnapFrameStore()
        let axController = AXWindowController()
        let monitor = WindowDragMonitor(axController: axController)
        var cfg = WindowSnapperConfig()
        cfg.enabled = true
        cfg.drag.enabled = true
        cfg.windowAnimationSpeed = .smooth
        cfg.topEdgePanel.enabled = true
        cfg.topEdgePanel.triggerDistancePoints = 44
        monitor.updateConfig(cfg)

        var midDragRestores: [(size: CGSize, speed: WindowAnimationSpeed)] = []
        var unsnapCommits: [CGSize] = []
        monitor.preSnapLookup = { win in
            store.lookupOriginalFrameIfSnapped(for: win)
        }
        monitor.onMidDragResizeRequestedForTesting = { size, speed in
            midDragRestores.append((size, speed))
        }
        monitor.onUnsnapCommitted = { _, preSnapRect, _, _ in
            unsnapCommits.append(preSnapRect.size)
        }
        monitor.onExternalMaximizeDetected = { winNum, pid, bundleID, preFrame, postFrame in
            let dummy = makeWindow(winNum ?? 0, preFrame)
            let effectiveOriginal = store.lookupOriginalFrameIfSnapped(for: dummy, currentSizeAX: preFrame.size) ?? preFrame
            store.recordSnap(
                pid: pid,
                windowNumber: winNum,
                bundleIdentifier: bundleID,
                preSnapFrameAX: effectiveOriginal,
                appliedFrameAX: postFrame
            )
        }
        monitor.onExternalUnmaximizeDetected = { winNum, pid, _ in
            store.clearRecord(pid: pid, windowNumber: winNum, sizeAX: nil)
        }

        // 1. Pulling a Toolbox-snapped window off Left Half triggers animated mid-drag size restore
        let leftWin = makeWindow(990001, leftHalfFrame)
        store.recordSnap(window: leftWin, preSnapFrameAX: originalFrame, appliedFrameAX: leftHalfFrame)
        let leftGrabStart = CGPoint(x: leftHalfFrame.midX, y: usable.minY + 120)
        monitor.beginSimulatedDragSessionForTesting(
            downPointAX: leftGrabStart,
            window: leftWin,
            initialFrameAX: leftHalfFrame,
            timestamp: 1.0
        )
        let leftStep = monitor.advanceSimulatedDragForTesting(
            pointerAX: CGPoint(x: leftGrabStart.x + 24, y: leftGrabStart.y + 40),
            liveWindowFrameAX: leftHalfFrame.offsetBy(dx: 24, dy: 40),
            timestamp: 1.05
        )
        expect(
            leftStep.confirmation == .confirmedMove
                && midDragRestores.count == 1
                && midDragRestores.first?.size == originalFrame.size
                && midDragRestores.first?.speed == .smooth,
            "Pulling a snapped window off Left Half must confirm move and request animated mid-drag resize back to pre-snap size"
        )
        monitor.finishSimulatedDragForTesting(
            releasePointAX: CGPoint(x: leftGrabStart.x + 80, y: leftGrabStart.y + 80),
            timestamp: 1.15
        )
        expect(unsnapCommits.count == 1, "Releasing unsnapped window outside zones must commit unsnap")

        // 2. Pulling a Toolbox-maximized window down from the top edge animates size restore & keeps Top Edge Panel closed
        midDragRestores.removeAll()
        let maxWin = makeWindow(990002, usable)
        store.recordSnap(window: maxWin, preSnapFrameAX: originalFrame, appliedFrameAX: usable)
        let topGrabStart = CGPoint(x: usable.midX, y: usable.minY + 10)
        monitor.beginSimulatedDragSessionForTesting(
            downPointAX: topGrabStart,
            window: maxWin,
            initialFrameAX: usable,
            timestamp: 2.0
        )
        let maxPull1 = monitor.advanceSimulatedDragForTesting(
            pointerAX: CGPoint(x: usable.midX + 6, y: usable.minY + 16),
            liveWindowFrameAX: usable.offsetBy(dx: 6, dy: 6),
            timestamp: 2.03
        )
        expect(
            maxPull1.confirmation == .confirmedMove
                && !maxPull1.topPanelVisible
                && midDragRestores.count == 1
                && midDragRestores.first?.size == originalFrame.size,
            "Pulling down from Maximize must animate back to original size without opening the Top Edge Panel"
        )
        let maxPull2 = monitor.advanceSimulatedDragForTesting(
            pointerAX: CGPoint(x: usable.midX + 18, y: usable.minY + 28),
            liveWindowFrameAX: usable.offsetBy(dx: 18, dy: 18),
            timestamp: 2.06
        )
        expect(
            !maxPull2.topPanelVisible,
            "Continuing downward pull from Maximize inside top band must keep Top Edge Panel suppressed"
        )
        monitor.finishSimulatedDragForTesting(
            releasePointAX: CGPoint(x: usable.midX + 30, y: usable.minY + 160),
            timestamp: 2.16
        )

        // 3. Double-clicking titlebar to maximize records pre-zoom size, and pulling off restores it
        midDragRestores.removeAll()
        let zoomWinNum = 990003
        monitor.handleExternalZoomTransition(
            windowNumber: zoomWinNum,
            pid: fakePID,
            bundleIdentifier: "com.example.testapp",
            preClickFrameAX: originalFrame,
            postClickFrameAX: usable,
            displayUsableAX: usable
        )
        let zoomedWin = makeWindow(zoomWinNum, usable)
        expect(
            store.lookupOriginalFrameIfSnapped(for: zoomedWin) == originalFrame,
            "Double-click maximize transition must store original pre-zoom frame in PreSnapFrameStore"
        )
        monitor.beginSimulatedDragSessionForTesting(
            downPointAX: CGPoint(x: usable.midX, y: usable.minY + 10),
            window: zoomedWin,
            initialFrameAX: usable,
            timestamp: 3.0
        )
        let zoomedPull = monitor.advanceSimulatedDragForTesting(
            pointerAX: CGPoint(x: usable.midX + 12, y: usable.minY + 22),
            liveWindowFrameAX: usable.offsetBy(dx: 12, dy: 12),
            timestamp: 3.05
        )
        expect(
            zoomedPull.confirmation == .confirmedMove
                && !zoomedPull.topPanelVisible
                && midDragRestores.count == 1
                && midDragRestores.first?.size == originalFrame.size,
            "Dragging away from macOS double-click maximize must animate back to pre-zoom size without opening Top Edge Panel"
        )
        monitor.finishSimulatedDragForTesting(
            releasePointAX: CGPoint(x: usable.midX + 40, y: usable.minY + 180),
            timestamp: 3.15
        )

        // 4. Double-clicking again to un-maximize clears PreSnapFrameStore record
        monitor.handleExternalZoomTransition(
            windowNumber: zoomWinNum,
            pid: fakePID,
            bundleIdentifier: "com.example.testapp",
            preClickFrameAX: usable,
            postClickFrameAX: originalFrame,
            displayUsableAX: usable
        )
        expect(
            store.lookupOriginalFrameIfSnapped(for: zoomedWin) == nil,
            "Double-click un-maximize transition must clear stored pre-snap record"
        )

        // 5. Delayed Electron/custom-titlebar drag confirms once window moves after 30pt pointer lead
        midDragRestores.removeAll()
        let delayedWin = makeWindow(990004, leftHalfFrame)
        store.recordSnap(window: delayedWin, preSnapFrameAX: originalFrame, appliedFrameAX: leftHalfFrame)
        let delayedGrab = CGPoint(x: leftHalfFrame.midX, y: usable.minY + 16)
        monitor.beginSimulatedDragSessionForTesting(
            downPointAX: delayedGrab,
            window: delayedWin,
            initialFrameAX: leftHalfFrame,
            timestamp: 4.0
        )
        let leadPhase = monitor.advanceSimulatedDragForTesting(
            pointerAX: CGPoint(x: delayedGrab.x + 30, y: delayedGrab.y + 10),
            liveWindowFrameAX: leftHalfFrame,
            timestamp: 4.02
        )
        expect(
            leadPhase.confirmation == .pending,
            "Delayed Electron drag with 30pt pointer lead before window moves must remain pending"
        )
        let catchUpPhase = monitor.advanceSimulatedDragForTesting(
            pointerAX: CGPoint(x: delayedGrab.x + 35, y: delayedGrab.y + 15),
            liveWindowFrameAX: leftHalfFrame.offsetBy(dx: 5, dy: 5),
            timestamp: 4.05
        )
        expect(
            catchUpPhase.confirmation == .confirmedMove
                && midDragRestores.count == 1
                && midDragRestores.first?.size == originalFrame.size,
            "Delayed Electron drag must confirm and trigger mid-drag restore as soon as window moves"
        )
        monitor.finishSimulatedDragForTesting(
            releasePointAX: CGPoint(x: usable.midX, y: usable.midY),
            timestamp: 4.15
        )

        // 6. Text selection inside snapped window triggers neither mid-drag resize nor unsnap commit
        midDragRestores.removeAll()
        unsnapCommits.removeAll()
        let selectionWin = makeWindow(990005, leftHalfFrame)
        store.recordSnap(window: selectionWin, preSnapFrameAX: originalFrame, appliedFrameAX: leftHalfFrame)
        let selectStart = CGPoint(x: leftHalfFrame.midX, y: usable.midY)
        monitor.beginSimulatedDragSessionForTesting(
            downPointAX: selectStart,
            window: selectionWin,
            initialFrameAX: leftHalfFrame,
            timestamp: 5.0
        )
        let selectEnd = monitor.advanceSimulatedDragForTesting(
            pointerAX: CGPoint(x: selectStart.x + 80, y: selectStart.y + 20),
            liveWindowFrameAX: leftHalfFrame,
            timestamp: 5.10
        )
        expect(
            selectEnd.confirmation == .pending && midDragRestores.isEmpty,
            "Text selection inside snapped window must not trigger mid-drag size restore"
        )
        monitor.finishSimulatedDragForTesting(
            releasePointAX: CGPoint(x: selectStart.x + 80, y: selectStart.y + 20),
            timestamp: 5.15
        )
        expect(
            unsnapCommits.isEmpty,
            "Releasing text selection inside snapped window must never trigger unsnap commit"
        )

        // 7. PreSnapFrameStore JSON save/load persistence preserves live PIDs and prunes dead PIDs
        let tmpStoreURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("toolbox-presnap-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpStoreURL) }
        var persistedStore = PreSnapFrameStore()
        let liveWin = makeWindow(990006, leftHalfFrame)
        let deadPID: pid_t = fakePID + 999
        let deadWin = DiscoveredAXWindow(
            pid: deadPID,
            windowNumber: 990007,
            bundleIdentifier: "com.example.dead",
            appName: "DeadApp",
            title: "Gone",
            frameAX: leftHalfFrame,
            isFullscreen: false,
            isMinimized: false,
            elementBox: fakeBox
        )
        persistedStore.recordSnap(window: liveWin, preSnapFrameAX: originalFrame, appliedFrameAX: leftHalfFrame)
        persistedStore.recordSnap(window: deadWin, preSnapFrameAX: originalFrame, appliedFrameAX: leftHalfFrame)
        persistedStore.save(to: tmpStoreURL)
        let reloadedStore = PreSnapFrameStore.load(from: tmpStoreURL, livePIDs: [fakePID])
        expect(
            reloadedStore.lookupOriginalFrameIfSnapped(for: liveWin) == originalFrame
                && reloadedStore.lookupOriginalFrameIfSnapped(for: deadWin) == nil,
            "PreSnapFrameStore persistence must survive restart for live PIDs and prune dead PIDs"
        )

        ZoneOverlayController.shared.hideDragOverlays()
        ZoneOverlayController.shared.hideAllPreviews()
    }

    // MARK: - Finder Enhancer Tests
}
