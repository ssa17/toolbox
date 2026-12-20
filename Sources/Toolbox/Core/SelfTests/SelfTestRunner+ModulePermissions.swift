import Combine
import SwiftUI

/// Stand-in module for permission and error tests: needs, grants, errors and awaiting
/// state are all set by the test, so nothing touches real TCC state.
@MainActor
private final class SelfTestPermissionModule: ToolboxModule {
    let id: String
    let name = "Permission Test"
    let tagline = "Test module"
    let symbolName = "lock"
    let accentColor = Color.blue
    let category: ModuleCategory = .system
    let requiresAccessibility = false
    var isRunning = false
    var enabled = true
    var needs: [ModulePermissionNeed] = []
    var granted: Set<ModulePermissionNeed.Kind> = []
    let errors = CurrentValueSubject<String?, Never>(nil)
    let awaitingAccessibility = CurrentValueSubject<Bool, Never>(false)

    init(id: String = "permission_test") {
        self.id = id
    }

    func isEnabled(in config: ToolboxConfig) -> Bool { enabled }
    func setEnabled(_ enabled: Bool, in config: inout ToolboxConfig) { self.enabled = enabled }
    func start() {}
    func stop() {}
    func reload(with config: ToolboxConfig) {}
    func makeSettingsView() -> AnyView { AnyView(EmptyView()) }

    func permissionNeeds(in config: ToolboxConfig) -> [ModulePermissionNeed] { needs }
    func isPermissionGranted(_ kind: ModulePermissionNeed.Kind) -> Bool { granted.contains(kind) }
    func permissionAwaitingPublisher(_ kind: ModulePermissionNeed.Kind) -> AnyPublisher<Bool, Never>? {
        kind == .accessibility ? awaitingAccessibility.eraseToAnyPublisher() : nil
    }
    var lastErrorPublisher: AnyPublisher<String?, Never>? { errors.eraseToAnyPublisher() }
}

extension SelfTestRunner {
    /// S1: which permissions each module asks for, with fresh configs per scenario.
    static func testModulePermissionNeeds() {
        let registry = ModuleRegistry.shared
        let kinds: (any ToolboxModule, ToolboxConfig) -> [String] = { module, config in
            module.permissionNeeds(in: config).map { "\($0.kind.rawValue).\($0.importance.rawValue)" }
        }

        expectEqual(kinds(registry.dockMinimize, ToolboxConfig()), ["accessibility.required"], "Dock needs Accessibility")
        expectEqual(kinds(registry.finderEnhancer, ToolboxConfig()), kinds(registry.finderEnhancer, ToolboxConfig()), "Needs are stable")

        var ocrOff = ToolboxConfig()
        ocrOff.screenOCR.enabled = false
        expectEqual(kinds(registry.screenOCR, ocrOff), ["screenRecording.optional"], "Screen OCR: shortcut off keeps Screen Recording as an optional ask for Capture Now")
        var ocrOn = ToolboxConfig()
        ocrOn.screenOCR.enabled = true
        expectEqual(kinds(registry.screenOCR, ocrOn), ["screenRecording.required"], "Screen OCR needs Screen Recording")

        var shotOn = ToolboxConfig()
        shotOn.quickScreenshot.enabled = true
        expectEqual(kinds(registry.quickScreenshot, shotOn), ["screenRecording.required"], "Quick Screenshot needs Screen Recording")
        var shotOff = ToolboxConfig()
        shotOff.quickScreenshot.enabled = false
        expectEqual(kinds(registry.quickScreenshot, shotOff), ["screenRecording.optional"], "Quick Screenshot: shortcut off keeps Screen Recording as an optional ask for Capture Now")

        var thumbs = ToolboxConfig()
        thumbs.windowSwitcher.showThumbnails = true
        expectEqual(kinds(registry.windowSwitcher, thumbs), ["accessibility.required", "screenRecording.optional"], "Window Switcher: thumbnails make Screen Recording optional")
        var noThumbs = ToolboxConfig()
        noThumbs.windowSwitcher.showThumbnails = false
        expectEqual(kinds(registry.windowSwitcher, noThumbs), ["accessibility.required"], "Window Switcher without thumbnails needs only Accessibility")

        var previews = ToolboxConfig()
        previews.windowSnapper.topEdgePanel.enabled = true
        previews.windowSnapper.topEdgePanel.showAppCards = true
        previews.windowSnapper.topEdgePanel.showWindowThumbnails = true
        expectEqual(kinds(registry.windowSnapper, previews), ["accessibility.required", "screenRecording.optional"], "Window Snapper previews make Screen Recording optional")
        var noPreviews = previews
        noPreviews.windowSnapper.topEdgePanel.showWindowThumbnails = false
        expectEqual(kinds(registry.windowSnapper, noPreviews), ["accessibility.required"], "Window Snapper without previews needs only Accessibility")

        var callsPlain = ToolboxConfig()
        callsPlain.callControls.micShortcut = .none
        callsPlain.callControls.videoShortcut = .none
        callsPlain.callControls.autoMuteWhileTyping = false
        expectEqual(kinds(registry.callControls, callsPlain), [], "Call Controls without shortcuts needs nothing")
        var callsShortcut = callsPlain
        callsShortcut.callControls.micShortcut = ShortcutSpec(key: "m", modifiers: [.control, .option])
        expectEqual(kinds(registry.callControls, callsShortcut), ["accessibility.optional"], "Call Controls shortcuts make Accessibility optional")

        var hyperOff = ToolboxConfig()
        hyperOff.hyperKey.enabled = false
        expectEqual(kinds(registry.hyperKey, hyperOff), [], "Hyper Key asks nothing while off")
        var hyperOn = ToolboxConfig()
        hyperOn.hyperKey.enabled = true
        expectEqual(kinds(registry.hyperKey, hyperOn), ["accessibility.required", "inputMonitoring.required"], "Hyper Key needs Accessibility, then Input Monitoring")

        for module in registry.modules {
            let needs = module.permissionNeeds(in: ToolboxConfig())
            expect(needs.allSatisfy { !$0.reason.isEmpty && !$0.reason.contains("—") }, "\(module.id) permission reasons are short, with no em dash")
        }

        expect(registry.dockMinimize.lastErrorPublisher != nil, "Dock reports errors to the container")
        expect(registry.finderEnhancer.lastErrorPublisher != nil, "Finder Enhancer reports errors to the container")
        expect(registry.windowSwitcher.lastErrorPublisher != nil, "Window Switcher reports errors to the container")
        expect(registry.clipboard.lastErrorPublisher == nil, "Modules without errors report none")
        expect(registry.screenOCR.permissionAwaitingPublisher(.screenRecording) != nil, "Screen OCR reports its own Screen Recording wait")
    }

    /// S1 + S2: banner choice, badge rule, and error notice, on a stand-in module.
    static func testModulePermissionBannerAndBadge() {
        let axRequired = ModulePermissionNeed.required(.accessibility, reason: "Needed.")
        let srOptional = ModulePermissionNeed.optional(.screenRecording, reason: "Previews need it.")

        let both = ModulePermissionBanner.displayedNeeds(for: [srOptional, axRequired])
        expectEqual(both.required, axRequired, "A missing required need wins")
        expectEqual(both.optional, [], "Optional lines wait until required needs are granted")
        let optionalOnly = ModulePermissionBanner.displayedNeeds(for: [srOptional])
        expectEqual(optionalOnly.required, nil, "No required banner without a required need")
        expectEqual(optionalOnly.optional, [srOptional], "Missing optional needs get slim lines")
        expectEqual(ModulePermissionBanner.displayedNeeds(for: []).optional, [], "Nothing missing shows nothing")

        do {
            let module = SelfTestPermissionModule()
            module.needs = [axRequired, srOptional]
            module.granted = [.accessibility]
            let config = ToolboxConfig()
            expect(!module.needsAttention(in: config), "A missing optional need never turns the badge orange")
            expect(ModulePermissionBanner.isVisible(for: module, in: config), "A missing optional need still shows the banner")
            expect(!module.isMissingRequiredPermission(in: config), "Only the optional need is missing")
        }
        do {
            let module = SelfTestPermissionModule()
            module.needs = [axRequired]
            let config = ToolboxConfig()
            expect(module.needsAttention(in: config), "A missing required need turns the badge orange")
            expectEqual(module.attentionTint(in: config), Color.toolboxPermission, "A missing permission is permission orange")
            module.enabled = false
            expect(!module.needsAttention(in: config), "Disabled modules never need attention")
        }
        do {
            let module = SelfTestPermissionModule()
            module.granted = Set(ModulePermissionNeed.Kind.allCases)
            var paused = ToolboxConfig()
            paused.general.appEnabled = false
            expect(module.needsAttention(in: paused), "Paused Toolbox needs attention")
            expectEqual(module.attentionTint(in: paused), Color.toolboxWarning, "Paused is a warning, not a permission")
            expectEqual(module.attentionTint(in: ToolboxConfig()), nil, "Nothing to flag, no tint")
            expect(!ModulePermissionBanner.isVisible(for: module, in: ToolboxConfig()), "Granted modules show no banner")
        }
        do {
            let module = SelfTestPermissionModule(id: "permission_test_awaiting")
            let state = ModulePermissionBannerState()
            state.bind(to: module)
            expect(!state.isAwaiting(.accessibility), "Not waiting at first")
            module.awaitingAccessibility.send(true)
            expect(state.isAwaiting(.accessibility), "Banner follows the module's waiting state")
            module.awaitingAccessibility.send(false)
            expect(!state.isAwaiting(.accessibility), "Waiting clears with the module")
        }
        do {
            let module = SelfTestPermissionModule(id: "permission_test_errors")
            let state = ModuleLastErrorState()
            module.errors.send("Tap failed.")
            state.bind(to: module)
            expectEqual(state.message, "Tap failed.", "Container shows the current error")
            module.errors.send("   ")
            expectEqual(state.message, nil, "Blank errors show nothing")
            module.errors.send(nil)
            expectEqual(state.message, nil, "Cleared errors hide the notice")
            let other = SelfTestPermissionModule(id: "permission_test_errors_2")
            other.errors.send("Other failure.")
            state.bind(to: other)
            expectEqual(state.boundModuleID, "permission_test_errors_2", "Rebinding follows the new module")
            expectEqual(state.message, "Other failure.", "Rebinding shows the new module's error")
            module.errors.send("Stale.")
            expectEqual(state.message, "Other failure.", "The old module no longer updates the notice")
        }
    }

    /// S1: Screen Recording has one source; modules forward to it.
    static func testSharedScreenRecordingSource() {
        let permissions = PermissionsManager.shared
        let registry = ModuleRegistry.shared
        let previous = permissions.simulatedScreenRecordingGranted
        defer { permissions.setSimulatedScreenRecordingGranted(previous) }

        var checks: [ScreenRecordingCheck] = []
        let checkSub = permissions.screenRecordingChecks.sink { checks.append($0) }
        var ocrChanges = 0
        let ocrSub = registry.screenOCR.objectWillChange.sink { _ in ocrChanges += 1 }

        permissions.setSimulatedScreenRecordingGranted(false)
        expect(!permissions.isScreenRecordingGranted, "Simulated denial applies")
        expect(!registry.screenOCR.screenRecordingGranted && !registry.quickScreenshot.screenRecordingGranted && !registry.windowSwitcher.screenRecordingGranted,
               "Every module reads the shared denial")
        checks.removeAll()
        ocrChanges = 0
        permissions.setSimulatedScreenRecordingGranted(true)
        expect(registry.screenOCR.screenRecordingGranted && registry.quickScreenshot.screenRecordingGranted && registry.windowSwitcher.screenRecordingGranted,
               "Every module reads the shared grant")
        expectEqual(checks.last, ScreenRecordingCheck(wasGranted: false, isGranted: true), "Modules hear the grant transition")
        expect(ocrChanges > 0, "Module views redraw when the shared grant changes")

        registry.quickScreenshot.setScreenRecordingGrantedForTesting(false)
        expect(!registry.screenOCR.screenRecordingGranted, "A module's test hook sets the shared value")

        // Default "Allow…" flow (Window Snapper previews): waits, then stops on grant.
        permissions.setSimulatedScreenRecordingGranted(false)
        permissions.openScreenRecordingSettingsAndAwait()
        expect(permissions.isAwaitingScreenRecordingGrant, "Default Screen Recording request waits for the grant")
        permissions.setSimulatedScreenRecordingGranted(true)
        expect(!permissions.isAwaitingScreenRecordingGrant, "Grant ends the default wait")
        permissions.stopAwaitingScreenRecordingGrant()

        checkSub.cancel()
        ocrSub.cancel()
    }
}
