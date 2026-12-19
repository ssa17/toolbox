import AppKit
import SwiftUI

extension SelfTestRunner {
    /// Scroll Direction settings page: device card copy, the caption for each target, the test
    /// pad status lines, and the `.shortcuts` deep link landing on the Shortcut section.
    static func testScrollDirectionSettingsLayout() {
        typealias Copy = ScrollDirectionSettingsSummary

        expectEqual(
            ModuleRegistry.shared.scrollDirection.id,
            "scroll_direction",
            "Scroll Direction settings layout suite must target the Scroll Direction module"
        )

        // Device cards: one per target, mouse first, sentence-case titles.
        expectEqual(ScrollTarget.allCases, [.mouse, .trackpad], "Device cards must show Mouse wheel, then Trackpad")
        expectEqual(Copy.cardTitle(for: .mouse), "Mouse wheel", "Mouse card title")
        expectEqual(Copy.cardTitle(for: .trackpad), "Trackpad", "Trackpad card title")
        expectEqual(Copy.cardSubtitle(for: .mouse), "Classic wheels. The trackpad stays as is.", "Mouse card subtitle")
        expectEqual(
            Copy.cardSubtitle(for: .trackpad),
            "Trackpad gestures and smooth mice like Magic Mouse.",
            "Trackpad card subtitle"
        )

        // Caption under the cards names the flipped device and the one left alone.
        expectEqual(
            Copy.caption(for: .mouse),
            "Flips only the mouse wheel. The trackpad follows System Settings.",
            "Mouse caption"
        )
        expectEqual(
            Copy.caption(for: .trackpad),
            "Flips only the trackpad. The mouse wheel follows System Settings.",
            "Trackpad caption"
        )
        expect(Copy.caption(for: .mouse) != Copy.caption(for: .trackpad), "Each target needs its own caption")

        // Test pad status line.
        expectEqual(
            Copy.testStatus(isEnabled: false, accessibilityGranted: true, target: .mouse, observed: nil),
            "Turn this on, then scroll with your mouse to check.",
            "Off status"
        )
        expectEqual(
            Copy.testStatus(isEnabled: false, accessibilityGranted: false, target: .trackpad, observed: nil),
            "Allow Accessibility and turn this on to flip the trackpad.",
            "Off status without Accessibility"
        )
        expectEqual(
            Copy.testStatus(isEnabled: true, accessibilityGranted: true, target: .mouse, observed: nil),
            "Waiting for the first scroll from your mouse or trackpad.",
            "Waiting status"
        )
        expectEqual(
            Copy.testStatus(isEnabled: true, accessibilityGranted: true, target: .mouse, observed: .mouse),
            "Flipping mouse scrolling as intended.",
            "Matching status"
        )
        expectEqual(
            Copy.testStatus(isEnabled: true, accessibilityGranted: true, target: .mouse, observed: .trackpad),
            "Your device scrolls like a trackpad. Pick Trackpad to flip it.",
            "Mismatch status points at the other card"
        )
        expectEqual(Copy.detectedDevice(.mouse), "Mouse, line events", "Pad label for line-based events")
        expectEqual(Copy.detectedDevice(.trackpad), "Trackpad, pixel events", "Pad label for pixel-based events")

        // Copy rules: no em dashes, short subtitles.
        var allCopy = [
            Copy.deviceSectionTitle, Copy.shortcutSectionTitle, Copy.shortcutTitle, Copy.shortcutSubtitle,
            Copy.testPadTitle, Copy.testPadSummary, Copy.padIdleHint,
            Copy.direction(movingUp: true), Copy.direction(movingUp: false)
        ]
        for target in ScrollTarget.allCases {
            allCopy += [Copy.cardTitle(for: target), Copy.cardSubtitle(for: target), Copy.caption(for: target), Copy.detectedDevice(target)]
            for observed in [nil] + ScrollTarget.allCases.map(Optional.some) {
                for enabled in [false, true] {
                    allCopy.append(Copy.testStatus(isEnabled: enabled, accessibilityGranted: false, target: target, observed: observed))
                }
            }
        }
        for text in allCopy {
            expect(!text.contains("\u{2014}"), "Em dash in Scroll Direction page copy: \(text)")
            expect(text.split(separator: " ").count <= 12, "Scroll Direction copy must stay short: \(text)")
        }

        // Deep link: the shortcut row flashes with the container's key for this module.
        expectEqual(
            ToolboxShortcutRow.highlightKey(moduleID: "scroll_direction"),
            AnchorHighlightState.moduleKey(moduleID: "scroll_direction", anchor: .shortcuts),
            "Scroll Direction shortcut row must flash on the .shortcuts deep link"
        )

        testScrollDirectionShortcutsAnchorScrolls()
    }

    /// Renders the page in a short main window with a pending `.shortcuts` focus and checks the
    /// container scrolled down to it, proving the anchor id is on the page.
    private static func testScrollDirectionShortcutsAnchorScrolls() {
        func scrollOffset(focusing anchor: ModuleFocusAnchor?) -> CGFloat? {
            let nav = NavigationState()
            nav.isSidebarVisible = true
            nav.selection = .module("scroll_direction")
            // The module container reads the pending focus from the shared navigation state.
            let sharedNav = MainWindowController.shared.navState
            let previousFocus = sharedNav.pendingModuleFocus
            sharedNav.pendingModuleFocus = anchor.map { PendingModuleFocus(moduleID: "scroll_direction", anchor: $0) }
            defer { sharedNav.pendingModuleFocus = previousFocus }
            let size = NSSize(width: 940, height: 420)
            let hosting = NSHostingView(rootView: MainWindowController.makeRootView(navState: nav))
            hosting.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(
                contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentView = hosting
            // Offscreen but ordered in, so SwiftUI runs onAppear and the container's focus handler.
            window.orderFrontRegardless()
            defer {
                window.orderOut(nil)
                window.contentView = nil
            }
            hosting.layoutSubtreeIfNeeded()
            let deadline = Date().addingTimeInterval(1.0)
            while Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                hosting.layoutSubtreeIfNeeded()
                if anchor != nil, sharedNav.pendingModuleFocus == nil { break }
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
            func scrollViews(in view: NSView) -> [NSScrollView] {
                (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews(in:))
            }
            guard let scrollView = scrollViews(in: hosting).max(by: { $0.frame.width < $1.frame.width }) else {
                return nil
            }
            return scrollView.contentView.bounds.origin.y
        }

        guard let resting = scrollOffset(focusing: nil),
              let focused = scrollOffset(focusing: .shortcuts) else {
            fail("Scroll Direction page must render inside a scroll view")
            return
        }
        expect(resting < 1, "Scroll Direction page must open at the top (offset \(resting))")
        expect(focused > 40, "The .shortcuts deep link must scroll to the Shortcut section (offset \(focused))")
    }
}
