import AppKit
import CoreGraphics

/// Thin wrapper over the CoreGraphics Screen Recording TCC APIs (macOS 10.15+).
/// `/usr/sbin/screencapture` is the Apple-signed capture binary; macOS attributes its
/// Screen Recording permission to the responsible app (Toolbox) and prompts cleanly,
/// so no custom `CGWindowListCreateImage` capture loop is needed.
@MainActor
enum ScreenCapturePermission {
    /// Holds the most recent uncached `--check-screen-recording` child probe result once available.
    /// `TCC.framework` caches the first `TCCAccessPreflight("kTCCServiceScreenCapture")` call per
    /// process lifetime in its internal dictionary, and `SkyLight` caches via `std::call_once`, so
    /// a fresh `Toolbox --check-screen-recording` subprocess is used to detect live grants/revocations.
    private static var liveProbedValue: Bool? = nil
    private static var isProbeInFlight: Bool = false

    static var isGranted: Bool {
        if let liveProbedValue {
            return liveProbedValue
        }
        if #available(macOS 10.15, *) {
            return CGPreflightScreenCaptureAccess()
        }
        return true
    }

    /// `isGranted` with the preflight already read (off the main thread by the permission poll).
    static func resolvedGrant(preflight: Bool) -> Bool {
        if let liveProbedValue {
            return liveProbedValue
        }
        return preflight
    }

    static func probeUncachedAsync(completion: @escaping @MainActor (Bool) -> Void) {
        guard !PermissionsManager.isRunningInDiagnosticMode,
              let executableURL = Bundle.main.executableURL else {
            let current = isGranted
            completion(current)
            return
        }
        guard !isProbeInFlight else { return }
        isProbeInFlight = true
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = executableURL
            proc.arguments = ["--check-screen-recording"]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            let granted: Bool
            do {
                try proc.run()
                proc.waitUntilExit()
                granted = (proc.terminationStatus == 0)
            } catch {
                granted = false
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    isProbeInFlight = false
                    liveProbedValue = granted
                    completion(granted)
                }
            }
        }
    }

    /// Triggers the system "Toolbox would like to record this computer's screen" prompt.
    @discardableResult
    static func requestAccess() -> Bool {
        if #available(macOS 10.15, *) {
            return CGRequestScreenCaptureAccess()
        }
        return true
    }

    static func openSystemSettings() {
        PermissionsManager.openSystemSettings(
            primaryURL: PermissionsManager.screenRecordingSettingsURL,
            fallbackURL: PermissionsManager.legacyScreenRecordingSettingsURL
        )
    }
}
