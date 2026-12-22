import AppKit
import SwiftUI

extension SelfTestRunner {
    /// Tones, timing, layout and screen choice for `HUDToast` (pure rules, no panel).
    static func testToastTonesTimingAndPlacement() {
        // Tones come from the colour roles; orange only for permissions.
        expectEqual(HUDToastTone.success.color, Color.toolboxSuccess, "Success uses the success role")
        expectEqual(HUDToastTone.warning.color, Color.toolboxWarning, "Warning uses the warning role")
        expectEqual(HUDToastTone.permission.color, Color.toolboxPermission, "Permission uses the permission role")
        expectEqual(HUDToastTone.error.color, Color.toolboxDanger, "Error uses the danger role")
        expectEqual(HUDToastTone.info.color, Color.toolboxInfo, "Info uses the info role")
        expectEqual(HUDToastTone.accent(.indigo).color, Color.indigo, "Accent keeps the feature's colour")
        expect(
            [HUDToastTone.warning, .permission, .error].allSatisfy(\.needsAttention)
                && ![HUDToastTone.success, .info, .neutral, .accent(.red)].contains(where: \.needsAttention),
            "Only warnings, permissions and errors need attention (a red accent, like a muted mic, does not)"
        )
        expectEqual(HUDToast.content(title: "x", tone: .warning).symbol, "exclamationmark.triangle.fill", "A tone supplies a fallback icon")

        // Timing.
        let short = HUDToast.readingDuration(title: "Copied", subtitle: nil, tone: .success, hasAction: false)
        expectEqual(short, HUDToast.defaultDuration, "A short confirmation stays 2 s")
        let warning = HUDToast.readingDuration(title: "Shortcut in use", subtitle: nil, tone: .warning, hasAction: false)
        expectEqual(warning, HUDToast.attentionDuration, "A warning stays longer")
        let wordy = HUDToast.readingDuration(
            title: "Displays match Work. Apply it from the menu bar when ready.",
            subtitle: nil, tone: .info, hasAction: false
        )
        expect(wordy > HUDToast.defaultDuration, "Longer text gets reading time (got \(wordy))")
        let essay = HUDToast.readingDuration(
            title: String(repeating: "word ", count: 80), subtitle: nil, tone: .error, hasAction: false
        )
        expectEqual(essay, 6, "Reading time is capped")
        let card = HUDToast.readingDuration(title: "Copied", subtitle: nil, tone: .permission, hasAction: true)
        expectEqual(card, HUDToast.actionMinimumDuration, "A toast with a button stays at least 6 s")

        // Layout.
        expectEqual(HUDToast.content(title: "Copied").layout, .pill, "No button: a pill")
        expectEqual(
            HUDToast.content(title: "Copied", tone: .permission, action: .turnOn(.accessibility)).layout,
            .card,
            "A button makes a card"
        )
        expectEqual(HUDToastAction.turnOn(.screenRecording).title, "Turn on", "Permission button copy")

        // Screen choice: the focused window's screen, else the pointer's, else the first.
        let primary = (frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944))
        let left = (frame: CGRect(x: -2560, y: -200, width: 2560, height: 1440), visibleFrame: CGRect(x: -2560, y: -200, width: 2560, height: 1415))
        let screens = [primary, left]
        expectEqual(
            HUDToast.preferredVisibleFrame(
                focusedWindow: CGRect(x: -1800, y: 100, width: 900, height: 700),
                mouse: CGPoint(x: 200, y: 200),
                screens: screens
            ),
            left.visibleFrame,
            "A window on the left display puts the toast there, wherever the pointer is"
        )
        expectEqual(
            HUDToast.preferredVisibleFrame(focusedWindow: nil, mouse: CGPoint(x: -100, y: 300), screens: screens),
            left.visibleFrame,
            "No focused window: the pointer's display"
        )
        expectEqual(
            HUDToast.preferredVisibleFrame(
                focusedWindow: CGRect(x: 9000, y: 9000, width: 400, height: 300),
                mouse: CGPoint(x: 9000, y: 9000),
                screens: screens
            ),
            primary.visibleFrame,
            "Nothing matches: the first display"
        )

        // Focused window: front-most normal window of the frontmost app, converted to AppKit.
        typealias Info = SystemSettingsWindowLocator.WindowInfo
        let windows = [
            Info(number: 1, ownerPID: 42, layer: 25, bounds: CGRect(x: 0, y: 0, width: 400, height: 300), title: nil),
            Info(number: 2, ownerPID: 42, layer: 0, bounds: CGRect(x: 10, y: 10, width: 60, height: 40), title: nil),
            Info(number: 3, ownerPID: 7, layer: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: nil),
            Info(number: 4, ownerPID: 42, layer: 0, bounds: CGRect(x: -2000, y: 100, width: 900, height: 700), title: nil)
        ]
        expectEqual(
            HUDToast.focusedWindowFrame(in: windows, ownerPID: 42, primaryScreenHeight: 982),
            CGRect(x: -2000, y: 982 - 100 - 700, width: 900, height: 700),
            "Skips floating layers, tiny windows and other apps; flips to AppKit coordinates"
        )
        expect(
            HUDToast.focusedWindowFrame(in: windows, ownerPID: 99, primaryScreenHeight: 982) == nil,
            "An app with no windows has no focused frame"
        )
    }

    /// The live panel: cards take clicks and pills don't; a card is wider and taller; swapping
    /// keeps one panel.
    static func testToastCardsTakeClicks() {
        // Cards and click handling are tested on the glass style; Island has its own suite.
        let configManager = ConfigManager.shared
        let savedStyle = configManager.config.general.toastStyle
        defer { configManager.config.general.toastStyle = savedStyle }
        configManager.config.general.toastStyle = .glass

        let pill = HUDToast.measuredSize(title: "Copied", symbol: "doc.on.clipboard", tone: .success)
        let card = HUDToast.measuredSize(
            title: ClipboardToastCopy.copiedTitle,
            subtitle: ClipboardToastCopy.autoPasteNeedsAccessibility,
            symbol: "doc.on.clipboard",
            tone: .permission,
            action: .turnOn(.accessibility)
        )
        expectEqual(card.width, HUDToast.cardWidth, "Cards have one width")
        expect(card.height > pill.height, "A card is taller than a pill (card \(card), pill \(pill))")

        let toast = HUDToast.shared
        toast.show(title: "Copied", symbol: "doc.on.clipboard", duration: 2)
        guard let panel = toast.panelForTesting else {
            failures.append("HUDToast.show() must create the floating panel")
            return
        }
        expect(panel.ignoresMouseEvents, "A pill never takes clicks")
        expect(panel.styleMask.contains(.nonactivatingPanel), "Clicking a card must not activate Toolbox")

        toast.show(
            title: ClipboardToastCopy.copiedTitle,
            subtitle: ClipboardToastCopy.autoPasteNeedsAccessibility,
            symbol: "doc.on.clipboard",
            tone: .permission,
            action: .turnOn(.accessibility)
        )
        expect(toast.panelForTesting === panel, "A card replaces the pill in the same panel")
        expect(!panel.ignoresMouseEvents, "A card takes clicks")
        expectEqual(toast.currentContentForTesting?.layout, .card, "The stage shows the card")
        expectEqual(panel.frame.width, HUDToast.cardWidth, "The panel takes the card's width")

        toast.show(title: "Snapped left")
        expect(panel.ignoresMouseEvents, "Back to a pill: click-through again")

        toast.dismiss()
        expect(!panel.isVisible && toast.currentContentForTesting == nil, "Dismiss hides the panel and clears the stage")
        expect(panel.ignoresMouseEvents, "A hidden panel never takes clicks")
    }
}

extension SelfTestRunner {
    /// The toast design lab: placements, style sizing, and the lab's saved picks.
    static func testToastLabStylesAndPlacements() {
        let visible = NSRect(x: 100, y: 40, width: 1512, height: 944)
        let size = NSSize(width: 260, height: 44)
        for placement in HUDToastPlacement.allCases {
            let frame = placement.frame(forSize: size, inVisibleFrame: visible)
            expect(visible.contains(frame), "\(placement.title) stays inside the visible frame (got \(frame))")
            expect(frame.origin.x == floor(frame.origin.x) && frame.origin.y == floor(frame.origin.y), "\(placement.title) is pixel-aligned")
        }
        expectEqual(
            HUDToastPlacement.standard.frame(forSize: size, inVisibleFrame: visible),
            HUDToast.defaultTopCenterFrame(forSize: size, inVisibleFrame: visible),
            "Standard is today's placement"
        )
        expectEqual(
            HUDToastPlacement.underMenuBar.frame(forSize: size, inVisibleFrame: visible).maxY,
            visible.maxY - HUDToastPlacement.edgeGap,
            "Under menu bar sits 6 pt below it"
        )
        let corner = HUDToastPlacement.topRight.frame(forSize: size, inVisibleFrame: visible)
        expectEqual(corner.maxX, visible.maxX - HUDToastPlacement.cornerMargin, "Top right hugs the right edge")
        expectEqual(
            HUDToastPlacement.bottom.frame(forSize: size, inVisibleFrame: visible).minY,
            visible.minY + HUDToastPlacement.bottomGap,
            "Bottom sits above the Dock"
        )
        expect(HUDToastPlacement.bottom.entersFromBelow && !HUDToastPlacement.high.entersFromBelow, "Only bottom toasts rise in")
        let narrow = HUDToastPlacement.topRight.frame(forSize: NSSize(width: 900, height: 44), inVisibleFrame: NSRect(x: 0, y: 0, width: 400, height: 600))
        expect(narrow.minX >= 16 && narrow.maxX <= 400 - 14, "Wide toasts clamp on narrow screens (got \(narrow))")

        // Styles: the shipping pill stays 44 pt; compact and island differ on purpose.
        let classic = HUDToast.measuredSize(title: "Copied", tone: .success, style: .classic)
        expectEqual(classic.height, HUDToast.fixedHeight, "Classic keeps its 44 pt pill")
        expectEqual(HUDToast.measuredSize(title: "Copied", style: .glass).height, HUDToast.fixedHeight, "Glass keeps the 44 pt pill")
        expect(HUDToast.measuredSize(title: "Copied", style: .minimal).height < classic.height, "Minimal is shorter")
        for style in HUDToastStyle.allCases {
            let card = HUDToast.measuredSize(
                title: "Copied", subtitle: "Auto-paste needs Accessibility.", tone: .permission,
                action: .turnOn(.accessibility), style: style
            )
            // The island rests as a row; its sizes are checked in testToastIslandAndRims.
            if style != .island {
                expectEqual(card.width, HUDToast.cardWidth, "\(style.title) cards keep one width")
            }
            expect(style.summary.split(separator: " ").count <= 10, "\(style.title) summary stays short")
        }
        expectEqual(HUDToastBody.bareSymbol("checkmark.circle.fill"), "checkmark", "Filled-circle icons drop their own ring")
        expectEqual(HUDToastBody.bareSymbol("xmark.octagon.fill"), "xmark", "Octagon too")
        expectEqual(HUDToastBody.bareSymbol("exclamationmark.triangle.fill"), "exclamationmark", "And the warning triangle")
        expectEqual(HUDToastBody.bareSymbol("doc.on.clipboard"), "doc.on.clipboard", "Other symbols are untouched")

        // The lab: shipping defaults, saved picks, and locked developer mode means shipping look.
        let suite = "com.syed.Toolbox.selftest.toastlab"
        guard let defaults = UserDefaults(suiteName: suite) else {
            failures.append("Could not create test defaults for the toast lab")
            return
        }
        defaults.removePersistentDomain(forName: suite)
        let lab = HUDToastLab(defaults: defaults)
        expect(!lab.isCustomized, "The lab starts with no overrides")
        lab.styleOverride = .island
        lab.placementOverride = .underMenuBar
        let reloaded = HUDToastLab(defaults: defaults)
        expect(reloaded.styleOverride == .island && reloaded.placementOverride == .underMenuBar, "Overrides are remembered")
        reloaded.reset()
        expect(!HUDToastLab(defaults: defaults).isCustomized, "Clearing is remembered too")
        defaults.removePersistentDomain(forName: suite)
        expect(!HUDToastLab.shared.isCustomized, "Test runs start with no overrides")

        // Settings decide; the lab overrides only while unlocked.
        let configManager = ConfigManager.shared
        let savedStyle = configManager.config.general.toastStyle
        let savedPlacement = configManager.config.general.toastPlacement
        let developerMode = DeveloperModeManager.shared
        let wasUnlocked = developerMode.isUnlocked
        expectEqual(GeneralConfig().toastStyle, HUDToastStyle.defaultStyle, "New installs get the default style")
        expectEqual(HUDToastStyle.defaultStyle, .island, "New installs get the Island toast")
        expectEqual(GeneralConfig().toastIslandWithoutNotch, .topOfScreen, "And hang it from the top of screens without a notch")
        expectEqual(GeneralConfig().toastPlacement, HUDToastPlacement.defaultPlacement, "And the default position")
        expect(GeneralConfig().toastAllDisplays, "And show toasts on every connected screen by default")
        if let legacy = try? JSONDecoder().decode(GeneralConfig.self, from: Data("{}".utf8)) {
            expect(legacy.toastAllDisplays, "A saved config without the All displays key keeps the new default")
        } else {
            failures.append("Failed to decode a legacy GeneralConfig for toast defaults")
        }
        expect(HUDToastStyle.defaultStyle.isOfferedInSettings, "The default style is one Settings offers")
        expect(HUDToastPlacement.offeredInSettings.contains(HUDToastPlacement.defaultPlacement), "So is the default position")
        configManager.config.general.toastStyle = .tinted
        configManager.config.general.toastPlacement = .bottom
        expect(HUDToastLab.shared.effectiveStyle == .tinted && HUDToastLab.shared.effectivePlacement == .bottom, "Toasts follow Settings")
        expect(HUDToast.content(title: "x").style == .tinted, "New toasts pick up the Settings style")
        HUDToastLab.shared.styleOverride = .island
        developerMode.unlock()
        expectEqual(HUDToastLab.shared.effectiveStyle, .island, "Unlocked: the lab overrides Settings")
        expectEqual(HUDToastLab.shared.effectivePlacement, .bottom, "Only what's overridden changes")
        expect(developerMode.hasActiveSimulation, "An override counts as a simulation")
        HUDToast.shared.showSettingsSample(title: "Preview", symbol: "doc.on.clipboard", tone: .success)
        expectEqual(
            HUDToast.shared.currentContentForTesting?.style,
            .tinted,
            "The Settings preview uses the Settings style, not the lab override"
        )
        HUDToast.shared.dismiss()
        developerMode.lock()
        expectEqual(HUDToastLab.shared.effectiveStyle, .tinted, "Locked: back to Settings")
        expect(!HUDToastLab.shared.isCustomized, "Locking clears the overrides")
        configManager.config.general.toastStyle = savedStyle
        configManager.config.general.toastPlacement = savedPlacement

        // Settings choices keep an older saved pick visible.
        expectEqual(HUDToast.settingsStyleChoices(current: .glass), HUDToastStyle.offeredInSettings, "Offered styles only")
        expect(HUDToast.settingsStyleChoices(current: .solid).last == .solid, "A saved non-offered style stays listed")
        expectEqual(HUDToastStyle.offeredInSettings.first, .island, "The default Island style comes first in Settings")

        // Config: round-trips, and unknown values fall back to the defaults.
        var cfg = ToolboxConfig()
        cfg.general.toastStyle = .rim
        cfg.general.toastPlacement = .topRight
        cfg.general.toastAllDisplays = true
        if let data = try? JSONEncoder().encode(cfg), let back = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(
                back.general.toastStyle == .rim && back.general.toastPlacement == .topRight && back.general.toastAllDisplays,
                "Toast look round-trips through config.json"
            )
            if var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               var general = json["general"] as? [String: Any] {
                general["toastStyle"] = "retired_style"
                general["toastPlacement"] = 42
                json["general"] = general
                if let bad = try? JSONSerialization.data(withJSONObject: json),
                   let fallback = try? JSONDecoder().decode(ToolboxConfig.self, from: bad) {
                    expect(fallback.general.toastStyle == HUDToastStyle.defaultStyle && fallback.general.toastPlacement == HUDToastPlacement.defaultPlacement, "Unknown toast values fall back to defaults")
                } else {
                    failures.append("A config with an unknown toast style must still load")
                }
            }
        } else {
            failures.append("ToolboxConfig with toast settings failed to round-trip")
        }
        expect(ToolboxConfig().runtimeBehaviorEquals({ var c = ToolboxConfig(); c.general.toastStyle = .rimSweep; c.general.toastPlacement = .bottom; c.general.toastAllDisplays = true; return c }()), "Toast look is visual only; modules don't restart")
        if wasUnlocked { developerMode.unlock() }
    }

    /// The All displays option: one toast on the working screen, or a panel per screen.
    static func testToastAllDisplays() {
        expectEqual(
            HUDToast.targetScreenOrder(active: "B", screens: ["A", "B", "C"], allDisplays: false),
            ["B"],
            "By default only the working screen gets a toast"
        )
        expectEqual(
            HUDToast.targetScreenOrder(active: "B", screens: ["A", "B", "C"], allDisplays: true),
            ["B", "A", "C"],
            "All displays keeps the working screen first"
        )
        expectEqual(
            HUDToast.targetScreenOrder(active: nil, screens: ["A", "B"], allDisplays: true),
            ["A", "B"],
            "No active screen: every screen in order"
        )

        let collapsed = SettingsDisclosureState()
        expect(!collapsed.isExpanded && !collapsed.contentRevealed, "Toasts settings start collapsed")
        let expanded = SettingsDisclosureState(initiallyExpanded: true)
        expect(expanded.isExpanded && expanded.contentRevealed, "A snapshot or deep link can open them expanded")
        expanded.setExpanded(false, animated: false, reduceMotion: true)
        expect(!expanded.isExpanded && !expanded.contentRevealed, "Closing hides the options again")
        expectEqual(SettingsToastsSummary.closeLabel, "Close", "The section's close control says Close")

        let configManager = ConfigManager.shared
        let saved = configManager.config.general.toastAllDisplays
        defer { configManager.config.general.toastAllDisplays = saved }
        let toast = HUDToast.shared
        configManager.config.general.toastAllDisplays = false
        toast.show(title: "One screen", duration: 2)
        expectEqual(toast.visiblePanelsForTesting.count, 1, "Off: one panel on the working screen")
        toast.dismiss()

        guard NSScreen.screens.count > 1 else { return }
        configManager.config.general.toastAllDisplays = true
        toast.show(title: "All screens", duration: 2)
        let panels = toast.visiblePanelsForTesting
        expectEqual(panels.count, NSScreen.screens.count, "On: one panel per connected screen")
        for screen in NSScreen.screens {
            expect(
                panels.contains { screen.frame.intersects($0.frame) },
                "Every screen gets its own toast panel (missing \(screen.localizedName))"
            )
        }
        toast.dismiss()
        expect(toast.visiblePanelsForTesting.isEmpty, "Dismiss hides every panel")
    }
}

extension SelfTestRunner {
    /// The island toast: notch geometry, its two shapes, and the retired styles.
    static func testToastIslandAndRims() {
        // A 14-inch MacBook Pro: 1512 pt wide, 32 pt notch band, 663 pt menu bar each side.
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let notched = HUDToastIslandAnchor.make(screenFrame: screen, safeAreaTop: 32, leftAreaWidth: 663, rightAreaWidth: 663)
        expectEqual(notched.metrics.notchWidth, 186, "Notch width comes from the menu bar areas beside it")
        expectEqual(notched.metrics.bandHeight, 32, "The band matches the notch height")
        expectEqual(notched.midX, 756, "Centred on the notch")
        let lopsided = HUDToastIslandAnchor.make(screenFrame: screen, safeAreaTop: 32, leftAreaWidth: 650, rightAreaWidth: 676)
        expectEqual(lopsided.midX, 650 + 93, "An off-centre notch is followed")
        let external = HUDToastIslandAnchor.make(
            screenFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1440), safeAreaTop: 0, leftAreaWidth: nil, rightAreaWidth: nil
        )
        expect(!external.metrics.hasNotch && external.midX == 1512 + 1280, "No notch: top centre of that screen")

        let frame = notched.frame(forSize: NSSize(width: 420, height: 32))
        expectEqual(frame.maxY, screen.maxY, "The island is flush with the top edge")
        expectEqual(frame.midX, 756, "And centred on the notch")
        let asymFrame = notched.frame(forSize: NSSize(width: 460, height: 32), leftWingWidth: 160)
        expectEqual(
            asymFrame.minX + 160,
            notched.midX - notched.metrics.notchWidth / 2,
            "Asymmetric island aligns its notch spacer directly over the physical notch"
        )
        let edge = HUDToastIslandAnchor(metrics: .sampleNotch, midX: 40, top: 982, screenFrame: screen).frame(forSize: NSSize(width: 300, height: 32))
        expectEqual(edge.minX, 0, "It never runs off the screen")
        let tucked = notched.hiddenFrame(for: asymFrame)
        expect(
            tucked.width == 186 && tucked.height < 32 && tucked.midX == 756 && tucked.maxY == screen.maxY,
            "It tucks away entirely behind the notch (got \(tucked))"
        )

        // At rest: one row hanging just below the notch, each wing sized to its own content.
        var compact = HUDToast.content(title: "Copied", symbol: "doc.on.clipboard", tone: .success, style: .island)
        compact.island = notched.metrics
        let compactSize = sizeOfIsland(compact)
        expectEqual(compactSize.height, notched.metrics.rowHeight, "The resting island is one row")
        expect(notched.metrics.rowHeight > 32, "The row hangs a little below the notch")
        expect(compactSize.width > 186, "Its wings clear the notch (got \(compactSize.width))")
        var long = HUDToast.content(title: String(repeating: "Long title ", count: 12), tone: .info, style: .island)
        long.island = notched.metrics
        let longLeftWing = HUDToast.measureIslandLeftWingWidth(long)
        let longSize = sizeOfIsland(long)
        expect(
            longSize.width < 186 + 2 * longLeftWing,
            "A long title with a short chip does not inflate the right wing (got \(longSize.width), leftWing \(longLeftWing))"
        )
        expect(
            longSize.width <= 186 + 2 * (HUDToastIslandBody.maxWingWidth + 24) + HUDToastIslandMetrics.ear * 2 + 1,
            "Long titles truncate instead of growing forever"
        )
        expectEqual(HUDToastTone.success.islandStatus, "Done", "Success says Done on its chip")
        expect(HUDToastTone.info.islandStatus == nil, "Info shows its glyph alone")

        // A toast with more to say stays a row until hovered, then a card drops below.
        var card = HUDToast.content(
            title: "Copied", subtitle: "Auto-paste needs Accessibility.", tone: .permission,
            action: .turnOn(.accessibility), style: .island
        )
        card.island = notched.metrics
        expect(HUDToastIslandBody.canExpand(card) && !HUDToastIslandBody.canExpand(compact), "Only toasts with more to say expand")
        expectEqual(sizeOfIsland(card).height, notched.metrics.rowHeight, "Even a card rests as one row")
        let open = sizeOfIsland(card, expanded: true)
        expect(open.height > notched.metrics.rowHeight + 50, "Hovering drops the card below (got \(open))")
        expect(open.width >= HUDToastIslandBody.expandedWidth, "The hover card is card-wide")
        expect(HUDToast.takesMouse(card) && !HUDToast.takesMouse(compact), "Only islands that can expand take the pointer")
        var bar = compact
        bar.island = .noNotch
        expect(sizeOfIsland(bar).width < compactSize.width, "Without a notch, the wings sit close together")

        let expandedCard = sizeOfIsland(card, expanded: true)
        expect(
            expandedCard.width >= 186 + 2 * HUDToastIslandBody.minWingWidth + 48,
            "The open card is wider than the notch and its wings (got \(expandedCard.width))"
        )

        // Target sizing: expanding uses the cached card size, collapsing returns to the row size.
        var sizedCard = card
        let compactCardSize = sizeOfIsland(card)
        sizedCard.size = compactCardSize
        expectEqual(
            HUDToast.islandTargetSize(for: sizedCard, expanded: true, cachedExpandedSize: expandedCard),
            expandedCard,
            "Expanding uses the cached expanded island size"
        )
        let collapsedTarget = HUDToast.islandTargetSize(for: sizedCard, expanded: false, cachedExpandedSize: expandedCard)
        expectEqual(collapsedTarget, compactCardSize, "Collapsing returns to the resting row size, not the cached expanded size")
        expect(collapsedTarget.height < expandedCard.height, "Collapsed target is shorter than expanded target")

        // Live expand/collapse on every visible panel.
        let configManager = ConfigManager.shared
        let savedStyle = configManager.config.general.toastStyle
        defer { configManager.config.general.toastStyle = savedStyle }
        configManager.config.general.toastStyle = .island
        let toast = HUDToast.shared
        toast.show(
            title: "Copied",
            subtitle: "Auto-paste needs Accessibility.",
            symbol: "doc.on.clipboard",
            tone: .permission,
            action: .turnOn(.accessibility)
        )
        let restingPanels = toast.visiblePanelsForTesting
        expect(!restingPanels.isEmpty, "Expandable island toast shows at least one panel")
        let restingFrames = restingPanels.map { ($0, $0.frame) }

        toast.setIslandExpandedForTesting(true)
        for (panel, resting) in restingFrames {
            expect(
                panel.frame.height > resting.height + 50,
                "Expanded island panel grew taller (was \(resting), now \(panel.frame))"
            )
            expectEqual(panel.frame.maxY, resting.maxY, "Expanding keeps the top edge flush")
        }

        toast.setIslandExpandedForTesting(false)
        for (panel, resting) in restingFrames {
            expectEqual(panel.frame.size, resting.size, "Collapsed island panel returns to its resting size")
            expectEqual(panel.frame.maxY, resting.maxY, "Collapsing keeps the top edge flush")
        }
        toast.dismiss()

        // Springs: start at 0, end exactly at 1; opening overshoots a little, closing never does.
        for spring in [HUDToastSpring.open, .close, .content, .expand, .collapse, .bannerOpen, .bannerClose, .circlePop] {
            expect(spring.progress(0) == 0 && spring.progress(1) == 1, "Springs run from 0 to 1")
        }
        expectEqual(HUDToastStyle.glass.cornerRadius(layout: .card, size: CGSize(width: 76, height: 76)), 38, "Square Glass card is a true circle")
        expectEqual(HUDToastStyle.glass.cornerRadius(layout: .card, size: CGSize(width: 380, height: 76)), 14, "Wide Glass card settles to its card radius")
        expectEqual(HUDToastStyle.solid.cornerRadius(layout: .card, size: CGSize(width: 76, height: 76)), 38, "Square Solid card is a true circle")
        expectEqual(HUDToastStyle.solid.cornerRadius(layout: .card, size: CGSize(width: 380, height: 76)), 12, "Wide Solid card settles to its card radius")
        expect(HUDToastSpring.expand.response < HUDToastSpring.open.response, "Hovering opens quicker than a new toast")
        expect(HUDToastSpring.collapse.response < HUDToastSpring.close.response, "Closing the hover card is quick")
        expect(HUDToastSpring.bannerClose.response < HUDToastSpring.close.response, "Non-Island dismissals collapse quicker than an island")
        expect(HUDToastSpring.bannerOpen.response < HUDToastSpring.open.response, "Non-Island banners open snappier after the circle beat")
        let openSamples = (1...40).map { HUDToastSpring.open.progress(Double($0) / 40) }
        expect(openSamples.contains { $0 > 1.001 }, "Opening settles with a little give")
        let closeSamples = (1...40).map { HUDToastSpring.close.progress(Double($0) / 40) }
        expect(zip(closeSamples, closeSamples.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 } && closeSamples.allSatisfy { $0 <= 1 }, "Closing never overshoots")
        expect(HUDToastSpring.open.response > HUDToastSpring.content.response, "Words arrive inside the shape's opening")
        let anchored = HUDToastFrameAnimator.mix(
            NSRect(x: 600, y: 944, width: 200, height: 38), NSRect(x: 550, y: 860, width: 300, height: 122), 0.37
        )
        expectEqual(anchored.maxY, 982, "Growing keeps the island flush with the top edge")
        expectEqual(HUDToast.hoverIntentDelay, 0.3, "Hover waits before opening the card")

        // Circle-open starts from a compact circle at the toast's top centre.
        let circle = HUDToast.circleFrame(for: NSRect(x: 100, y: 500, width: 260, height: 44))
        expect(circle.width == 44 && circle.height == 44 && circle.midX == 230 && circle.minY == 500, "Toasts open from a centred circle (got \(circle))")
        let tallCard = NSRect(x: 100, y: 500, width: 380, height: 110)
        let cardCircle = HUDToast.circleFrame(for: tallCard)
        expect(
            cardCircle.width == HUDToast.maxCircleSide
                && cardCircle.height == HUDToast.maxCircleSide
                && cardCircle.midX == tallCard.midX
                && cardCircle.maxY == tallCard.maxY,
            "Tall cards use the compact circle cap, still top-centred (got \(cardCircle))"
        )
        let dot = HUDToast.circleDotFrame(for: circle)
        expect(
            dot.width < circle.width && dot.height == dot.width && abs(dot.midX - circle.midX) <= 1 && abs(dot.midY - circle.midY) <= 1,
            "Circle dot is centred inside circle and smaller (got \(dot))"
        )
        // Fixed-canvas frames enclose all states with padding and keep non-floating islands flush to top.
        let restIslandFrame = notched.frame(forSize: compactCardSize, leftWingWidth: HUDToast.measureIslandLeftWingWidth(card))
        let islandCanvas = HUDToast.islandCanvasFrame(anchor: notched, restingFrame: restIslandFrame, expandedSize: expandedCard)
        expect(islandCanvas.contains(notched.hiddenFrame(for: restIslandFrame)), "Island canvas encloses the tucked-away frame")
        expect(islandCanvas.contains(restIslandFrame), "Island canvas encloses resting frame")
        expect(islandCanvas.contains(notched.frame(forSize: expandedCard)), "Island canvas encloses expanded frame")
        expectEqual(islandCanvas.maxY, notched.top, "Non-floating island canvas stays flush with screen top")
        expect(screen.contains(islandCanvas), "Island canvas stays inside screen bounds")

        let bannerRest = NSRect(x: 500, y: 820, width: 240, height: 44)
        let bannerCanvas = HUDToast.bannerCanvasFrame(for: bannerRest, in: screen)
        expect(bannerCanvas.contains(bannerRest) && bannerCanvas.width > bannerRest.width && bannerCanvas.height > bannerRest.height, "Banner canvas encloses resting frame with padding")

        expect(!HUDToastRoundedShape(cornerRadius: 12).path(in: CGRect(x: 0, y: 0, width: 100, height: 44)).isEmpty, "Rounded shape produces path for valid rect")
        expect(HUDToastIslandShape(bottomRadius: 13).path(in: CGRect(x: 0, y: 0, width: 92, height: 0)).isEmpty, "Island shape returns empty path at zero height")

        // Hosting HUDToastStage at a circle frame must keep the hosting bounds at the circle frame.
        for (label, contentSize, circleSide, isCard) in [
            ("Glass pill", CGSize(width: 220, height: 44), CGFloat(44), false),
            ("Glass card", CGSize(width: 380, height: 76), CGFloat(76), true)
        ] {
            let model = HUDToastStageModel()
            var stageContent = HUDToast.content(
                title: "Copied",
                subtitle: isCard ? "Auto-paste needs Accessibility." : nil,
                tone: isCard ? .permission : .success,
                action: isCard ? .turnOn(.accessibility) : nil,
                style: .glass
            )
            stageContent.size = contentSize
            model.present(stageContent)
            model.setContentVisible(false, animation: nil)
            let hosting = NSHostingView(rootView: HUDToastStage(model: model).toolboxDarkAppearance())
            hosting.sizingOptions = []
            hosting.frame = NSRect(x: 0, y: 0, width: circleSide, height: circleSide)
            hosting.layoutSubtreeIfNeeded()
            expectEqual(
                hosting.frame.size,
                NSSize(width: circleSide, height: circleSide),
                "\(label) stage keeps circle bounds without expanding to content.size"
            )
        }
        expect(HUDToastStyle.island.ignoresPlacement && !HUDToastStyle.glass.ignoresPlacement, "Only the island ignores placement")

        // The edge path for rims starts at the top centre.
        let edgePath = HUDToastEdgePath(radius: 12).path(in: CGRect(x: 0, y: 0, width: 200, height: 44))
        var first: CGPoint?
        edgePath.forEach { element in
            if first == nil, case .move(let point) = element { first = point }
        }
        expectEqual(first, CGPoint(x: 100, y: 0), "Rims trace from the top centre")
        expect(HUDToastStyle.rimSweep.isAnimated && HUDToastStyle.rim.isAnimated && !HUDToastStyle.glass.isAnimated, "Rims move; glass doesn't")
        expect(HUDToastStyle.offeredInSettings.contains(.rimPulse), "Rim pulse is an offered Settings style")
        expect(HUDToastRim.sweepPeriod < 2.4, "Rim sweep makes its lap a little faster")

        // Rim light starts at the top and bottom middles and grows out to the sides.
        let waiting = HUDToastRim.traceSegments(progress: 0)
        expect(waiting.allSatisfy { $0.from == $0.to }, "Rim light starts with no edge drawn")
        let halfway = HUDToastRim.traceSegments(progress: 0.5)
        expect(
            halfway[0].from == 0 && halfway[1].to == 0.5 && halfway[2].from == 0.5 && halfway[3].to == 1,
            "Halfway, both glows stay anchored on the top and bottom middles"
        )
        let joined = HUDToastRim.traceSegments(progress: 1).sorted { $0.from < $1.from }
        expectEqual(joined.map(\.from), [0, 0.25, 0.5, 0.75], "Rim light halves span the full edge")
        expectEqual(joined.map(\.to), [0.25, 0.5, 0.75, 1], "and join at the sides")
        expect(HUDToastRim.traceDelay < HUDToastRim.traceDuration, "Rim light waits for the toast to open before drawing in")

        // Retired styles in an old config fall back to the default.
        for retired in ["accent_bar", "halo", "rim_trace", "aurora"] {
            expect(HUDToastStyle(rawValue: retired) == nil, "\(retired) is gone")
        }
        expect(HUDToastStyle.offeredInSettings.allSatisfy { HUDToastStyle.allCases.contains($0) }, "Settings only offers real styles")
    }

    static func testToastIslandWithoutNotch() {
        let external = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
        let visible = CGRect(x: 1512, y: 0, width: 2560, height: 1415)
        let top = HUDToastIslandAnchor.make(
            screenFrame: external, safeAreaTop: 0, leftAreaWidth: nil, rightAreaWidth: nil, visibleFrame: visible
        )
        expect(!top.metrics.floating && top.top == 1440, "Top of screen hangs from the top edge")
        let floating = HUDToastIslandAnchor.make(
            screenFrame: external, safeAreaTop: 0, leftAreaWidth: nil, rightAreaWidth: nil,
            visibleFrame: visible, withoutNotch: .floating
        )
        expect(floating.metrics.floating && !floating.metrics.hasNotch, "Floating is a free-standing pill")
        expectEqual(floating.top, 1415 - HUDToastIslandAnchor.floatingGap, "It floats just under the menu bar")
        let notched = HUDToastIslandAnchor.make(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), safeAreaTop: 32,
            leftAreaWidth: 663, rightAreaWidth: 663, withoutNotch: .floating
        )
        expect(notched.metrics.hasNotch && !notched.metrics.floating, "A real notch always wins")

        // Pretending there's no notch keeps the island clear of the real one.
        let mac = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let below = HUDToastIslandAnchor.frameBelowNotch(
            screenFrame: mac, safeAreaTop: 32, visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 949)
        )
        expectEqual(below, CGRect(x: 0, y: 0, width: 1512, height: 949), "It hangs from the menu bar, not behind the notch")
        expectEqual(
            HUDToastIslandAnchor.frameBelowNotch(screenFrame: external, safeAreaTop: 0, visibleFrame: visible), external,
            "Screens without a notch keep their real top edge"
        )

        // Glass only replaces the island where there's no notch.
        expectEqual(HUDToast.resolvedStyle(.island, anchor: top, fallback: .glass), .glass, "No notch + Glass uses Glass")
        expectEqual(HUDToast.resolvedStyle(.island, anchor: notched, fallback: .glass), .island, "A notch keeps the island")
        expectEqual(HUDToast.resolvedStyle(.island, anchor: top, fallback: .floating), .island, "Floating stays an island")
        expectEqual(HUDToast.resolvedStyle(.tinted, anchor: top, fallback: .glass), .tinted, "Other styles are untouched")
        expectEqual(GeneralConfig().toastIslandWithoutNotch, .topOfScreen, "New installs hang from the top")

        // The floating pill measures like the bar.
        var pill = HUDToast.content(title: "Copied", tone: .success, style: .island)
        pill.island = .floatingPill
        expectEqual(sizeOfIsland(pill).height, HUDToastIslandMetrics.floatingPill.rowHeight, "The pill is one row")

        // Something already at the notch (another app's island) is covered from the start.
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let anchor = HUDToastIslandAnchor.make(screenFrame: screen, safeAreaTop: 32, leftAreaWidth: 663, rightAreaWidth: 663)
        let other = CGRect(x: 756 - 170, y: 982 - 38, width: 340, height: 38)
        let menuBar = CGRect(x: 0, y: 982 - 33, width: 1512, height: 33)
        let aside = CGRect(x: 1200, y: 982 - 24, width: 30, height: 24)
        let lower = CGRect(x: 700, y: 400, width: 200, height: 100)
        expectEqual(anchor.occupants(in: [menuBar, aside, lower]), nil, "The menu bar, its icons and windows lower down don't count")
        expectEqual(anchor.occupants(in: [menuBar, other]), other, "Another island at the notch counts")
        let target = anchor.frame(forSize: NSSize(width: 500, height: 38))
        let start = anchor.openingFrame(covering: other, target: target)
        expect(start.contains(other) && start.maxY == 982 && start.midX == 756, "The island opens already covering it (got \(start))")
        let huge = CGRect(x: 756 - 400, y: 982 - 300, width: 800, height: 300)
        let capped = anchor.openingFrame(covering: huge, target: target)
        expect(capped.width <= target.width && capped.height <= target.height, "It never starts bigger than it ends")
        expectEqual(anchor.openingFrame(covering: nil, target: target), anchor.hiddenFrame(for: target), "With nothing there it grows from the notch")
        expect(HUDToastStage.replaceGap < HUDToastSpring.content.response, "The old toast is gone before the new one settles")
    }

    /// The island's one motion: hidden and open poses for each kind of screen, with the words
    /// staying attached to the shape all the way between them.
    static func testToastIslandMotion() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 950)
        let notched = HUDToastIslandAnchor.make(screenFrame: screen, safeAreaTop: 32, leftAreaWidth: 663, rightAreaWidth: 663)
        let top = HUDToastIslandAnchor.make(
            screenFrame: screen, safeAreaTop: 0, leftAreaWidth: nil, rightAreaWidth: nil, visibleFrame: visible
        )
        let floating = HUDToastIslandAnchor.make(
            screenFrame: screen, safeAreaTop: 0, leftAreaWidth: nil, rightAreaWidth: nil,
            visibleFrame: visible, withoutNotch: .floating
        )

        // Notch: hidden inside the notch, wings tucked in by as much as the edges travel.
        let row = notched.frame(forSize: NSSize(width: 460, height: 38), leftWingWidth: 160)
        let behind = HUDToastIslandPose.hidden(opensTo: row, anchor: notched)
        let notch = CGRect(x: 663, y: 950, width: 186, height: 32)
        expect(notch.contains(behind.frame), "Nothing shows outside the notch before it opens (got \(behind.frame))")
        expectEqual(behind.wingInset, (460 - 186) / 2, "The wings start tucked in with the edges")
        expect(behind.contentScale == 1 && behind.contentDrop == 0, "At a notch the words only travel sideways")

        // Top of screen: flat against the top edge, words riding the bottom edge down.
        let bar = top.frame(forSize: NSSize(width: 200, height: 32))
        let flat = HUDToastIslandPose.hidden(opensTo: bar, anchor: top)
        expect(flat.frame.height == 0 && flat.frame.minY >= 982 && flat.frame.midX == bar.midX, "The bar grows out of the top edge")
        expectEqual(flat.contentDrop, -32, "Its words come down with its bottom edge")
        expectEqual(flat.contentScale, HUDToastIslandPose.hiddenWidthRatio, "And fit its width")

        // Floating: wholly behind the menu bar, and clipped there by the canvas.
        let pill = floating.frame(forSize: NSSize(width: 200, height: 32))
        let above = HUDToastIslandPose.hidden(opensTo: pill, anchor: floating)
        let canvas = HUDToast.islandCanvasFrame(anchor: floating, restingFrame: pill, expandedSize: nil)
        expectEqual(canvas.maxY, visible.maxY, "The pill's canvas ends at the menu bar")
        expect(above.frame.minY >= canvas.maxY, "The pill starts out of sight behind the menu bar")
        expect(above.contentDrop == 0 && above.shadow == 0, "The pill moves as one piece, with no stray shadow")

        for (anchor, frame) in [(notched, row), (top, bar), (floating, pill)] {
            let open = HUDToastIslandPose.open(frame, anchor: anchor)
            expect(
                open.frame == frame && open.wingInset == 0 && open.contentScale == 1 && open.contentDrop == 0 && open.shadow == 1,
                "Every island settles with its words in place"
            )
        }

        // An open card leaves the same way, keeping its corners.
        let card = top.frame(forSize: NSSize(width: 416, height: 92))
        let closing = HUDToastIslandPose.hidden(opensTo: card, anchor: top, expanded: true)
        expect(closing.frame.height == 0 && closing.contentDrop == -92 && closing.bottomRadius == 24, "An open card closes from its own size")

        let wide = notched.frame(forSize: NSSize(width: 446, height: 125))
        let tucking = HUDToastIslandPose.hidden(opensTo: wide, anchor: notched, expanded: true)
        expect(
            notch.contains(tucking.frame) && tucking.wingInset == 0 && tucking.contentScale < 1 && tucking.contentDrop < 0,
            "At a notch an open card shrinks into it, words and all"
        )

        let left = 1 - HUDToastSpring.islandClose.raw(HUDToastSpring.islandCloseSettle)
        expect(left * 300 < 0.5, "A closed island has settled before it's taken away (\(left * 300) pt left)")
        let model = HUDToastStageModel()
        model.setIslandPose(flat, in: canvas)
        expect(model.islandContentDrop == -32 && model.islandShadow == 0, "The stage takes the whole pose")
        model.clear()
        expect(model.islandContentDrop == 0 && model.islandContentScale == 1 && model.islandShadow == 1, "Clearing resets it")
    }

    private static func sizeOfIsland(_ content: HUDToastContent, expanded: Bool = false) -> NSSize {
        let hosting = NSHostingView(
            rootView: HUDToastStandalone(content: content, fixedWidth: nil, expandedIsland: expanded).toolboxDarkAppearance()
        )
        hosting.layoutSubtreeIfNeeded()
        return hosting.fittingSize
    }
}
