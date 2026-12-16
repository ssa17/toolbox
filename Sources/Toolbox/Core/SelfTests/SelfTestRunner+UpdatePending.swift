import Foundation

extension SelfTestRunner {
    /// The pending-update banner must survive a quit and relaunch only while the saved version
    /// is still strictly newer than what is running, so a completed install never advertises
    /// itself again and a newer release never gets masked by a stale saved one.
    static func testUpdatePendingRestoreGuard() {
        let suiteName = "toolbox.selftest.updatepending"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.removeObject(forKey: UpdateManager.pendingUpdateDefaultsKey)

        expectEqual(
            UpdateManager.restorablePendingUpdateVersion(current: "1.6.12", defaults: defaults),
            nil,
            "Nothing saved means nothing restored"
        )

        UpdateManager.persistPendingUpdateVersion("1.6.13", defaults: defaults)
        expectEqual(
            UpdateManager.restorablePendingUpdateVersion(current: "1.6.12", defaults: defaults),
            "1.6.13",
            "A strictly newer saved update restores across relaunch"
        )
        expectEqual(
            UpdateManager.restorablePendingUpdateVersion(current: "1.6.13", defaults: defaults),
            nil,
            "After installing the saved version it must not advertise an update"
        )
        expectEqual(
            UpdateManager.restorablePendingUpdateVersion(current: "1.7.0", defaults: defaults),
            nil,
            "A saved version older than the running build must not advertise"
        )

        UpdateManager.persistPendingUpdateVersion(nil, defaults: defaults)
        expectEqual(
            UpdateManager.restorablePendingUpdateVersion(current: "1.6.12", defaults: defaults),
            nil,
            "Clearing the saved update removes it"
        )
        expect(
            defaults.string(forKey: UpdateManager.pendingUpdateDefaultsKey) == nil,
            "Clearing must remove the stored key, not write an empty string"
        )
    }
}