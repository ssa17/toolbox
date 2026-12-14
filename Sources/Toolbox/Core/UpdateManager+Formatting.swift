import Foundation

/// Display formatting for the update status shown in Settings and the menu bar.
extension UpdateManager {
    private static let shortTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    private static let fullDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    var formattedLastChecked: String {
        formattedLastChecked(relativeTo: Date())
    }

    func formattedLastChecked(relativeTo now: Date) -> String {
        guard let lastCheckedAt else { return "Never" }
        let timeStr = Self.shortTimeFormatter.string(from: lastCheckedAt)
        let elapsed = now.timeIntervalSince(lastCheckedAt)
        if elapsed >= -5 && elapsed < 60 {
            return "Just now (\(timeStr))"
        }
        let cal = Calendar.current
        if cal.isDate(lastCheckedAt, inSameDayAs: now) {
            return "Today at \(timeStr)"
        }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now),
           cal.isDate(lastCheckedAt, inSameDayAs: yesterday) {
            return "Yesterday at \(timeStr)"
        }
        return Self.fullDateFormatter.string(from: lastCheckedAt)
    }

    var formattedPendingSize: String? {
        guard pendingUpdateSizeBytes > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: pendingUpdateSizeBytes, countStyle: .file)
    }
}
