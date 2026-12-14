import Foundation
import Network
import Sparkle

/// Loopback HTTP server that answers every request with the current appcast body.
private final class LocalFeedServer: @unchecked Sendable {
    private let lock = NSLock()
    private var body = Data()
    private var requests = 0
    private let queue = DispatchQueue(label: "toolbox.selftest.local-feed")
    private var listener: NWListener?

    var requestCount: Int { lock.withLock { requests } }

    func setFeed(_ xml: String) {
        lock.withLock { body = Data(xml.utf8) }
    }

    /// Starts on an ephemeral 127.0.0.1 port and returns it, or nil if the listener cannot start.
    func start() -> UInt16? {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        guard let listener = try? NWListener(using: params) else { return nil }
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready, .failed, .cancelled: ready.signal()
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.serve(connection)
        }
        listener.start(queue: queue)
        _ = ready.wait(timeout: .now() + 5)
        self.listener = listener
        return listener.port?.rawValue
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] _, _, _, _ in
            guard let self else {
                connection.cancel()
                return
            }
            let payload: Data = self.lock.withLock {
                self.requests += 1
                return self.body
            }
            var response = Data((
                "HTTP/1.1 200 OK\r\nContent-Type: application/rss+xml\r\n"
                    + "Content-Length: \(payload.count)\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n"
            ).utf8)
            response.append(payload)
            connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}

/// Records what Sparkle asks the UI to do, without showing anything.
@MainActor
private final class RecordingUserDriver: NSObject, SPUUserDriver {
    struct Found {
        let version: String
        let stage: SPUUserUpdateStage
        let reply: (SPUUserUpdateChoice) -> Void
    }

    var found: [Found] = []
    var focusRequests = 0
    var dismissInstallationCount = 0
    var downloadsStarted = 0
    var errors: [String] = []

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
    }
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}
    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        found.append(Found(version: appcastItem.displayVersionString, stage: state.stage, reply: reply))
    }
    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}
    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        errors.append("not found: \(error.localizedDescription)")
        acknowledgement()
    }
    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        errors.append("error: \(error.localizedDescription)")
        acknowledgement()
    }
    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        downloadsStarted += 1
        cancellation()
    }
    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {}
    func showDownloadDidReceiveData(ofLength length: UInt64) {}
    func showDownloadDidStartExtractingUpdate() {}
    func showExtractionReceivedProgress(_ progress: Double) {}
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        reply(.dismiss)
    }
    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {}
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }
    func dismissUpdateInstallation() {
        dismissInstallationCount += 1
    }
    func showUpdateInFocus() {
        focusRequests += 1
    }
}

@MainActor
private final class SupersedeRecorder {
    var latest: String?
    var installRequested = false
    var now = Date()
}

extension SelfTestRunner {
    /// Drives the real Sparkle framework against a loopback feed to pin down the two Sparkle
    /// behaviors the stale-prompt fix depends on:
    /// 1. While an "update found" prompt waits, Sparkle neither runs background checks nor
    ///    re-reads the feed for a user check (the cause of the two-step v1.6.8 -> v1.6.9 -> v1.6.10 update).
    /// 2. Answering the prompt with `.dismiss` closes the session, after which a user check
    ///    presents the newer release (what `UpdatePromptRevalidator` + `UpdateManager` rely on).
    /// Uses a throwaway host bundle with its own bundle ID, so Toolbox's own update defaults stay untouched.
    static func testSparkleStalePromptEndToEnd() {
        let server = LocalFeedServer()
        guard let port = server.start() else {
            print("  (skipping Sparkle end-to-end: could not open a loopback listener)")
            return
        }
        defer { server.stop() }

        let hostID = "com.syed.Toolbox.selftest.sparkle-e2e"
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ToolboxSparkleE2E-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: root)
            UserDefaults.standard.removePersistentDomain(forName: hostID)
            // cfprefsd leaves an empty plist behind for the removed domain; drop it too.
            let prefs = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Preferences/\(hostID).plist")
            try? FileManager.default.removeItem(at: prefs)
        }

        let feedURL = URL(string: "http://127.0.0.1:\(port)/appcast.xml")!
        guard let hostBundle = makeSparkleTestHostBundle(at: root, bundleID: hostID, version: "1.6.8", feedURL: feedURL) else {
            expect(false, "Could not create the Sparkle test host bundle")
            return
        }

        server.setFeed(sparkleTestAppcast(version: "1.6.9"))
        let driver = RecordingUserDriver()
        let updater = SPUUpdater(hostBundle: hostBundle, applicationBundle: hostBundle, userDriver: driver, delegate: nil)
        do {
            try updater.start()
        } catch {
            expect(false, "Sparkle test updater failed to start: \(error.localizedDescription)")
            return
        }

        // Step 1: a check finds v1.6.9 and the prompt waits for an answer.
        updater.checkForUpdates()
        spinUntil(timeout: 10) { !driver.found.isEmpty || !driver.errors.isEmpty }
        guard let stalePrompt = driver.found.first else {
            expect(false, "Sparkle must present v1.6.9 from the loopback feed (errors: \(driver.errors))")
            return
        }
        expectEqual(stalePrompt.version, "1.6.9", "First prompt must offer the feed's v1.6.9")
        expect(stalePrompt.stage == .notDownloaded, "First prompt must not have downloaded anything")
        expect(updater.sessionInProgress, "A waiting prompt must keep Sparkle's session open")

        // Step 2 (the root cause): v1.6.10 ships while the prompt waits, and Sparkle does not notice.
        server.setFeed(sparkleTestAppcast(version: "1.6.10"))
        let requestsWhileWaiting = server.requestCount
        updater.checkForUpdatesInBackground()
        updater.checkForUpdates()
        spinUntil(timeout: 1.5) { driver.found.count > 1 }
        expectEqual(server.requestCount, requestsWhileWaiting, "Sparkle must not re-read the feed while a prompt waits")
        expectEqual(driver.found.count, 1, "Sparkle must not present a second prompt while one waits")
        expect(driver.focusRequests >= 1, "A user check during a waiting prompt must only refocus it")

        // Step 3 (the fix): installing the stale prompt reads the feed first and dismisses it instead.
        let recorder = SupersedeRecorder()
        let revalidator = UpdatePromptRevalidator(
            probe: { completion in UpdateFeedProbe.fetchLatestVersion(feedURL: feedURL, completion: completion) },
            now: { recorder.now }
        )
        revalidator.onSuperseded = { _, latest, installRequested in
            recorder.latest = latest
            recorder.installRequested = installRequested
        }
        let dialogReply = revalidator.begin(version: stalePrompt.version, revalidateEvery: nil, sparkleReply: stalePrompt.reply)
        recorder.now = recorder.now.addingTimeInterval(5 * 86_400)
        dialogReply(.install)
        spinUntil(timeout: 10) { recorder.latest != nil }
        expectEqual(recorder.latest, "1.6.10", "Revalidator must see v1.6.10 on the live feed")
        expect(recorder.installRequested, "Supersede must remember the user chose to install")
        spinUntil(timeout: 10) { !updater.sessionInProgress }
        expect(!updater.sessionInProgress, "Sparkle must close the session after the stale prompt is dismissed")
        expect(driver.dismissInstallationCount >= 1, "Sparkle must ask the UI to dismiss the stale prompt")

        // Step 4: the fresh check offers v1.6.10 directly.
        updater.checkForUpdates()
        spinUntil(timeout: 10) { driver.found.count > 1 || driver.errors.count > 0 }
        expectEqual(driver.found.last?.version, "1.6.10", "Fresh check must offer v1.6.10 (errors: \(driver.errors))")
        expectEqual(driver.downloadsStarted, 0, "The stale v1.6.9 must never start downloading")

        driver.found.last?.reply(.dismiss)
        spinUntil(timeout: 5) { !updater.sessionInProgress }
    }

    @discardableResult
    private static func spinUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        return condition()
    }

    private static func makeSparkleTestHostBundle(at root: URL, bundleID: String, version: String, feedURL: URL) -> Bundle? {
        let contents = root.appendingPathComponent("SparkleE2EHost.app/Contents", isDirectory: true)
        guard let publicKey = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String else { return nil }
        let info: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleName": "SparkleE2EHost",
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": version,
            "CFBundleVersion": version,
            "LSMinimumSystemVersion": "14.0",
            "SUFeedURL": feedURL.absoluteString,
            "SUPublicEDKey": publicKey,
            "SUEnableAutomaticChecks": false
        ]
        do {
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: contents.appendingPathComponent("Info.plist"))
        } catch {
            return nil
        }
        return Bundle(url: contents.deletingLastPathComponent())
    }

    private static func sparkleTestAppcast(version: String) -> String {
        """
        <?xml version="1.0" standalone="yes"?>
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0"><channel><title>Toolbox</title>
        <item><title>\(version)</title>
          <sparkle:version>\(version)</sparkle:version>
          <sparkle:shortVersionString>\(version)</sparkle:shortVersionString>
          <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
          <description sparkle:format="markdown"><![CDATA[- self-test release \(version)]]></description>
          <enclosure url="http://127.0.0.1:9/Toolbox-\(version).zip" length="1" type="application/octet-stream" sparkle:edSignature="AAAA"/>
        </item></channel></rss>
        """
    }
}
