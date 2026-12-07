import Foundation
import Network
import Nuke
import Observation
import SwiftUI
import WebKit

// MARK: - Appearance & Behavior Preferences

enum PowerSavingMode: String, CaseIterable, Identifiable, Sendable {
    case automatic
    case enabled
    case disabled

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "Авто (режим iOS)"
        case .enabled: "Включена"
        case .disabled: "Выключена"
        }
    }

    var description: String {
        switch self {
        case .automatic: "Активируется автоматически при включении «Режима энергосбережения» iOS."
        case .enabled: "Отключает автопроигрывание видео-баннеров и декоративные эффекты."
        case .disabled: "Полные анимации и видео-баннеры независимо от режима энергосбережения."
        }
    }
}

enum ReleaseDisplayStyle: String, CaseIterable, Identifiable, Sendable {
    case cards
    case list

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cards: "Карточки"
        case .list: "Список"
        }
    }
}

enum BookmarksDefaultTab: String, CaseIterable, Identifiable, Sendable {
    case lists
    case history
    case collections

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lists: "Списки"
        case .history: "История"
        case .collections: "Коллекции"
        }
    }
}

enum WatchedTimeFormat: String, CaseIterable, Identifiable, Sendable {
    case daysAndHours
    case hoursOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .daysAndHours: "Дни и часы"
        case .hoursOnly: "Только часы"
        }
    }

    /// Formats watched minutes cleanly according to user preference.
    func format(minutes: Int) -> String {
        let totalHours = max(0, minutes) / 60
        switch self {
        case .hoursOnly:
            return "\(totalHours) ч"
        case .daysAndHours:
            let days = totalHours / 24
            let remHours = totalHours % 24
            if days > 0 {
                return remHours > 0 ? "\(days) д \(remHours) ч" : "\(days) д"
            }
            return "\(totalHours) ч"
        }
    }
}

enum ImageCacheLimitMB: Int, CaseIterable, Identifiable, Sendable {
    case mb128 = 128
    case mb512 = 512
    case gb1 = 1024
    case gb5 = 5120

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .mb128: "128 МБ"
        case .mb512: "512 МБ"
        case .gb1: "1 ГБ"
        case .gb5: "5 ГБ"
        }
    }

    var bytes: Int { rawValue * 1024 * 1024 }
}

enum PlayerEngineMode: String, CaseIterable, Identifiable, Sendable {
    case anixra
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .anixra: "Встроенный Anixra"
        case .system: "Системный (iOS)"
        }
    }

    var subtitle: String {
        switch self {
        case .anixra:
            "Собственный плеер с переключением серий, озвучек, источников и пропуском заставки."
        case .system:
            "Нативный полноэкранный AVPlayerViewController. Перед запуском открывается выбор озвучки, источника и серии."
        }
    }
}

// MARK: - Network Proxy Settings

enum NetworkProxyType: String, CaseIterable, Identifiable, Sendable, Codable {
    case none
    case http
    case socks5

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: "Выключен"
        case .http: "HTTP / HTTPS"
        case .socks5: "SOCKS5"
        }
    }
}

struct NetworkProxySettings: Codable, Equatable, Sendable {
    var type: NetworkProxyType = .none
    var host: String = ""
    var port: Int = 8080
    var username: String = ""

    var trimmedHost: String {
        host.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isEnabled: Bool {
        type != .none && !trimmedHost.isEmpty && (1...65535).contains(port)
    }

    /// Builds a `URLSessionConfiguration` using Apple's modern `ProxyConfiguration` API.
    func makeURLSessionConfiguration(password: String?) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = false
        guard isEnabled, let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            return config
        }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(trimmedHost), port: nwPort)
        var proxyConfig: ProxyConfiguration
        switch type {
        case .none:
            return config
        case .http:
            proxyConfig = ProxyConfiguration(httpCONNECTProxy: endpoint)
        case .socks5:
            proxyConfig = ProxyConfiguration(socksv5Proxy: endpoint)
        }
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanUser.isEmpty {
            proxyConfig.applyCredential(username: cleanUser, password: password ?? "")
        }
        config.proxyConfigurations = [proxyConfig]
        return config
    }
}

// MARK: - GitHub Release Update Checker

struct AppUpdateCheckResult: Sendable, Equatable {
    let latestVersion: String
    let releaseURL: URL
    let publishedAt: String
    let isUpdateAvailable: Bool
}

enum AppUpdateChecker {
    private struct GitHubRelease: Decodable {
        let tagName: String
        let htmlUrl: String
        let publishedAt: String?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlUrl = "html_url"
            case publishedAt = "published_at"
        }
    }

    static func checkLatest(currentVersion: String) async throws -> AppUpdateCheckResult {
        guard let url = URL(string: "https://api.github.com/repos/Anixra/anixra-ios/releases/latest") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Anixra-iOS", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoded = try JSONDecoder().decode(GitHubRelease.self, from: data)
        let latest = decoded.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        let current = currentVersion.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        let targetURL = URL(string: decoded.htmlUrl) ?? URL(string: "https://anixra.github.io/anixra-ios/")!
        return AppUpdateCheckResult(
            latestVersion: latest,
            releaseURL: targetURL,
            publishedAt: decoded.publishedAt ?? "",
            isUpdateAvailable: isNewer(latest: latest, current: current)
        )
    }

    static func isNewer(latest: String, current: String) -> Bool {
        let lParts = latest.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let cParts = current.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard !lParts.isEmpty else { return false }
        let count = max(lParts.count, cParts.count)
        for idx in 0..<count {
            let l = idx < lParts.count ? lParts[idx] : 0
            let c = idx < cParts.count ? cParts[idx] : 0
            if l != c { return l > c }
        }
        return false
    }
}

// MARK: - Unified AppSettingsStore

@Observable
@MainActor
final class AppSettingsStore {
    private(set) var hapticsEnabled: Bool
    private(set) var powerSavingMode: PowerSavingMode
    private(set) var isSystemLowPowerMode: Bool
    private(set) var releaseDisplayStyle: ReleaseDisplayStyle
    private(set) var bookmarksDefaultTab: BookmarksDefaultTab
    private(set) var showContinueWatchingOnHome: Bool
    private(set) var watchedTimeFormat: WatchedTimeFormat
    private(set) var imageCacheLimit: ImageCacheLimitMB
    private(set) var proxy: NetworkProxySettings

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var powerObserver: NSObjectProtocol?

    private enum Key {
        static let haptics = "settings.haptics.v1"
        static let powerSaving = "settings.powerSaving.v1"
        static let displayStyle = "settings.releaseDisplayStyle.v1"
        static let bookmarksDefaultTab = "settings.bookmarksDefaultTab.v1"
        static let showContinueWatching = "settings.showContinueWatching.v1"
        static let watchedTimeFormat = "settings.watchedTimeFormat.v1"
        static let imageCacheLimitMB = "settings.imageCacheLimitMB.v1"
        static let proxy = "settings.networkProxy.v1"
    }

    /// True whenever animations and heavy background media should be reduced.
    var isPowerSavingActive: Bool {
        switch powerSavingMode {
        case .enabled: true
        case .disabled: false
        case .automatic: isSystemLowPowerMode
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let haptics = defaults.object(forKey: Key.haptics) as? Bool ?? true
        self.hapticsEnabled = haptics
        AnixraHaptics.isEnabled = haptics

        self.powerSavingMode = PowerSavingMode(rawValue: defaults.string(forKey: Key.powerSaving) ?? "") ?? .automatic
        self.isSystemLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        self.releaseDisplayStyle = ReleaseDisplayStyle(rawValue: defaults.string(forKey: Key.displayStyle) ?? "") ?? .cards
        self.bookmarksDefaultTab = BookmarksDefaultTab(rawValue: defaults.string(forKey: Key.bookmarksDefaultTab) ?? "") ?? .lists
        self.showContinueWatchingOnHome = defaults.object(forKey: Key.showContinueWatching) as? Bool ?? true
        self.watchedTimeFormat = WatchedTimeFormat(rawValue: defaults.string(forKey: Key.watchedTimeFormat) ?? "") ?? .daysAndHours
        self.imageCacheLimit = ImageCacheLimitMB(rawValue: defaults.integer(forKey: Key.imageCacheLimitMB)) ?? .mb512

        if let data = defaults.data(forKey: Key.proxy),
           let decoded = try? JSONDecoder().decode(NetworkProxySettings.self, from: data) {
            self.proxy = decoded
        } else {
            self.proxy = NetworkProxySettings()
        }

        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            Task { @MainActor [weak self] in
                self?.isSystemLowPowerMode = lowPower
            }
        }
    }

    deinit {
        if let powerObserver {
            NotificationCenter.default.removeObserver(powerObserver)
        }
    }

    func setHapticsEnabled(_ value: Bool) {
        hapticsEnabled = value
        AnixraHaptics.isEnabled = value
        defaults.set(value, forKey: Key.haptics)
    }

    func setPowerSavingMode(_ value: PowerSavingMode) {
        powerSavingMode = value
        defaults.set(value.rawValue, forKey: Key.powerSaving)
    }

    func setReleaseDisplayStyle(_ value: ReleaseDisplayStyle) {
        releaseDisplayStyle = value
        defaults.set(value.rawValue, forKey: Key.displayStyle)
    }

    func setBookmarksDefaultTab(_ value: BookmarksDefaultTab) {
        bookmarksDefaultTab = value
        defaults.set(value.rawValue, forKey: Key.bookmarksDefaultTab)
    }

    func setShowContinueWatchingOnHome(_ value: Bool) {
        showContinueWatchingOnHome = value
        defaults.set(value, forKey: Key.showContinueWatching)
    }

    func setWatchedTimeFormat(_ value: WatchedTimeFormat) {
        watchedTimeFormat = value
        defaults.set(value.rawValue, forKey: Key.watchedTimeFormat)
    }

    func setImageCacheLimit(_ value: ImageCacheLimitMB) {
        imageCacheLimit = value
        defaults.set(value.rawValue, forKey: Key.imageCacheLimitMB)
        applyImageCacheLimit()
    }

    func setProxy(_ value: NetworkProxySettings, password: String?) {
        proxy = value
        if let encoded = try? JSONEncoder().encode(value) {
            defaults.set(encoded, forKey: Key.proxy)
        }
        if let password, !password.isEmpty {
            KeychainTokenStore.saveProxyPassword(password)
        } else if value.type == .none || value.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            KeychainTokenStore.removeProxyPassword()
        }
        applyImagePipelineConfiguration(password: password ?? KeychainTokenStore.readProxyPassword())
    }

    func applyImageCacheLimit() {
        if let dataCache = ImagePipeline.shared.configuration.dataCache as? DataCache {
            dataCache.sizeLimit = imageCacheLimit.bytes
        }
    }

    func applyImagePipelineConfiguration(password: String? = nil) {
        let sessionConfig = proxy.makeURLSessionConfiguration(password: password ?? KeychainTokenStore.readProxyPassword())
        let dataLoader = DataLoader(configuration: sessionConfig)
        var config = ImagePipeline.Configuration.withDataCache(
            name: "app.anixra.ios.nuke",
            sizeLimit: imageCacheLimit.bytes
        )
        config.dataLoader = dataLoader
        ImagePipeline.shared = ImagePipeline(configuration: config)
    }

    static func currentDiskCacheBytes() -> Int64 {
        if let dataCache = ImagePipeline.shared.configuration.dataCache as? DataCache {
            return Int64(dataCache.totalSize)
        }
        return 0
    }

    static func clearImageCache() {
        ImagePipeline.shared.cache.removeAll()
        if let dataCache = ImagePipeline.shared.configuration.dataCache as? DataCache {
            dataCache.removeAll()
        }
    }

    static func clearWebCaches() async {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await store.removeData(ofTypes: types, modifiedSince: .distantPast)
    }
}
