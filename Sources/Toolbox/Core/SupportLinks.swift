import AppKit
import Foundation
import SwiftUI

/// Centralized donation, sponsorship, and community URLs for Toolbox.
enum SupportLinks {
    static let githubSponsors = URL(string: "https://github.com/sponsors/ssa17")!
    static let koFi = URL(string: "https://ko-fi.com/ssa17")!
    static let githubRepo = URL(string: "https://github.com/ssa17/toolbox")!
    static let githubIssues = URL(string: "https://github.com/ssa17/toolbox/issues")!
    static let githubReleases = URL(string: "https://github.com/ssa17/toolbox/releases")!

    /// GitHub release page for a specific version tag (e.g. v1.6.1).
    static func githubReleaseNotesURL(version: String) -> URL {
        URL(string: "https://github.com/ssa17/toolbox/releases/tag/v\(version)") ?? githubReleases
    }

    @MainActor
    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    @MainActor
    static func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// Persists local, privacy-friendly Support page interactions (high-fives and honor-system supporter badge).
@MainActor
final class SupportState: ObservableObject {
    static let shared = SupportState()

    private static let highFiveKey = "toolbox.support.highFiveCount"
    private static let supporterKey = "toolbox.support.isSupporterUnlocked"

    @Published private(set) var highFiveCount: Int
    @Published private(set) var isSupporterUnlocked: Bool
    /// The thank-you dialog shown right after unlocking supporter perks.
    @Published var isThankYouPresented = false

    private let userDefaults: UserDefaults?
    private var appearanceObservation: NSKeyValueObservation?

    init(userDefaults: UserDefaults? = .standard) {
        self.userDefaults = userDefaults
        self.highFiveCount = max(0, userDefaults?.integer(forKey: Self.highFiveKey) ?? 0)
        self.isSupporterUnlocked = userDefaults?.bool(forKey: Self.supporterKey) ?? false
    }

    @discardableResult
    func sendHighFive() -> Int {
        highFiveCount += 1
        userDefaults?.set(highFiveCount, forKey: Self.highFiveKey)
        return highFiveCount
    }

    func toggleSupporterBadge() {
        isSupporterUnlocked.toggle()
        userDefaults?.set(isSupporterUnlocked, forKey: Self.supporterKey)
        if self === SupportState.shared {
            syncDockIconBadge()
        }
    }

    /// Observes macOS Light/Dark appearance changes so Supporters with
    /// "Match system appearance" enabled see their Dock icon update live.
    func startObservingSystemAppearance() {
        guard appearanceObservation == nil,
              !PermissionsManager.isRunningInDiagnosticMode else { return }
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self,
                      self.isSupporterUnlocked,
                      ConfigManager.shared.config.general.appIconFollowsAppearance else { return }
                self.syncDockIconBadge()
            }
        }
    }

    /// Updates the live Dock / App Switcher icon to match the user's chosen icon colorway
    /// (normal users get TOYO Red; Supporters get the metallic gold spanner inlay + curated colorways).
    func syncDockIconBadge() {
        guard !PermissionsManager.isRunningInDiagnosticMode,
              NSApp.activationPolicy() != .prohibited else { return }
        let general = ConfigManager.shared.config.general
        NSApp.applicationIconImage = ToolboxIconRenderer.cachedAppIcon(
            preset: general.appIconPreset,
            isSupporter: isSupporterUnlocked,
            inlayStyle: general.appIconInlayStyle,
            followsAppearance: general.appIconFollowsAppearance,
            applySupporterGating: true,
            pixelSize: 512
        )
    }

    static func makeSupporterDockIcon(
        from _: NSImage? = nil,
        preset: AppIconPreset = .toyoRed,
        inlayStyle: AppIconInlayStyle = .gold
    ) -> NSImage {
        ToolboxIconRenderer.renderAppIcon(
            preset: preset,
            isSupporter: true,
            inlayStyle: inlayStyle,
            applySupporterGating: true,
            pixelSize: 512
        )
    }

    /// Playful milestone copy shown after tapping High-Five.
    var highFiveStatusMessage: String? {
        guard highFiveCount > 0 else { return nil }
        switch highFiveCount {
        case 1:
            return "High-five caught! Zero telemetry, maximum good vibes."
        case 2...4:
            return "\(highFiveCount)× combo! Your Dock icons approve."
        case 5...9:
            return "\(highFiveCount)× combo! Official Toolbox hype squad."
        case 10...24:
            return "\(highFiveCount)× combo! Bugs fear your enthusiasm."
        default:
            return "\(highFiveCount)× combo! Legendary supporter energy."
        }
    }
}
