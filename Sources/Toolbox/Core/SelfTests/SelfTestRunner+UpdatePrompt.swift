import AppKit
import Foundation
import Sparkle

/// Fake feed for `UpdatePromptRevalidator` scenarios: records probe calls and answers them on demand.
@MainActor
private final class RevalidatorFakeFeed {
    private var pending: [@MainActor @Sendable (String?) -> Void] = []
    private(set) var calls = 0

    func probe(_ completion: @escaping @MainActor @Sendable (String?) -> Void) {
        calls += 1
        pending.append(completion)
    }

    func respond(_ version: String?) {
        guard !pending.isEmpty else { return }
        pending.removeFirst()(version)
    }
}

@MainActor
private final class RevalidatorScenario {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    let feed = RevalidatorFakeFeed()
    var replies: [SPUUserUpdateChoice] = []
    var superseded: [String] = []
    var verifyingCount = 0
    lazy var revalidator: UpdatePromptRevalidator = {
        let revalidator = UpdatePromptRevalidator(
            probe: { [feed] completion in feed.probe(completion) },
            now: { [unowned self] in self.now }
        )
        revalidator.onSuperseded = { [unowned self] presented, latest, installRequested in
            self.superseded.append("\(presented)->\(latest)" + (installRequested ? " install" : ""))
        }
        revalidator.onVerifyingInstall = { [unowned self] in self.verifyingCount += 1 }
        return revalidator
    }()

    /// Presents a prompt for `version` and returns the reply the dialog would call.
    func present(_ version: String) -> (SPUUserUpdateChoice) -> Void {
        revalidator.begin(version: version, revalidateEvery: nil) { [unowned self] choice in
            self.replies.append(choice)
        }
    }

    func advance(days: Double) {
        now = now.addingTimeInterval(days * 86_400)
    }
}

extension SelfTestRunner {
    static func testUpdateFeedProbeAndAppcastInvariant() {
        let multiItem = """
        <?xml version="1.0" standalone="yes"?>
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0"><channel>
        <item><title>1.6.9</title>
          <sparkle:version>1.6.9</sparkle:version><sparkle:shortVersionString>1.6.9</sparkle:shortVersionString>
          <description sparkle:format="markdown"><![CDATA[<sparkle:version>9.9.9</sparkle:version>]]></description>
          <enclosure url="https://example.com/v1.6.9/Toolbox-1.6.9.zip" length="1"/>
        </item>
        <item><title>1.6.10</title>
          <sparkle:version>1.6.10</sparkle:version><sparkle:shortVersionString>1.6.10</sparkle:shortVersionString>
          <enclosure url="https://example.com/v1.6.10/Toolbox-1.6.10.zip" length="1"/>
          <sparkle:deltas><enclosure url="https://example.com/delta.delta" sparkle:deltaFrom="1.6.9" length="1"/></sparkle:deltas>
        </item>
        </channel></rss>
        """
        let items = UpdateFeedProbe.items(inAppcast: Data(multiItem.utf8)) ?? []
        expectEqual(items.count, 2, "Multi-item fixture should parse into 2 items")
        expectEqual(items.first?.displayVersion, "1.6.9", "CDATA release notes must not leak into the item version")
        expectEqual(items.last?.deltaCount, 1, "Delta enclosures must be counted separately")
        expectEqual(items.last?.enclosureURL, "https://example.com/v1.6.10/Toolbox-1.6.10.zip", "Delta enclosure must not replace the full-update URL")
        expectEqual(UpdateFeedProbe.latestVersion(inAppcast: Data(multiItem.utf8)), "1.6.10", "Latest version must compare numerically (1.6.10 > 1.6.9)")

        let legacy = """
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0"><channel><item>
        <enclosure url="https://example.com/a.zip" sparkle:version="42" sparkle:shortVersionString="2.0.1" length="1"/>
        </item></channel></rss>
        """
        let legacyItems = UpdateFeedProbe.items(inAppcast: Data(legacy.utf8)) ?? []
        expectEqual(legacyItems.first?.version, "42", "Legacy enclosure attribute sparkle:version should parse")
        expectEqual(UpdateFeedProbe.latestVersion(inAppcast: Data(legacy.utf8)), "2.0.1", "Legacy feeds should report the short version")

        expectEqual(UpdateFeedProbe.latestVersion(inAppcast: Data("not xml <".utf8)), nil, "Malformed feeds must report nil")
        expectEqual(UpdateFeedProbe.latestVersion(inAppcast: Data("<rss><channel/></rss>".utf8)), nil, "Empty feeds must report nil")

        // Release-pipeline invariant: the committed feed carries exactly one full release, which
        // is what makes every Sparkle update a single jump to the newest version.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // SelfTests
            .deletingLastPathComponent()  // Core
            .deletingLastPathComponent()  // Toolbox
            .deletingLastPathComponent()  // Sources
            .deletingLastPathComponent()  // repository root
        let appcastURL = repoRoot.appendingPathComponent("releases/appcast.xml")
        guard let appcastData = try? Data(contentsOf: appcastURL),
              let feedItems = UpdateFeedProbe.items(inAppcast: appcastData) else {
            print("  (skipping appcast invariant: \(appcastURL.path) is not readable)")
            return
        }
        expectEqual(feedItems.count, 1, "releases/appcast.xml must advertise exactly one release")
        guard let item = feedItems.first, let feedVersion = item.displayVersion else {
            expect(false, "releases/appcast.xml item must carry sparkle:shortVersionString")
            return
        }
        expect(item.version != nil, "releases/appcast.xml item must carry sparkle:version")
        expectEqual(item.deltaCount, 0, "releases/appcast.xml must not carry delta updates")
        expect(
            item.enclosureURL?.hasSuffix("/v\(feedVersion)/Toolbox-\(feedVersion).zip") == true,
            "Appcast enclosure must point at the v\(feedVersion) release zip, got \(item.enclosureURL ?? "nil")"
        )
        if let sourceVersion = try? String(contentsOf: repoRoot.appendingPathComponent("VERSION"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines) {
            expect(
                !UpdateManager.isNewerVersion(feedVersion, than: sourceVersion),
                "Appcast v\(feedVersion) must not be newer than VERSION \(sourceVersion)"
            )
        }
    }

    static func testUpdatePromptRevalidation() {
        // Fresh prompt: install goes straight through without reading the feed.
        do {
            let s = RevalidatorScenario()
            let reply = s.present("1.6.9")
            reply(.install)
            expectEqual(s.replies, [.install], "Fresh prompt install must reach Sparkle immediately")
            expectEqual(s.feed.calls, 0, "Fresh prompt install must not read the feed")
            expectEqual(s.revalidator.state, .idle, "Revalidator must be idle after the reply")
        }

        // The Dec 9 sequence: v1.6.9 prompt waits five days while v1.6.10 ships, then the user installs.
        do {
            let s = RevalidatorScenario()
            let reply = s.present("1.6.9")
            s.advance(days: 5)
            reply(.install)
            expectEqual(s.replies, [], "Stale install must wait for the feed read")
            expectEqual(s.feed.calls, 1, "Stale install must read the feed once")
            expectEqual(s.verifyingCount, 1, "Stale install must show the verifying state")
            s.feed.respond("1.6.10")
            expectEqual(s.replies, [.dismiss], "Superseded prompt must be dismissed, not installed")
            expectEqual(s.superseded, ["1.6.9->1.6.10 install"], "Supersede must report the versions and the user's install choice")
            expectEqual(s.revalidator.state, .idle, "Revalidator must be idle after superseding")
            reply(.install)
            expectEqual(s.replies, [.dismiss], "A superseded prompt's reply must not reach Sparkle again")
        }

        // Stale install where the feed still names the presented version installs it.
        do {
            let s = RevalidatorScenario()
            let reply = s.present("1.6.10")
            s.advance(days: 2)
            reply(.install)
            s.feed.respond("1.6.10")
            expectEqual(s.replies, [.install], "Unchanged feed must let the stale install proceed")
            expectEqual(s.superseded, [], "Unchanged feed must not supersede")
        }

        // Feed failure never blocks an install.
        do {
            let s = RevalidatorScenario()
            let reply = s.present("1.6.9")
            s.advance(days: 2)
            reply(.install)
            s.feed.respond(nil)
            expectEqual(s.replies, [.install], "Feed failure must fail open and install")
        }

        // Timer revalidation with an unchanged feed keeps the prompt and refreshes its read time.
        do {
            let s = RevalidatorScenario()
            let reply = s.present("1.6.9")
            s.advance(days: 1)
            s.revalidator.revalidate()
            s.feed.respond("1.6.9")
            expectEqual(s.replies, [], "Unchanged feed must not answer the prompt")
            if case .awaitingChoice(let prompt) = s.revalidator.state {
                expectEqual(prompt.verifiedAt, s.now, "Successful read must refresh verifiedAt")
            } else {
                expect(false, "Prompt must keep waiting after an unchanged read, got \(s.revalidator.state)")
            }
            s.revalidator.revalidate()
            expectEqual(s.feed.calls, 1, "A just-verified prompt must not read the feed again")
            reply(.install)
            expectEqual(s.replies, [.install], "Install right after a read must go straight through")
            expectEqual(s.feed.calls, 1, "Install right after a read must not read the feed again")
        }

        // Timer revalidation that finds a newer release dismisses the prompt on its own.
        do {
            let s = RevalidatorScenario()
            _ = s.present("1.6.9")
            s.advance(days: 1)
            s.revalidator.revalidate()
            s.feed.respond("1.6.10")
            expectEqual(s.replies, [.dismiss], "Newer feed must dismiss a waiting prompt")
            expectEqual(s.superseded, ["1.6.9->1.6.10"], "Timer supersede must be reported without an install choice")
        }

        // "Later" while a timer read is in flight wins; the late feed answer is ignored.
        do {
            let s = RevalidatorScenario()
            let reply = s.present("1.6.9")
            s.advance(days: 1)
            s.revalidator.revalidate()
            reply(.dismiss)
            expectEqual(s.replies, [.dismiss], "Later must reach Sparkle immediately")
            s.feed.respond("1.6.10")
            expectEqual(s.replies, [.dismiss], "Late feed answer must not reply twice")
            expectEqual(s.superseded, [], "Late feed answer must not supersede an answered prompt")
        }

        // Install while a timer read is in flight waits for that read.
        do {
            let s = RevalidatorScenario()
            let reply = s.present("1.6.9")
            s.advance(days: 1)
            s.revalidator.revalidate()
            reply(.install)
            expectEqual(s.feed.calls, 1, "Install during a read must reuse it")
            s.feed.respond("1.6.9")
            expectEqual(s.replies, [.install], "Install must proceed once the in-flight read confirms the version")
        }

        // A newer prompt invalidates the previous prompt's reply.
        do {
            let s = RevalidatorScenario()
            let oldReply = s.present("1.6.9")
            let newReply = s.present("1.6.10")
            oldReply(.install)
            expectEqual(s.replies, [], "Reply from a replaced prompt must be ignored")
            newReply(.install)
            expectEqual(s.replies, [.install], "Current prompt reply must reach Sparkle")
        }

        // Cancelling (or closing the dialog) while an install waits on the feed withdraws the install.
        do {
            let s = RevalidatorScenario()
            let reply = s.present("1.6.9")
            s.advance(days: 1)
            s.revalidator.cancelVerification()
            expectEqual(s.replies, [], "Cancel with no feed read in flight must not answer the prompt")
            reply(.install)
            s.revalidator.cancelVerification()
            expectEqual(s.replies, [.dismiss], "Cancel during install verification must dismiss")
            s.feed.respond("1.6.9")
            expectEqual(s.replies, [.dismiss], "Feed answer after cancel must not start the install")
            expect(!s.revalidator.hasPendingPrompt, "Cancel must clear the pending prompt")
        }

        // The dialog routes both Cancel and the window close button to the verifying cancel hook.
        do {
            let dialog = ToolboxUpdateWindowController()
            dialog.populatePreviewAvailable(version: "1.6.9", currentVersion: "1.6.8", sizeBytes: 1_000_000, notes: "Notes")
            var cancels = 0
            dialog.showVerifyingLatestRelease { cancels += 1 }
            expectEqual(dialog.currentPrimaryTitleForTesting, "Checking for a newer version…", "Verifying state primary title mismatch")
            expectEqual(dialog.currentSecondaryTitleForTesting, "Cancel", "Verifying state must offer Cancel")
            dialog.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: dialog.window))
            expectEqual(cancels, 1, "Closing the dialog while verifying must cancel the pending install")
            dialog.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: dialog.window))
            expectEqual(cancels, 1, "The verifying cancel hook must fire only once")
            expect(!dialog.window.isVisible, "Verifying dialog test must stay offscreen")
        }

        // Sparkle ending the session mid-read drops the read without replying.
        do {
            let s = RevalidatorScenario()
            let reply = s.present("1.6.9")
            s.advance(days: 1)
            reply(.install)
            s.revalidator.reset()
            s.feed.respond("1.6.10")
            expectEqual(s.replies, [], "Reset must drop the pending reply")
            expectEqual(s.superseded, [], "Reset must drop the pending supersede")
            expect(!s.revalidator.hasPendingPrompt, "Reset must clear the pending prompt")
        }
    }

    static func testUpdateSingleConfirmation() {
        // A prompt replaced after the user chose to update carries that answer to its replacement.
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let approval = UpdatePromptRevalidator.PreapprovedInstall(version: "1.6.10", expiresAt: now.addingTimeInterval(120))
        expect(UpdatePromptRevalidator.isPreapproved("1.6.10", by: approval, now: now), "Replacement for the approved version must install without asking")
        expect(UpdatePromptRevalidator.isPreapproved("1.6.11", by: approval, now: now), "An even newer replacement must stay approved")
        expect(!UpdatePromptRevalidator.isPreapproved("1.6.9", by: approval, now: now), "A version older than the approved one must ask")
        expect(!UpdatePromptRevalidator.isPreapproved("1.6.10", by: approval, now: now.addingTimeInterval(121)), "An expired approval must ask")
        expect(!UpdatePromptRevalidator.isPreapproved("1.6.10", by: nil, now: now), "Without an approval the prompt must ask")

        // "Update and relaunch" is the only confirmation: the ready step installs straight away.
        let manager = UpdateManager.shared
        manager.resetInstallConfirmation()
        manager.noteUpdatePromptChoice(.install)
        expect(manager.hasConfirmedInstallThisSession, "Accepting the update prompt must confirm the install")
        var replies: [SPUUserUpdateChoice] = []
        manager.handleReadyToInstall { replies.append($0) }
        expectEqual(replies, [.install], "A confirmed install must relaunch without a second prompt")
        expect(!manager.updateWindowController.window.isVisible, "A confirmed install must not show the Restart prompt")

        manager.noteUpdatePromptChoice(.dismiss)
        expect(!manager.hasConfirmedInstallThisSession, "Choosing Later must not confirm an install")
        manager.noteUpdatePromptChoice(.install)
        manager.resetInstallConfirmation()
        expect(!manager.hasConfirmedInstallThisSession, "Ending the Sparkle session must clear the confirmation")
    }
}
