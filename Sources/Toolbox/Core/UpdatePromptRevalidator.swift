import Foundation
import Sparkle

/// Keeps a waiting "update found" prompt pointed at the newest release.
///
/// While the prompt waits for an answer, Sparkle keeps its update session open and skips every
/// scheduled check. A prompt raised for v1.6.9 that sat unanswered while v1.6.10 shipped would
/// therefore install v1.6.9 once accepted, and only the relaunched app would find v1.6.10: two
/// updates instead of one. The revalidator re-reads the feed while the prompt waits (on a timer,
/// when the user checks again, and right before installing a prompt whose feed read has gone
/// stale). When the feed names a newer release it dismisses the stale prompt and reports it
/// through `onSuperseded`, so the caller can run a fresh check that offers the newest version.
///
/// Feed failures never block an install: if the feed cannot be read, the user's choice goes
/// through unchanged.
@MainActor
final class UpdatePromptRevalidator {
    typealias FeedProbe = @MainActor (_ completion: @escaping @MainActor @Sendable (String?) -> Void) -> Void

    struct Prompt: Equatable {
        let version: String
        let presentedAt: Date
        /// When the feed last confirmed `version` is still the newest release.
        var verifiedAt: Date
    }

    enum State: Equatable {
        case idle
        case awaitingChoice(Prompt)
        /// A feed read is in flight. `installAfter` is true once the user chose to install.
        case verifying(Prompt, installAfter: Bool)
    }

    /// A feed read younger than this is trusted as current. raw.githubusercontent.com serves the
    /// feed with `max-age=300`, so reading it more often cannot return anything newer.
    static let freshness: TimeInterval = 300

    /// Periodic revalidation never runs more often than this, whatever the check interval.
    static let minimumTimerInterval: TimeInterval = 300

    private(set) var state: State = .idle
    /// Called with (presented version, newer feed version, whether the user had chosen to install)
    /// right after the stale prompt is dismissed.
    var onSuperseded: ((_ presented: String, _ latest: String, _ installRequested: Bool) -> Void)?
    /// Called when the user's install has to wait for a feed read.
    var onVerifyingInstall: (() -> Void)?

    private let probe: FeedProbe
    private let now: () -> Date
    private var sparkleReply: ((SPUUserUpdateChoice) -> Void)?
    private var generation = 0
    private var timer: Timer?

    init(probe: @escaping FeedProbe, now: @escaping () -> Date = Date.init) {
        self.probe = probe
        self.now = now
    }

    var hasPendingPrompt: Bool { state != .idle }

    /// Starts tracking a prompt Sparkle just presented and returns the reply to hand to the dialog.
    /// Replies from earlier prompts stop working once a newer prompt begins.
    func begin(
        version: String,
        revalidateEvery interval: TimeInterval?,
        sparkleReply: @escaping (SPUUserUpdateChoice) -> Void
    ) -> (SPUUserUpdateChoice) -> Void {
        reset()
        let presentedAt = now()
        state = .awaitingChoice(Prompt(version: version, presentedAt: presentedAt, verifiedAt: presentedAt))
        self.sparkleReply = sparkleReply
        if let interval {
            startTimer(every: max(Self.minimumTimerInterval, interval))
        }
        let token = generation
        return { [weak self] choice in
            self?.userChose(choice, token: token)
        }
    }

    /// Re-reads the feed if the waiting prompt's last read is older than `freshness`.
    func revalidate() {
        guard case .awaitingChoice(let prompt) = state, needsVerification(prompt) else { return }
        state = .verifying(prompt, installAfter: false)
        runProbe()
    }

    /// Withdraws a choice that is waiting on a feed read (the user cancelled or closed the dialog):
    /// Sparkle gets `.dismiss` now and the late feed answer is ignored.
    func cancelVerification() {
        guard case .verifying = state else { return }
        finish(with: .dismiss)
    }

    /// Forgets the waiting prompt without replying (Sparkle ended the session itself).
    func reset() {
        generation += 1
        stopTimer()
        sparkleReply = nil
        state = .idle
    }

    private func needsVerification(_ prompt: Prompt) -> Bool {
        now().timeIntervalSince(prompt.verifiedAt) >= Self.freshness
    }

    private func userChose(_ choice: SPUUserUpdateChoice, token: Int) {
        guard token == generation else { return }
        switch state {
        case .idle:
            return
        case .awaitingChoice(let prompt):
            guard choice == .install, needsVerification(prompt) else {
                finish(with: choice)
                return
            }
            state = .verifying(prompt, installAfter: true)
            onVerifyingInstall?()
            runProbe()
        case .verifying(let prompt, _):
            guard choice == .install else {
                finish(with: choice)
                return
            }
            state = .verifying(prompt, installAfter: true)
            onVerifyingInstall?()
        }
    }

    private func runProbe() {
        let token = generation
        probe { [weak self] latest in
            self?.probeFinished(latest: latest, token: token)
        }
    }

    private func probeFinished(latest: String?, token: Int) {
        guard token == generation, case .verifying(var prompt, let installAfter) = state else { return }
        if let latest, UpdateManager.isNewerVersion(latest, than: prompt.version) {
            finish(with: .dismiss)
            onSuperseded?(prompt.version, latest, installAfter)
            return
        }
        if latest != nil {
            prompt.verifiedAt = now()
        }
        if installAfter {
            finish(with: .install)
        } else {
            state = .awaitingChoice(prompt)
        }
    }

    private func finish(with choice: SPUUserUpdateChoice) {
        let reply = sparkleReply
        reset()
        reply?(choice)
    }

    private func startTimer(every interval: TimeInterval) {
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.revalidate()
            }
        }
        timer.tolerance = min(60, interval * 0.1)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}

extension UpdatePromptRevalidator {
    /// The user's "update" answer, carried over when their prompt was replaced by a newer release,
    /// so the replacement installs without asking a second time.
    struct PreapprovedInstall: Equatable {
        let version: String
        let expiresAt: Date

        /// The replacement prompt comes from a check started right after the supersede; anything
        /// later is an unrelated prompt and must ask again.
        static let lifetime: TimeInterval = 120
    }

    /// True when `available` may install without asking: the approval is still current and
    /// `available` is at least the version the user agreed to.
    nonisolated static func isPreapproved(_ available: String, by approval: PreapprovedInstall?, now: Date) -> Bool {
        guard let approval, now < approval.expiresAt else { return false }
        return !UpdateManager.isNewerVersion(approval.version, than: available)
    }
}
