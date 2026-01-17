import Foundation

/// Utility functions for formatting output in the CLI.
enum Formatting {

    // MARK: - Byte Formatting

    /// Formats a byte count into a human-readable string.
    ///
    /// Examples:
    /// - `formatBytes(1024)` returns "1.0 KB"
    /// - `formatBytes(1_500_000_000)` returns "1.4 GB"
    /// - `formatBytes(0)` returns "0 B"
    ///
    /// - Parameter bytes: The number of bytes.
    /// - Returns: A formatted string like "4.2 GB".
    static func formatBytes(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 B" }

        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        let base: Double = 1024

        let exponent = min(Int(log(Double(bytes)) / log(base)), units.count - 1)
        let value = Double(bytes) / pow(base, Double(exponent))

        if exponent == 0 {
            return "\(bytes) B"
        } else if value >= 100 {
            return String(format: "%.0f %@", value, units[exponent])
        } else if value >= 10 {
            return String(format: "%.1f %@", value, units[exponent])
        } else {
            return String(format: "%.2f %@", value, units[exponent])
        }
    }

    // MARK: - Duration Formatting

    /// Formats a time interval into a human-readable duration string.
    ///
    /// Examples:
    /// - `formatDuration(65)` returns "1m 5s"
    /// - `formatDuration(3661)` returns "1h 1m 1s"
    /// - `formatDuration(45)` returns "45s"
    ///
    /// - Parameter seconds: The duration in seconds.
    /// - Returns: A formatted string like "4m 12s".
    static func formatDuration(_ seconds: TimeInterval) -> String {
        let totalSeconds = Int(seconds.rounded())

        guard totalSeconds > 0 else { return "0s" }

        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60

        var parts: [String] = []

        if hours > 0 {
            parts.append("\(hours)h")
        }
        if minutes > 0 {
            parts.append("\(minutes)m")
        }
        if secs > 0 || parts.isEmpty {
            parts.append("\(secs)s")
        }

        return parts.joined(separator: " ")
    }

    // MARK: - Number Formatting

    /// Formats a number with thousands separators.
    ///
    /// Examples:
    /// - `formatNumber(45231)` returns "45,231"
    /// - `formatNumber(1000000)` returns "1,000,000"
    /// - `formatNumber(42)` returns "42"
    ///
    /// - Parameter n: The number to format.
    /// - Returns: A formatted string like "45,231".
    static func formatNumber(_ n: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// Formats an Int64 number with thousands separators.
    ///
    /// - Parameter n: The number to format.
    /// - Returns: A formatted string like "45,231".
    static func formatNumber(_ n: Int64) -> String {
        formatNumber(Int(n))
    }

    // MARK: - Percentage Formatting

    /// Formats a decimal as a percentage string.
    ///
    /// Examples:
    /// - `formatPercent(0.42)` returns "42%"
    /// - `formatPercent(0.427)` returns "43%"
    ///
    /// - Parameter value: A value between 0 and 1.
    /// - Returns: A formatted string like "42%".
    static func formatPercent(_ value: Double) -> String {
        let percent = Int((value * 100).rounded())
        return "\(percent)%"
    }

    // MARK: - Date Formatting

    /// Formats a date for display in the CLI.
    ///
    /// - Parameter date: The date to format.
    /// - Returns: A formatted date string.
    static func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    /// Formats a relative time description (e.g., "2 hours ago").
    ///
    /// - Parameter date: The date to describe relative to now.
    /// - Returns: A relative time string.
    static func formatRelativeDate(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
