import Foundation

/// One failed API call, as far as diagnostics are allowed to know it: the
/// stable endpoint path, the mirror host and a short reason. Query items,
/// headers and bodies can carry the account token, so they are never stored
/// here.
struct APIFailureRecord: Sendable, Equatable, Identifiable {
    let id: UUID
    let date: Date
    let path: String
    let host: String
    let reason: String

    init(
        id: UUID = UUID(),
        date: Date = Date(),
        path: String,
        host: String,
        reason: String
    ) {
        self.id = id
        self.date = date
        self.path = path
        self.host = host
        self.reason = reason
    }
}

/// The plain-text report the user can copy and send to support. Values are
/// injected, so the text can be tested without a running app or a live
/// network.
struct DiagnosticsReport {
    var appVersion: String
    var build: String
    var apiVersionCode: Int
    var mirrorHost: String
    var mirrorCount: Int
    var account: String
    var failures: [APIFailureRecord]
    var storageSummary: String? = nil

    func text() -> String {
        var lines = [
            "Anixra \(appVersion) (\(build))",
            "API: Anixart 11 BETA 3 (\(apiVersionCode))",
            "Зеркало: \(mirrorHost) (из \(mirrorCount))",
            "Режим: \(account)",
        ]
        if let storageSummary, !storageSummary.isEmpty {
            lines.append("Хранилище: \(storageSummary)")
        }
        lines.append("Ошибок за запуск: \(failures.count)")
        if failures.isEmpty {
            lines.append("Ошибок не было")
        } else {
            for failure in failures.suffix(10) {
                lines.append(
                    "\(Self.timestamp(failure.date)) · \(failure.path) · \(failure.host) · \(failure.reason)"
                )
            }
        }
        lines.append("Query-параметры, токены и заголовки в отчёт не записываются.")
        return Self.redacted(lines.joined(separator: "\n"))
    }

    /// Defence in depth: even if a caller passes something token-like, the
    /// report must never carry a value that looks like a credential.
    static func redacted(_ text: String) -> String {
        let pattern = "(?i)\\b(token|access_token|refresh_token|password|authorization)=([^&\\s]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(
            in: text,
            range: range,
            withTemplate: "$1=***"
        )
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }
}
