import AppKit
import CoreGraphics
import Foundation

/// Regression tests for the stuck mouse button: the Dock click tap filters every left click on
/// the Mac, so if it ever waits for the main thread, a busy Toolbox delays or loses the release.
extension SelfTestRunner {
    private final class DockTapRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var _posted: [CGEventType] = []
        private var _clicks: [DockClickTap.Click] = []
        private var _refreshes = 0

        var posted: [CGEventType] { lock.withLock { _posted } }
        var clicks: [DockClickTap.Click] { lock.withLock { _clicks } }
        var refreshes: Int { lock.withLock { _refreshes } }
        func post(_ type: CGEventType) { lock.withLock { _posted.append(type) } }
        func click(_ click: DockClickTap.Click) { lock.withLock { _clicks.append(click) } }
        func refresh() { lock.withLock { _refreshes += 1 } }
    }

    nonisolated private static let dockIconPoint = CGPoint(x: 500, y: 1040)
    nonisolated private static let documentPoint = CGPoint(x: 500, y: 400)

    /// A tap with one fake Dock icon that records replayed events instead of posting them.
    private static func makeDockTap(
        app: NSRunningApplication,
        recorder: DockTapRecorder,
        frontmostPID: pid_t? = nil,
        isHidden: Bool = false,
        hasOnScreenWindow: Bool = true,
        currentDockPID: pid_t = 100
    ) -> DockClickTap {
        let effectiveFrontmost = frontmostPID ?? app.processIdentifier
        let tap = DockClickTap(environment: DockClickTap.Environment(
            dockPID: { currentDockPID },
            isNearDockEdge: { $0.y > 900 },
            runningApp: { _ in app },
            frontmostPID: { effectiveFrontmost },
            isAppHidden: { _ in isHidden },
            hasOnScreenWindow: { _ in hasOnScreenWindow },
            postMouse: { type, _, _, _ in recorder.post(type) }
        ))
        tap.onClick = { recorder.click($0) }
        tap.onNeedsDockItems = { _ in recorder.refresh() }
        tap.setConfig(DockMinimizeConfig())
        tap.setDockItems([
            DockClickTap.DockItem(
                bundleID: "com.example.docked",
                bundleURLPath: nil,
                title: nil,
                frame: CGRect(x: 470, y: 1010, width: 60, height: 60)
            )
        ], dockPID: 100)
        return tap
    }

    private static func regularAppForDockTap() -> NSRunningApplication? {
        let app = NSWorkspace.shared.runningApplications.first {
            $0.activationPolicy == .regular && !$0.isTerminated
                && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }
        expect(app != nil, "Dock tap tests need one regular app running, such as Finder")
        return app
    }

    static func testDockClickTapRunsOffMainThread() {
        // A plain Mach port stands in for the event tap, so this also runs without Accessibility.
        let tap = DockClickTap()
        let installed = tap.install(makeTap: { _, _, _ in CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil) })
        expect(installed, "Dock click tap should install")
        expect(tap.runsOnDedicatedBackgroundRunLoopForTesting,
               "Dock click tap must run on its own thread: on the main run loop, a busy Toolbox holds back every app's mouse release")
        tap.uninstall()
        expect(!tap.isInstalled, "Dock click tap uninstall must clear the tap")

        let failing = DockClickTap()
        expect(!failing.install(makeTap: { _, _, _ in nil }), "Install must report failure when macOS refuses the tap")
        expect(!failing.isInstalled, "A refused tap must not count as installed")

        if PermissionsManager.isProcessTrusted() {
            let live = DockClickTap()
            expect(live.install(), "With Accessibility the real Dock click tap should install")
            expect(live.runsOnDedicatedBackgroundRunLoopForTesting, "The real Dock click tap must run on its own thread")
            live.uninstall()
        }
    }

    static func testDockClickTapIgnoresBlockedMainThread() {
        guard let app = regularAppForDockTap() else { return }
        let recorder = DockTapRecorder()
        let tap = makeDockTap(app: app, recorder: recorder)
        // Same hand-off as the module: the action waits for the main thread, the event does not.
        tap.onClick = { click in DispatchQueue.main.async { recorder.click(click) } }

        final class Results: @unchecked Sendable {
            var consumed: [Bool] = []
            var slowestMs = 0.0
        }
        let results = Results()
        let finished = DispatchSemaphore(value: 0)
        let steps: [(CGEventType, CGPoint)] = [
            (.leftMouseDown, documentPoint),
            (.leftMouseDragged, CGPoint(x: 620, y: 420)),
            (.leftMouseUp, CGPoint(x: 620, y: 420)),
            (.leftMouseDown, dockIconPoint),
            (.leftMouseUp, dockIconPoint)
        ]
        Thread.detachNewThread {
            for (type, point) in steps {
                let start = ProcessInfo.processInfo.systemUptime
                results.consumed.append(tap.shouldConsume(type: type, location: point, flags: [], clickCount: 1))
                results.slowestMs = max(results.slowestMs, (ProcessInfo.processInfo.systemUptime - start) * 1000)
            }
            finished.signal()
        }

        // Self-tests run on the main thread, so this wait is the blocked main thread.
        guard finished.wait(timeout: .now() + 1.5) == .success else {
            failures.append("Dock click tap waited for a blocked main thread, which leaves the mouse button stuck down")
            return
        }
        expectEqual(results.consumed, [false, false, false, true, true],
                    "Clicks away from the Dock pass through; a Dock icon click is held")
        expect(results.slowestMs < 50,
               "Every event must be decided within 50 ms while the main thread is blocked (slowest \(results.slowestMs) ms)")
        expect(recorder.clicks.isEmpty, "The Dock action must wait for the main thread without holding the event")
    }

    static func testDockClickTapLookupsIgnoreBlockedMainThread() {
        // The test above fakes these. Here the real ones run, because an AppKit call that quietly
        // waited for the main thread would bring the stuck button back. Read-only: posts nothing.
        let environment = DockClickTap.Environment()
        let finder = DockClickTap.DockItem(bundleID: "com.apple.finder", bundleURLPath: nil, title: nil, frame: .zero)
        let finished = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            _ = environment.dockPID()
            _ = environment.isNearDockEdge(dockIconPoint)
            _ = environment.frontmostPID()
            if let app = environment.runningApp(finder) {
                _ = environment.hasOnScreenWindow(app.processIdentifier)
            }
            finished.signal()
        }
        expect(finished.wait(timeout: .now() + 0.9) == .success,
               "Dock lookups must finish while the main thread is blocked, before macOS gives up on the tap")
    }

    static func testDockClickTapHandsClickToModule() {
        guard let app = regularAppForDockTap() else { return }
        let recorder = DockTapRecorder()
        let tap = makeDockTap(app: app, recorder: recorder)
        // Not started, so the module has no action for the click and must give it back.
        let module = DockMinimizeModule(clickTap: tap)
        _ = tap.shouldConsume(type: .leftMouseDown, location: dockIconPoint, flags: [], clickCount: 1)
        _ = tap.shouldConsume(type: .leftMouseUp, location: dockIconPoint, flags: [], clickCount: 1)
        expectEqual(recorder.posted, [], "The module must act later, not inside the tap callback")

        let deadline = Date().addingTimeInterval(0.4)
        while recorder.posted.isEmpty, Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        expectEqual(recorder.posted, [.leftMouseDown, .leftMouseUp],
                    "A click the module has no action for must go back to the Dock")
        expect(!module.isRunning, "Handling a leftover click must not start the module")
    }

    static func testDockClickTapPressLifecycle() {
        guard let app = regularAppForDockTap() else { return }
        func send(_ tap: DockClickTap, _ type: CGEventType, _ point: CGPoint, flags: CGEventFlags = [], clicks: Int64 = 1) -> Bool {
            tap.shouldConsume(type: type, location: point, flags: flags, clickCount: clicks)
        }

        // Click with a little jitter: held throughout, reported once, nothing replayed.
        do {
            let recorder = DockTapRecorder()
            let tap = makeDockTap(app: app, recorder: recorder)
            expect(send(tap, .leftMouseDown, dockIconPoint), "Dock press should be held")
            expect(send(tap, .leftMouseDragged, CGPoint(x: 502, y: 1041)), "Jitter should stay held")
            expect(send(tap, .leftMouseUp, CGPoint(x: 502, y: 1041)), "Dock release should be held")
            expectEqual(recorder.clicks.count, 1, "One click should be reported")
            expectEqual(recorder.posted, [], "A click must not be replayed by the tap itself")
            expect(!send(tap, .leftMouseUp, documentPoint), "The next release must never be swallowed")
        }

        // Dragging the icon: the Dock gets the press back, then the real drag and release.
        do {
            let recorder = DockTapRecorder()
            let tap = makeDockTap(app: app, recorder: recorder)
            _ = send(tap, .leftMouseDown, dockIconPoint)
            expect(send(tap, .leftMouseDragged, CGPoint(x: 520, y: 1040)), "The drag that crosses the threshold is replaced by the replay")
            expectEqual(recorder.posted, [.leftMouseDown, .leftMouseDragged], "The Dock should receive the press, then the drag")
            expect(!send(tap, .leftMouseDragged, CGPoint(x: 540, y: 1040)), "Later drags pass through")
            expect(!send(tap, .leftMouseUp, CGPoint(x: 540, y: 1040)), "The release must reach the Dock after a replayed press")
            expect(recorder.clicks.isEmpty, "A drag is not a click")
            expectEqual(recorder.refreshes, 1, "Moving an icon should refresh the snapshot")
        }

        // A fast flick with no drag event still gets a matched press and release.
        do {
            let recorder = DockTapRecorder()
            let tap = makeDockTap(app: app, recorder: recorder)
            _ = send(tap, .leftMouseDown, dockIconPoint)
            expect(send(tap, .leftMouseUp, CGPoint(x: 560, y: 1040)), "Flick release is replaced by the replay")
            expectEqual(recorder.posted, [.leftMouseDown, .leftMouseUp], "Flick must replay a matched press and release")
        }

        // Presses that are not ours to hold.
        func passes(
            _ message: String,
            frontmostPID: pid_t? = nil,
            hasOnScreenWindow: Bool = true,
            dockPID: pid_t = 100,
            flags: CGEventFlags = [],
            setUp: (DockClickTap) -> Void = { _ in }
        ) {
            let tap = makeDockTap(
                app: app,
                recorder: DockTapRecorder(),
                frontmostPID: frontmostPID,
                hasOnScreenWindow: hasOnScreenWindow,
                currentDockPID: dockPID
            )
            setUp(tap)
            expect(!send(tap, .leftMouseDown, dockIconPoint, flags: flags), message)
            expect(!send(tap, .leftMouseUp, dockIconPoint, flags: flags), "\(message) (release)")
        }
        let otherPID = app.processIdentifier + 999
        passes("Background app with visible window should pass straight to Dock",
               frontmostPID: otherPID, hasOnScreenWindow: true)
        passes("Background app in sendToBack mode should pass straight to Dock",
               frontmostPID: otherPID, hasOnScreenWindow: false) {
            var config = DockMinimizeConfig()
            config.actionMode = .sendToBack
            $0.setConfig(config)
        }
        passes("Press should pass when the Dock has restarted", dockPID: 200)
        passes("Modified press should pass", flags: .maskCommand)
        passes("Press should pass during Expose") { $0.setExposeActive(true) }
        passes("Press should pass with no icon snapshot") { $0.setDockItems([], dockPID: nil) }
        passes("Excluded app press should pass") {
            var config = DockMinimizeConfig()
            config.excludedBundleIDs = ["COM.example.docked"]
            $0.setConfig(config)
        }
        passes("First press should pass in double-click mode") {
            var config = DockMinimizeConfig()
            config.clickMode = .doubleClick
            $0.setConfig(config)
        }

        // Background app that we hid or that has no on-screen windows (all minimized) must still be held.
        do {
            let tap = makeDockTap(app: app, recorder: DockTapRecorder(), frontmostPID: otherPID, isHidden: true, hasOnScreenWindow: true)
            expect(send(tap, .leftMouseDown, dockIconPoint), "NSRunningApplication-hidden background app press should be held")
            expect(send(tap, .leftMouseUp, dockIconPoint), "NSRunningApplication-hidden background app release should be held")
        }
        do {
            let tap = makeDockTap(app: app, recorder: DockTapRecorder(), frontmostPID: otherPID, hasOnScreenWindow: true)
            tap.setHiddenPIDs([app.processIdentifier])
            expect(send(tap, .leftMouseDown, dockIconPoint), "Hidden background app press should be held")
            expect(send(tap, .leftMouseUp, dockIconPoint), "Hidden background app release should be held")
        }
        do {
            let tap = makeDockTap(app: app, recorder: DockTapRecorder(), frontmostPID: otherPID, hasOnScreenWindow: false)
            expect(send(tap, .leftMouseDown, dockIconPoint), "Minimized-candidate background app press should be held")
            expect(send(tap, .leftMouseUp, dockIconPoint), "Minimized-candidate background app release should be held")
        }
    }

    static func testDockClickTapReplayGuard() {
        guard let app = regularAppForDockTap() else { return }
        let recorder = DockTapRecorder()
        let tap = makeDockTap(app: app, recorder: recorder)
        _ = tap.shouldConsume(type: .leftMouseDown, location: dockIconPoint, flags: [], clickCount: 1)
        _ = tap.shouldConsume(type: .leftMouseUp, location: dockIconPoint, flags: [], clickCount: 1)
        guard let click = recorder.clicks.first else {
            failures.append("Dock click should be reported")
            return
        }
        expect(tap.canReplay(click, now: click.releasedAt + 0.1), "A fresh click can be replayed")
        expect(!tap.canReplay(click, now: click.releasedAt + 2), "An old click must not pull the pointer back to the Dock")
        expect(tap.isActionable(click, now: click.releasedAt + 0.1), "A fresh latest Dock click is actionable")
        expect(!tap.isActionable(click, now: click.releasedAt + 1.5), "A stale Dock click must be dropped instead of firing late")

        tap.replay(click)
        expectEqual(recorder.posted, [.leftMouseDown, .leftMouseUp], "Replay must always send a matched press and release")

        // A non-Dock press invalidates replay (would end the new press early), but does not supersede the Dock click ID.
        _ = tap.shouldConsume(type: .leftMouseDown, location: documentPoint, flags: [], clickCount: 1)
        expect(!tap.canReplay(click, now: click.releasedAt + 0.1),
               "Once a newer press starts, a replayed release would end it early")

        // A newer Dock click supersedes the previous one so queued clicks never play back in a burst.
        _ = tap.shouldConsume(type: .leftMouseDown, location: dockIconPoint, flags: [], clickCount: 1)
        _ = tap.shouldConsume(type: .leftMouseUp, location: dockIconPoint, flags: [], clickCount: 1)
        expect(!tap.isActionable(click, now: click.releasedAt + 0.1),
               "A superseded Dock click must be dropped instead of playing in a backlog")
        if let second = recorder.clicks.last {
            expect(tap.isActionable(second, now: second.releasedAt + 0.1),
                   "The latest Dock click must remain actionable")
        }

        // End-to-end coalescing: 3 rapid Dock clicks queued while main thread is busy must only
        // replay once (for the latest click), never as a burst of 3.
        do {
            let burstRecorder = DockTapRecorder()
            let burstTap = makeDockTap(app: app, recorder: burstRecorder)
            let module = DockMinimizeModule(clickTap: burstTap)
            for _ in 0..<3 {
                _ = burstTap.shouldConsume(type: .leftMouseDown, location: dockIconPoint, flags: [], clickCount: 1)
                _ = burstTap.shouldConsume(type: .leftMouseUp, location: dockIconPoint, flags: [], clickCount: 1)
            }
            let deadline = Date().addingTimeInterval(0.6)
            while burstRecorder.posted.isEmpty, Date() < deadline {
                RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
            }
            // Give any stray queued blocks a brief chance to run so a burst would be caught.
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.08))
            expectEqual(burstRecorder.posted, [.leftMouseDown, .leftMouseUp],
                        "Rapid backlogged Dock clicks must coalesce to at most one action, never a burst")
            expect(!module.isRunning, "Handling coalesced clicks must not start the module")
        }
    }
}
