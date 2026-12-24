import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Built-in diagnostic & regression test runner (`Toolbox --self-test`).
/// Runs isolated checks without modifying user config or requiring XCTest.
@MainActor
enum SelfTestRunner {
    static var failures: [String] = []
    private static var currentSuiteName: String = ""

    static let suites: [(name: String, run: @MainActor () -> Void)] = [
        ("testShortcutSpecTokensAndDisplaySpacing", testShortcutSpecTokensAndDisplaySpacing),
        ("testLegacyV1ConfigMigrationAndExtensions", testLegacyV1ConfigMigrationAndExtensions),
        ("testGeneralConfigDefaults", testGeneralConfigDefaults),
        ("testNavigationHistoryAndPreservation", testNavigationHistoryAndPreservation),
        ("testClipboardCaptureDedupConcealedAndPinning", testClipboardCaptureDedupConcealedAndPinning),
        ("testClipboardImageHistory", testClipboardImageHistory),
        ("testClipboardPanelDoesNotHideOnDeactivate", testClipboardPanelDoesNotHideOnDeactivate),
        ("testClipboardDeleteAndPopoverUIState", testClipboardDeleteAndPopoverUIState),
        ("testClipboardDeleteEntryNow", testClipboardDeleteEntryNow),
        ("testClipboardPinnedReordering", testClipboardPinnedReordering),
        ("testKeepAwakePmsetParsing", testKeepAwakePmsetParsing),
        ("testHotKeyManagerRegistrationAndUnregistration", testHotKeyManagerRegistrationAndUnregistration),
        ("testShortcutRecordingCapturesTakenCombosAndNamesOwner", testShortcutRecordingCapturesTakenCombosAndNamesOwner),
        ("testKeyCapRecorderConflictRejectionAndTokens", testKeyCapRecorderConflictRejectionAndTokens),
        ("testRecorderDetectsMacOSReservedShortcut", testRecorderDetectsMacOSReservedShortcut),
        ("testRecorderSecondPressConfirmsTakenCombo", testRecorderSecondPressConfirmsTakenCombo),
        ("testShortcutConflictGateVerdicts", testShortcutConflictGateVerdicts),
        ("testShortcutClickConfirmationNeedsSecondClick", testShortcutClickConfirmationNeedsSecondClick),
        ("testUnsavedShortcutsNeverClearOthers", testUnsavedShortcutsNeverClearOthers),
        ("testCustomCommandsShellExecution", testCustomCommandsShellExecution),
        ("testModuleRegistryAndSettingsViews", testModuleRegistryAndSettingsViews),
        ("testKeepAwakeLifecycle", testKeepAwakeLifecycle),
        ("testKeepAwakePersistentMode", testKeepAwakePersistentMode),
        ("testMasterTogglePauseResumeAndInstantPopover", testMasterTogglePauseResumeAndInstantPopover),
        ("testScrollDirectionConfigAndMigration", testScrollDirectionConfigAndMigration),
        ("testScrollInversionClassificationAndInversion", testScrollInversionClassificationAndInversion),
        ("testScrollDirectionModuleLifecycleAndRegistry", testScrollDirectionModuleLifecycleAndRegistry),
        ("testDockMinimizeWindowsBehaviorAndPreFilter", testDockMinimizeWindowsBehaviorAndPreFilter),
        ("testDockMinimizeDecideMatrix", testDockMinimizeDecideMatrix),
        ("testDockClickTapRunsOffMainThread", testDockClickTapRunsOffMainThread),
        ("testDockClickTapIgnoresBlockedMainThread", testDockClickTapIgnoresBlockedMainThread),
        ("testDockClickTapLookupsIgnoreBlockedMainThread", testDockClickTapLookupsIgnoreBlockedMainThread),
        ("testDockClickTapHandsClickToModule", testDockClickTapHandsClickToModule),
        ("testDockClickTapPressLifecycle", testDockClickTapPressLifecycle),
        ("testDockClickTapReplayGuard", testDockClickTapReplayGuard),
        ("testUpdateManagerAndCustomDialog", testUpdateManagerAndCustomDialog),
        ("testUpdateFeedProbeAndAppcastInvariant", testUpdateFeedProbeAndAppcastInvariant),
        ("testUpdatePromptRevalidation", testUpdatePromptRevalidation),
        ("testUpdateSingleConfirmation", testUpdateSingleConfirmation),
        ("testUpdatePendingRestoreGuard", testUpdatePendingRestoreGuard),
        ("testSparkleStalePromptEndToEnd", testSparkleStalePromptEndToEnd),
        ("testMenuBarCustomizationOrderAndVisibility", testMenuBarCustomizationOrderAndVisibility),
        ("testPortScannerParsersAndElevatedMerge", testPortScannerParsersAndElevatedMerge),
        ("testPortKillerSafetyAndLiveLoopbackListener", testPortKillerSafetyAndLiveLoopbackListener),
        ("testDeveloperModeAndSimulations", testDeveloperModeAndSimulations),
        ("testCleanLockEventFilteringAndLifecycle", testCleanLockEventFilteringAndLifecycle),
        ("testCallControlsConfigAndCoreAudioEnumeration", testCallControlsConfigAndCoreAudioEnumeration),
        ("testCallControlsShortcutRemapper", testCallControlsShortcutRemapper),
        ("testCallControlsTypingMicStateMachine", testCallControlsTypingMicStateMachine),
        ("testCallControlsHotKeyConflictsAndLifecycle", testCallControlsHotKeyConflictsAndLifecycle),
        ("testCallControlsDeveloperSimulation", testCallControlsDeveloperSimulation),
        ("testCallControlsBluetoothMicLock", testCallControlsBluetoothMicLock),
        ("testCallControlsSessionEvidence", testCallControlsSessionEvidence),
        ("testCallControlsRoutingEvidence", testCallControlsRoutingEvidence),
        ("testCallControlsTeamsAndMicSync", testCallControlsTeamsAndMicSync),
        ("testCallControlsVideoStateSync", testCallControlsVideoStateSync),
        ("testScreenOCRConfigAndLifecycle", testScreenOCRConfigAndLifecycle),
        ("testScreenOCREngineRecognition", testScreenOCREngineRecognition),
        ("testMultiScreenOnboardingClipboardScrollAndMicSync", testMultiScreenOnboardingClipboardScrollAndMicSync),
        ("testSupportLinks", testSupportLinks),
        ("testPermissionsFlowAndPointerCursorSheetDealloc", testPermissionsFlowAndPointerCursorSheetDealloc),
        ("testForcedDarkAppearanceAndProminentButtons", testForcedDarkAppearanceAndProminentButtons),
        ("testHUDToastSizingAndPositioning", testHUDToastSizingAndPositioning),
        ("testWindowSnapperGeometryAndCoordinateConversion", testWindowSnapperGeometryAndCoordinateConversion),
        ("testWindowSnapperMinSizeClampingAndDragLogic", testWindowSnapperMinSizeClampingAndDragLogic),
        ("testWindowSnapperFrameWriteSettling", testWindowSnapperFrameWriteSettling),
        ("testWindowSnapperDisplayRegistryAndUndoStack", testWindowSnapperDisplayRegistryAndUndoStack),
        ("testWindowSnapperConfigAndProfiles", testWindowSnapperConfigAndProfiles),
        ("testWindowSnapperHotKeysAndLifecycle", testWindowSnapperHotKeysAndLifecycle),
        ("testWindowSnapperNativeTilingWarning", testWindowSnapperNativeTilingWarning),
        ("testWindowSnapperSettingsLayout", testWindowSnapperSettingsLayout),
        ("testClipboardSettingsLayout", testClipboardSettingsLayout),
        ("testMacOSTilingTipRefreshPublishesOnlyChanges", testMacOSTilingTipRefreshPublishesOnlyChanges),
        ("testMacOSTilingTipTurnOff", testMacOSTilingTipTurnOff),
        ("testWindowSnapperTopEdgePanel", testWindowSnapperTopEdgePanel),
        ("testWindowDragMonitorEndToEndLifecycle", testWindowDragMonitorEndToEndLifecycle),
        ("testFinderEnhancerConfigAndMigration", testFinderEnhancerConfigAndMigration),
        ("testFinderCutStateMachineAndKeyInterceptor", testFinderCutStateMachineAndKeyInterceptor),
        ("testFinderMouseNavigationDecision", testFinderMouseNavigationDecision),
        ("testLastWindowQuitEligibilityAndWindowCounting", testLastWindowQuitEligibilityAndWindowCounting),
        ("testFinderEnhancerModuleLifecycleAndRegistry", testFinderEnhancerModuleLifecycleAndRegistry),
        ("testWindowSwitcherConfigAndMigration", testWindowSwitcherConfigAndMigration),
        ("testWindowEnumeratorFilteringAndMRUOrdering", testWindowEnumeratorFilteringAndMRUOrdering),
        ("testWindowSwitcherSelectionStateMachineAndTapDecisions", testWindowSwitcherSelectionStateMachineAndTapDecisions),
        ("testWindowSwitcherModuleLifecycleAndRegistry", testWindowSwitcherModuleLifecycleAndRegistry),
        ("testShortcutCatalogZeroDefaultCollisionsAndConflicts", testShortcutCatalogZeroDefaultCollisionsAndConflicts),
        ("testShortcutDefaultsReportNothingChanged", testShortcutDefaultsReportNothingChanged),
        ("testShortcutResetKeepsUserCreatedShortcuts", testShortcutResetKeepsUserCreatedShortcuts),
        ("testShortcutResetOneFeature", testShortcutResetOneFeature),
        ("testShortcutsHubCollapseDefaultsAndMemory", testShortcutsHubCollapseDefaultsAndMemory),
        ("testShortcutModifierLevelMapping", testShortcutModifierLevelMapping),
        ("testShortcutPickerCatalogAndConflicts", testShortcutPickerCatalogAndConflicts),
        ("testHyperKeyConfigAndCapsLockRemapperLogic", testHyperKeyConfigAndCapsLockRemapperLogic),
        ("testHyperKeyStateMachineDirectDispatchAndRollover", testHyperKeyStateMachineDirectDispatchAndRollover),
        ("testHyperKeyModuleLifecycleAndShortcutsNavigation", testHyperKeyModuleLifecycleAndShortcutsNavigation),
        ("testQuickScreenshotConfigAndMigration", testQuickScreenshotConfigAndMigration),
        ("testQuickScreenshotAnnotationModelUndoRedoAndCoordinates", testQuickScreenshotAnnotationModelUndoRedoAndCoordinates),
        ("testQuickScreenshotRendererFlatteningAndExport", testQuickScreenshotRendererFlatteningAndExport),
        ("testQuickScreenshotAutoRedactorPatterns", testQuickScreenshotAutoRedactorPatterns),
        ("testQuickScreenshotModuleLifecycleAndChordTap", testQuickScreenshotModuleLifecycleAndChordTap),
        ("testImageCompressorConfigMigrationAndSharedEncoding", testImageCompressorConfigMigrationAndSharedEncoding),
        ("testImageProcessingEngineCoreAndMetadata", testImageProcessingEngineCoreAndMetadata),
        ("testImageProcessingEngineFormatsSizingAndGuard", testImageProcessingEngineFormatsSizingAndGuard),
        ("testImageCompressorSmartStrategy", testImageCompressorSmartStrategy),
        ("testImageCompressorFileOpsAndOverwrite", testImageCompressorFileOpsAndOverwrite),
        ("testImageCompressorBatchRunnerAndModuleLifecycle", testImageCompressorBatchRunnerAndModuleLifecycle),
        ("testDashboardStackGuard", testDashboardStackGuard),
        ("testAuditRegressionFixes", testAuditRegressionFixes),
        ("testScrollDirectionSettingsLayout", testScrollDirectionSettingsLayout),
        ("testKeyboardLockSettingsLayout", testKeyboardLockSettingsLayout),
        ("testDockSettingsLayout", testDockSettingsLayout),
        ("testScreenOCRSettingsLayout", testScreenOCRSettingsLayout),
        ("testKeepAwakeSettingsLayout", testKeepAwakeSettingsLayout),
        ("testFinderEnhancerSettingsLayout", testFinderEnhancerSettingsLayout),
        ("testWindowSwitcherSettingsLayout", testWindowSwitcherSettingsLayout),
        ("testCustomCommandsSettingsLayout", testCustomCommandsSettingsLayout),
        ("testPortKillerSettingsLayout", testPortKillerSettingsLayout),
        ("testImageStudioSettingsLayout", testImageStudioSettingsLayout),
        ("testQuickScreenshotSettingsLayout", testQuickScreenshotSettingsLayout),
        ("testCallControlsSettingsLayout", testCallControlsSettingsLayout),
        ("testHyperKeySettingsLayout", testHyperKeySettingsLayout),
        ("testFeaturePageBuildingBlocks", testFeaturePageBuildingBlocks),
        ("testHyperKeyTipDismissal", testHyperKeyTipDismissal),
        ("testAppListBundleIDs", testAppListBundleIDs),
        ("testModulePermissionNeeds", testModulePermissionNeeds),
        ("testModulePermissionBannerAndBadge", testModulePermissionBannerAndBadge),
        ("testSharedScreenRecordingSource", testSharedScreenRecordingSource),
        ("testPermissionHelperLocatorAndPlacement", testPermissionHelperLocatorAndPlacement),
        ("testPermissionHelperTrackerPhases", testPermissionHelperTrackerPhases),
        ("testPermissionHelperCardAndController", testPermissionHelperCardAndController),
        ("testDeveloperPermissionsTools", testDeveloperPermissionsTools),
        ("testColorRolesAndMotion", testColorRolesAndMotion),
        ("testDialogsShareLayoutAndCopy", testDialogsShareLayoutAndCopy),
        ("testToastTonesTimingAndPlacement", testToastTonesTimingAndPlacement),
        ("testToastCardsTakeClicks", testToastCardsTakeClicks),
        ("testToastLabStylesAndPlacements", testToastLabStylesAndPlacements),
        ("testToastAllDisplays", testToastAllDisplays),
        ("testToastIslandAndRims", testToastIslandAndRims),
        ("testToastIslandWithoutNotch", testToastIslandWithoutNotch),
        ("testToastIslandMotion", testToastIslandMotion),
        ("testDeveloperSectionsAndSidebar", testDeveloperSectionsAndSidebar)
    ]

    static func listSuites() {
        print(suites.map(\.name).joined(separator: "\n"))
    }

    static func runAll() -> Int32 {
        run(filter: nil)
    }

    static func run(filter: String? = nil) -> Int32 {
        failures.removeAll()
        let selected: [(name: String, run: @MainActor () -> Void)]
        if let filter, !filter.isEmpty {
            selected = suites.filter { $0.name.localizedCaseInsensitiveContains(filter) }
            if selected.isEmpty {
                fputs("No self-test suites matched filter '\(filter)'. Run with --self-test --list to see available suites.\n", stderr)
                return 1
            }
            print("Running \(selected.count)/\(suites.count) Toolbox self-test suite(s) matching '\(filter)'...")
        } else {
            selected = suites
            print("Running Toolbox self-tests...")
        }

        for suite in selected {
            currentSuiteName = suite.name
            let beforeCount = failures.count
            suite.run()
            for idx in beforeCount..<failures.count where !failures[idx].hasPrefix("[") {
                failures[idx] = "[\(suite.name)] \(failures[idx])"
            }
            currentSuiteName = ""
        }

        if failures.isEmpty {
            if let filter, !filter.isEmpty {
                print("Passed \(selected.count)/\(suites.count) self-test suite(s) matching '\(filter)'.")
            } else {
                print("All \(selected.count) self-test suites passed.")
            }
            return 0
        } else {
            for f in failures {
                fputs("FAIL: \(f)\n", stderr)
            }
            return 1
        }
    }

    private static func shortFileName(_ file: StaticString) -> String {
        (String(describing: file) as NSString).lastPathComponent
    }

    static func fail(_ message: String, file: StaticString = #fileID, line: UInt = #line) {
        let suiteLabel = currentSuiteName.isEmpty ? "SelfTest" : currentSuiteName
        failures.append("[\(suiteLabel) @ \(shortFileName(file)):\(line)] \(message)")
    }

    static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: String,
        file: StaticString = #fileID,
        line: UInt = #line
    ) {
        if !condition() {
            fail(message, file: file, line: line)
        }
    }

    static func expectEqual<T: Equatable>(
        _ actual: T,
        _ expected: T,
        _ message: String,
        file: StaticString = #fileID,
        line: UInt = #line
    ) {
        if actual != expected {
            fail("\(message) (actual: \(actual), expected: \(expected))", file: file, line: line)
        }
    }
}
