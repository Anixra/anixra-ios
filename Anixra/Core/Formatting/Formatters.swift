import Foundation

/// Shared formatting helpers so views never allocate `DateFormatter` or
/// `RelativeDateTimeFormatter` inside `body`.
enum AnixraFormatters {
    @MainActor
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.unitsStyle = .short
        return formatter
    }()

    @MainActor
    private static let mediumDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateStyle = .medium
        return formatter
    }()

    @MainActor
    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    /// Formats a playback duration in seconds as `H:MM:SS` or `M:SS`.
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    @MainActor
    static func relativeDate(unixSeconds: Int) -> String {
        guard unixSeconds > 0 else { return "" }
        return relativeDate(Date(timeIntervalSince1970: TimeInterval(unixSeconds)))
    }

    @MainActor
    static func relativeDate(_ date: Date) -> String {
        relativeFormatter.localizedString(for: date, relativeTo: .now)
    }

    @MainActor
    static func mediumDate(_ date: Date) -> String {
        mediumDateFormatter.string(from: date)
    }

    @MainActor
    static func dateTime(unixSeconds: Int) -> String {
        guard unixSeconds > 0 else { return "—" }
        return dateTimeFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(unixSeconds)))
    }
}
