import Foundation

enum AnixartLinkAction: Equatable, Sendable {
    case route(AppRoute)
    case tab(AppTab)
    case hashtag(String)
    case catalogFilter
    case achievementClaim(String)
    case qrAuth(String)
    case external(URL)
    case ignore
}

/// Parses internal `anixra://`, official `anixart://` and Anixart web URLs
/// (`anixart.tv`, `anixart-app.com`, `anixart.app`, `anixartapp.com`,
/// `anixsekai.com` and their `mirror.*` / `beta.*` subdomains) into native
/// in-app destinations, while flagging third-party web URLs for confirmation.
enum AnixartLinkRouter {
    static let officialRootDomains: [String] = [
        "anixart.tv",
        "anixart.app",
        "anixartapp.com",
        "anixart-app.com",
        "anixsekai.com",
    ]

    static func isAnixartHost(_ host: String?) -> Bool {
        guard let lower = host?.lowercased(), !lower.isEmpty else { return false }
        return officialRootDomains.contains { domain in
            lower == domain || lower.hasSuffix("." + domain)
        }
    }

    static func isAllowedQrTarget(_ url: URL) -> Bool {
        switch resolve(url) {
        case .external, .ignore:
            return false
        default:
            return true
        }
    }

    static func resolve(_ url: URL) -> AnixartLinkAction {
        guard let scheme = url.scheme?.lowercased() else { return .ignore }

        if scheme == "intent" {
            if let unwrapped = unwrapAndroidIntentURL(url) {
                return resolve(unwrapped)
            }
            return .ignore
        }
        if scheme == "anixra" {
            return resolveAppScheme(url)
        }
        if scheme == "anixart" {
            return resolveOfficialScheme(url)
        }
        if scheme == "http" || scheme == "https" {
            if isAnixartHost(url.host) {
                if let internalAction = resolveAnixartWebURL(url) {
                    return internalAction
                }
            }
            return .external(url)
        }
        return .ignore
    }

    private static func resolveAppScheme(_ url: URL) -> AnixartLinkAction {
        let host = url.host?.lowercased() ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }

        switch host {
        case "tab":
            if let name = parts.first, let tab = AppTab(rawValue: name) {
                return .tab(tab)
            }
            return .ignore
        case "hashtag":
            if let raw = parts.first?.removingPercentEncoding {
                let cleaned = raw.trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespacesAndNewlines))
                if !cleaned.isEmpty {
                    return .hashtag(cleaned)
                }
            }
            return .ignore
        case "filter":
            return .catalogFilter
        case "achievement":
            return .achievementClaim(extractAchievementCode(from: url))
        case "sign-in", "qr":
            if (host == "qr" || parts.first?.lowercased() == "qr"),
               let key = extractQrAuthKey(from: url) {
                return .qrAuth(key)
            }
            return .ignore
        case "profile", "profiles":
            if let route = matchEntity(kind: host, pathParts: parts, url: url) {
                return .route(route)
            }
            return .route(.profile(nil))
        case "badges":
            return .route(.profile(nil))
        case "schedule":
            return .route(.schedule)
        case "notifications":
            return .route(.notifications)
        default:
            if let route = matchEntity(kind: host, pathParts: parts, url: url) {
                return .route(route)
            }
            return .ignore
        }
    }

    private static func resolveOfficialScheme(_ url: URL) -> AnixartLinkAction {
        let host = url.host?.lowercased() ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }
        if host == "filter" {
            return .catalogFilter
        }
        if host == "achievement" {
            return .achievementClaim(extractAchievementCode(from: url))
        }
        if (host == "qr" || (host == "sign-in" && parts.first?.lowercased() == "qr")),
           let key = extractQrAuthKey(from: url) {
            return .qrAuth(key)
        }
        if host == "profile" || host == "profiles" {
            if let route = matchEntity(kind: host, pathParts: parts, url: url) {
                return .route(route)
            }
            return .route(.profile(nil))
        }
        if host == "badges" {
            return .route(.profile(nil))
        }
        if let route = matchEntity(kind: host, pathParts: parts, url: url) {
            return .route(route)
        }
        return .ignore
    }

    private static func resolveAnixartWebURL(_ url: URL) -> AnixartLinkAction? {
        let parts = url.pathComponents.filter { $0 != "/" }
        guard let first = parts.first?.lowercased() else { return nil }
        if first == "filter" {
            return .catalogFilter
        }
        if first == "achievement" {
            return .achievementClaim(extractAchievementCode(from: url))
        }
        if (first == "qr" || (first == "sign-in" && parts.count >= 2 && parts[1].lowercased() == "qr")),
           let key = extractQrAuthKey(from: url) {
            return .qrAuth(key)
        }
        let rest = Array(parts.dropFirst())
        if let route = matchEntity(kind: first, pathParts: rest, url: url) {
            return .route(route)
        }
        return nil
    }

    private static func matchEntity(kind: String, pathParts: [String], url: URL) -> AppRoute? {
        let id = extractPositiveInt(from: pathParts.first) ?? extractQueryID(from: url)
        guard let id else { return nil }
        switch kind {
        case "release", "releases":
            return .release(id)
        case "collection", "collections":
            return .collection(id)
        case "profile", "profiles":
            return .profile(id)
        case "channel", "channels":
            return .channel(id)
        case "article", "articles":
            return .article(id)
        default:
            return nil
        }
    }

    private static func extractQrAuthKey(from url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let value = components.queryItems?.first(where: { $0.name.lowercased() == "key" })?.value else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func extractPositiveInt(from segment: String?) -> Int? {
        guard let segment, !segment.isEmpty else { return nil }
        // Handles `/release/20927` as well as `/release/20927-slug` if shared.
        let prefixDigits = String(segment.prefix(while: \.isNumber))
        guard let value = Int(prefixDigits), value > 0 else { return nil }
        return value
    }

    /// Converts Android Chrome `intent://...#Intent;scheme=anixart;...;end` URIs
    /// emitted by Anixart web pages (such as Year Recap 2026) into native URLs.
    static func unwrapAndroidIntentURL(_ url: URL) -> URL? {
        let raw = url.absoluteString
        guard raw.lowercased().hasPrefix("intent://") else { return nil }
        let parts = raw.components(separatedBy: "#Intent;")
        guard parts.count >= 2 else { return nil }

        let body = String(parts[0].dropFirst("intent://".count))
        var targetScheme: String?
        var fallbackURL: URL?

        for directive in parts[1].components(separatedBy: ";") {
            let trimmed = directive.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == "end" { continue }
            if trimmed.lowercased().hasPrefix("scheme=") {
                targetScheme = String(trimmed.dropFirst("scheme=".count)).lowercased()
            } else if trimmed.hasPrefix("S.browser_fallback_url=") {
                let encoded = String(trimmed.dropFirst("S.browser_fallback_url=".count))
                let decoded = encoded.removingPercentEncoding ?? encoded
                fallbackURL = URL(string: decoded)
            }
        }

        if let targetScheme, (targetScheme == "anixart" || targetScheme == "anixra"),
           let direct = URL(string: "\(targetScheme)://\(body)") {
            return direct
        }
        return fallbackURL
    }

    private static func extractQueryID(from url: URL) -> Int? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            return nil
        }
        guard let raw = items.first(where: { $0.name.lowercased() == "id" })?.value,
              let value = Int(raw),
              value > 0 else {
            return nil
        }
        return value
    }

    private static func extractAchievementCode(from url: URL) -> String {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let raw = items.first(where: { $0.name.lowercased() == "code" })?.value else {
            return ""
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
