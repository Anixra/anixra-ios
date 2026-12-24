import Foundation
import Sentry

/// Configures Better Stack error & crash tracking via the official Sentry Cocoa SDK.
/// Strictly scrubs Anixart session tokens and signed media URLs before any event or
/// breadcrumb leaves the device.
enum ErrorTracking {
    private static let sensitiveQueryNames: Set<String> = [
        "token",
        "access_token",
        "media_upload_token",
        "secret",
        "sign",
        "signature",
        "hash",
        "password",
        "authorization",
        "cookie",
        "set-cookie",
    ]
    private static let sensitiveHeaderNames: Set<String> = [
        "authorization",
        "cookie",
        "set-cookie",
        "x-token",
        "proxy-authorization",
    ]

    nonisolated static func resolvedDSN(
        from raw: String? = Bundle.main.object(forInfoDictionaryKey: "AnixraSentryDSN") as? String
    ) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              !trimmed.hasPrefix("$(") else {
            return nil
        }
        return trimmed
    }

    static func start() {
        // Never send events from unit tests, Xcode previews, or local builds
        // compiled without an injected Better Stack DSN secret.
        let env = ProcessInfo.processInfo.environment
        guard env["XCTestConfigurationFilePath"] == nil,
              env["XCODE_RUNNING_FOR_PREVIEWS"] != "1",
              let dsn = resolvedDSN() else {
            return
        }

        SentrySDK.start { options in
            options.dsn = dsn
            options.sendDefaultPii = false
            options.tracesSampleRate = 0
            options.attachScreenshot = false
            options.attachViewHierarchy = false
            #if DEBUG
            options.environment = "debug"
            #else
            options.environment = "release"
            #endif

            if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
               let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String {
                options.releaseName = "app.anixra.ios@\(version)+\(build)"
            }

            options.beforeBreadcrumb = { breadcrumb in
                sanitize(breadcrumb)
                return breadcrumb
            }

            options.beforeSend = { event in
                sanitize(event)
                return event
            }
        }
    }

    static func capture(_ error: any Error, category: String, extra: [String: String] = [:]) {
        guard SentrySDK.isEnabled else { return }
        SentrySDK.capture(error: error) { scope in
            scope.setTag(value: category, key: "category")
            for (key, value) in extra {
                scope.setExtra(value: scrubSensitiveText(value), key: key)
            }
        }
    }

    static func addBreadcrumb(category: String, message: String, level: SentryLevel = .info) {
        guard SentrySDK.isEnabled else { return }
        let crumb = Breadcrumb(level: level, category: category)
        crumb.message = scrubSensitiveText(message)
        SentrySDK.addBreadcrumb(crumb)
    }

    // MARK: - Sanitization

    nonisolated static func scrubSensitiveURL(_ raw: String) -> String {
        guard var components = URLComponents(string: raw) else {
            return scrubSensitiveText(raw)
        }
        if components.user != nil { components.user = "REDACTED" }
        if components.password != nil { components.password = "REDACTED" }
        if let items = components.queryItems, !items.isEmpty {
            components.queryItems = items.map { item in
                if sensitiveQueryNames.contains(item.name.lowercased()) {
                    return URLQueryItem(name: item.name, value: "REDACTED")
                }
                return item
            }
        }
        return components.string ?? scrubSensitiveText(raw)
    }

    nonisolated static func scrubSensitiveText(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var result = text.replacingOccurrences(
            of: "(?i)(Bearer\\s+)([^\\s\"']+)",
            with: "$1REDACTED",
            options: .regularExpression
        )
        for name in sensitiveQueryNames {
            let pattern = "(?i)(\(name)=)([^&\\s\"']+)"
            result = result.replacingOccurrences(
                of: pattern,
                with: "$1REDACTED",
                options: .regularExpression
            )
        }
        return result
    }

    private static func sanitize(_ breadcrumb: Breadcrumb) {
        if let message = breadcrumb.message {
            breadcrumb.message = scrubSensitiveText(message)
        }
        if var data = breadcrumb.data {
            for (key, value) in data {
                if let str = value as? String {
                    data[key] = key.lowercased().contains("url")
                        ? scrubSensitiveURL(str)
                        : scrubSensitiveText(str)
                }
            }
            breadcrumb.data = data
        }
    }

    private static func sanitize(_ event: Event) {
        if let formatted = event.message?.formatted {
            event.message = SentryMessage(formatted: scrubSensitiveText(formatted))
        }
        if let exceptions = event.exceptions {
            for exception in exceptions {
                exception.value = scrubSensitiveText(exception.value)
            }
        }
        if let breadcrumbs = event.breadcrumbs {
            for crumb in breadcrumbs {
                sanitize(crumb)
            }
        }
        if let request = event.request {
            if let url = request.url {
                request.url = scrubSensitiveURL(url)
            }
            if let query = request.queryString {
                request.queryString = scrubSensitiveText(query)
            }
            if var headers = request.headers {
                for (key, value) in headers {
                    headers[key] = sensitiveHeaderNames.contains(key.lowercased())
                        ? "REDACTED"
                        : scrubSensitiveText(value)
                }
                request.headers = headers
            }
        }
        if var extra = event.extra {
            for (key, value) in extra {
                if let str = value as? String {
                    extra[key] = scrubSensitiveText(str)
                }
            }
            event.extra = extra
        }
    }
}
