import Foundation
import Network
import Nuke
import Observation
import SwiftUI
import UIKit
import WebKit

// MARK: - Appearance & Behavior Preferences

enum FestiveDecorMode: String, CaseIterable, Identifiable, Sendable {
    case automatic
    case enabled
    case disabled

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "Авто (1 дек – 15 янв)"
        case .enabled: "Включено"
        case .disabled: "Выключено"
        }
    }

    var shortTitle: String {
        switch self {
        case .automatic: "Авто"
        case .enabled: "Вкл"
        case .disabled: "Выкл"
        }
    }

    func isActive(on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        switch self {
        case .enabled:
            return true
        case .disabled:
            return false
        case .automatic:
            let components = calendar.dateComponents([.month, .day], from: date)
            guard let month = components.month, let day = components.day else { return false }
            return month == 12 || (month == 1 && day <= 15)
        }
    }
}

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

    var shortTitle: String {
        switch self {
        case .anixra: "Anixra"
        case .system: "Системный"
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

    static func checkLatest(
        currentVersion: String,
        session: URLSession = ProxySessionProvider.shared.session
    ) async throws -> AppUpdateCheckResult {
        guard let url = URL(string: "https://api.github.com/repos/Anixra/anixra-ios/releases/latest") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Anixra-iOS", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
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

// MARK: - App Icon Options (Никсея Mascot Collection)

enum AppIconOption: String, CaseIterable, Identifiable, Sendable {
    enum Category: String, CaseIterable, Identifiable, Sendable {
        case palette
        case extended
        case thematic

        var id: String { rawValue }

        var title: String {
            switch self {
            case .palette: "Палитра Никсеи"
            case .extended: "Расширенные (эксперимент)"
            case .thematic: "Тематические"
            }
        }
    }

    case nixea
    case aurora
    case oceanis
    case lunaria
    case nova
    case sakura
    case rose
    case solaria
    case noir
    case sakura2
    case rose2
    case crystalia
    case pumpkelia

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nixea: "Никсея"
        case .aurora: "Аврора"
        case .oceanis: "Океанис"
        case .lunaria: "Лунария"
        case .nova: "Нова"
        case .sakura: "Сакура"
        case .rose: "Розэ"
        case .solaria: "Солария"
        case .noir: "Нуар"
        case .sakura2: "Сакура 2"
        case .rose2: "Розэ 2"
        case .crystalia: "Кристалия"
        case .pumpkelia: "Пампкелия"
        }
    }

    /// `nil` selects the primary `AppIcon` (`Никсея`).
    var alternateIconName: String? {
        switch self {
        case .nixea: nil
        case .aurora: "AppIconAurora"
        case .oceanis: "AppIconOceanis"
        case .lunaria: "AppIconLunaria"
        case .nova: "AppIconNova"
        case .sakura: "AppIconSakura"
        case .rose: "AppIconRose"
        case .solaria: "AppIconSolaria"
        case .noir: "AppIconNoir"
        case .sakura2: "AppIconSakura2"
        case .rose2: "AppIconRose2"
        case .crystalia: "AppIconCrystalia"
        case .pumpkelia: "AppIconPumpkelia"
        }
    }

    var previewAssetName: String {
        switch self {
        case .nixea: "IconPreviewNixea"
        case .aurora: "IconPreviewAurora"
        case .oceanis: "IconPreviewOceanis"
        case .lunaria: "IconPreviewLunaria"
        case .nova: "IconPreviewNova"
        case .sakura: "IconPreviewSakura"
        case .rose: "IconPreviewRose"
        case .solaria: "IconPreviewSolaria"
        case .noir: "IconPreviewNoir"
        case .sakura2: "IconPreviewSakura2"
        case .rose2: "IconPreviewRose2"
        case .crystalia: "IconPreviewCrystalia"
        case .pumpkelia: "IconPreviewPumpkelia"
        }
    }

    var category: Category {
        switch self {
        case .sakura2, .rose2: .extended
        case .crystalia, .pumpkelia: .thematic
        default: .palette
        }
    }

    static func from(alternateIconName: String?) -> AppIconOption {
        guard let alternateIconName else { return .nixea }
        return allCases.first(where: { $0.alternateIconName == alternateIconName }) ?? .nixea
    }

    static func migrated(from raw: String?) -> AppIconOption? {
        guard let raw else { return nil }
        if let exact = AppIconOption(rawValue: raw) { return exact }
        switch raw {
        case "supernova": return .nova
        case "eclipse": return .noir
        case "roseQuartz": return .rose
        case "solarAmber": return .solaria
        case "snowOrbit", "starBirth", "heartUniverse": return .nixea
        default: return nil
        }
    }
}

enum AppIconChangeError: LocalizedError, Equatable, Sendable {
    case alternateIconsUnsupported

    var errorDescription: String? {
        switch self {
        case .alternateIconsUnsupported:
            "Смена иконки недоступна в этой сборке (supportsAlternateIcons = false). При подписи IPA сторонним сертификатом отключите в программе подписи (Feather, ESign, Sideloadly и др.) опцию подмены основной иконки или очистки CFBundleAlternateIcons и переустановите приложение."
        }
    }
}

// MARK: - Unified AppSettingsStore

@Observable
@MainActor
final class AppSettingsStore {
    private(set) var appIcon: AppIconOption
    private(set) var hapticsEnabled: Bool
    private(set) var powerSavingMode: PowerSavingMode
    private(set) var isSystemLowPowerMode: Bool
    private(set) var releaseDisplayStyle: ReleaseDisplayStyle
    private(set) var bookmarksDefaultTab: BookmarksDefaultTab
    private(set) var showContinueWatchingOnHome: Bool
    private(set) var watchedTimeFormat: WatchedTimeFormat
    private(set) var imageCacheLimit: ImageCacheLimitMB
    private(set) var proxy: NetworkProxySettings
    private(set) var festiveDecorMode: FestiveDecorMode
    private(set) var festiveSnowfallEnabled: Bool
    private(set) var festiveGarlandEnabled: Bool
    private(set) var festiveFrostEnabled: Bool
    private(set) var minimizeTabBarOnScroll: Bool
    private(set) var backgroundNotificationsEnabled: Bool
    private(set) var spotlightIndexingEnabled: Bool

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var powerTask: Task<Void, Never>?

    private enum Key {
        static let appIcon = "settings.appIcon.v1"
        static let haptics = "settings.haptics.v1"
        static let powerSaving = "settings.powerSaving.v1"
        static let displayStyle = "settings.releaseDisplayStyle.v1"
        static let bookmarksDefaultTab = "settings.bookmarksDefaultTab.v1"
        static let showContinueWatching = "settings.showContinueWatching.v1"
        static let watchedTimeFormat = "settings.watchedTimeFormat.v1"
        static let imageCacheLimitMB = "settings.imageCacheLimitMB.v1"
        static let proxy = "settings.networkProxy.v1"
        static let festiveDecorMode = "settings.festiveDecorMode.v1"
        static let festiveSnowfall = "settings.festiveSnowfall.v1"
        static let festiveGarland = "settings.festiveGarland.v1"
        static let festiveFrost = "settings.festiveFrost.v1"
        static let minimizeTabBarOnScroll = "settings.minimizeTabBarOnScroll.v1"
        static let backgroundNotifications = "settings.backgroundNotifications.v1"
        static let spotlightIndexing = "settings.spotlightIndexing.v1"
    }

    /// True whenever the New Year decorative overlay should be shown.
    var isFestiveDecorActive: Bool {
        festiveDecorMode.isActive()
            && (festiveSnowfallEnabled || festiveGarlandEnabled || festiveFrostEnabled)
    }

    /// True whenever animations and heavy background media should be reduced.
    var isPowerSavingActive: Bool {
        switch powerSavingMode {
        case .enabled: true
        case .disabled: false
        case .automatic: isSystemLowPowerMode
        }
    }

    init(
        defaults: UserDefaults = .standard,
        systemAlternateIconName: String? = UIApplication.shared.alternateIconName
    ) {
        self.defaults = defaults
        if let systemAlternateIconName {
            let resolved = AppIconOption.from(alternateIconName: systemAlternateIconName)
            self.appIcon = resolved
            defaults.set(resolved.rawValue, forKey: Key.appIcon)
        } else if let saved = AppIconOption.migrated(from: defaults.string(forKey: Key.appIcon)) {
            self.appIcon = saved
        } else {
            self.appIcon = .nixea
        }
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

        let resolvedProxy: NetworkProxySettings
        if let data = defaults.data(forKey: Key.proxy),
           let decoded = try? JSONDecoder().decode(NetworkProxySettings.self, from: data) {
            resolvedProxy = decoded
        } else {
            resolvedProxy = NetworkProxySettings()
        }
        self.proxy = resolvedProxy
        ProxySessionProvider.shared.update(
            proxy: resolvedProxy,
            password: KeychainTokenStore.readProxyPassword()
        )

        self.festiveDecorMode = FestiveDecorMode(rawValue: defaults.string(forKey: Key.festiveDecorMode) ?? "") ?? .automatic
        self.festiveSnowfallEnabled = defaults.object(forKey: Key.festiveSnowfall) as? Bool ?? true
        self.festiveGarlandEnabled = defaults.object(forKey: Key.festiveGarland) as? Bool ?? true
        self.festiveFrostEnabled = defaults.object(forKey: Key.festiveFrost) as? Bool ?? true
        self.minimizeTabBarOnScroll = defaults.object(forKey: Key.minimizeTabBarOnScroll) as? Bool ?? false
        self.backgroundNotificationsEnabled = defaults.object(forKey: Key.backgroundNotifications) as? Bool ?? false
        self.spotlightIndexingEnabled = defaults.object(forKey: Key.spotlightIndexing) as? Bool ?? false

        powerTask = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange) {
                guard let self, !Task.isCancelled else { break }
                self.isSystemLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        }
    }

    deinit {
        powerTask?.cancel()
    }

    func syncAppIconFromSystem(systemAlternateIconName: String? = UIApplication.shared.alternateIconName) {
        guard let systemAlternateIconName else { return }
        let resolved = AppIconOption.from(alternateIconName: systemAlternateIconName)
        if appIcon != resolved {
            appIcon = resolved
        }
        defaults.set(resolved.rawValue, forKey: Key.appIcon)
    }

    nonisolated static func hasDeclaredAlternateIcons(in infoDictionary: [String: Any]?) -> Bool {
        guard let icons = infoDictionary?["CFBundleIcons"] as? [String: Any],
              let alternate = icons["CFBundleAlternateIcons"] as? [String: Any] else {
            return false
        }
        return !alternate.isEmpty
    }

    func setAppIcon(_ option: AppIconOption) async throws {
        guard UIApplication.shared.supportsAlternateIcons else {
            throw AppIconChangeError.alternateIconsUnsupported
        }
        try await UIApplication.shared.setAlternateIconName(option.alternateIconName)
        appIcon = option
        defaults.set(option.rawValue, forKey: Key.appIcon)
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

    func setFestiveDecorMode(_ value: FestiveDecorMode) {
        festiveDecorMode = value
        defaults.set(value.rawValue, forKey: Key.festiveDecorMode)
    }

    func setFestiveSnowfallEnabled(_ value: Bool) {
        festiveSnowfallEnabled = value
        defaults.set(value, forKey: Key.festiveSnowfall)
    }

    func setFestiveGarlandEnabled(_ value: Bool) {
        festiveGarlandEnabled = value
        defaults.set(value, forKey: Key.festiveGarland)
    }

    func setFestiveFrostEnabled(_ value: Bool) {
        festiveFrostEnabled = value
        defaults.set(value, forKey: Key.festiveFrost)
    }

    func setMinimizeTabBarOnScroll(_ value: Bool) {
        minimizeTabBarOnScroll = value
        defaults.set(value, forKey: Key.minimizeTabBarOnScroll)
    }

    func setBackgroundNotificationsEnabled(_ value: Bool) {
        backgroundNotificationsEnabled = value
        defaults.set(value, forKey: Key.backgroundNotifications)
    }

    func setSpotlightIndexingEnabled(_ value: Bool) {
        spotlightIndexingEnabled = value
        defaults.set(value, forKey: Key.spotlightIndexing)
    }

    func setProxy(_ value: NetworkProxySettings, password: String?) {
        proxy = value
        if let encoded = try? JSONEncoder().encode(value) {
            defaults.set(encoded, forKey: Key.proxy)
        }
        let effectivePassword: String?
        if let password, !password.isEmpty {
            KeychainTokenStore.saveProxyPassword(password)
            effectivePassword = password
        } else if password != nil
                    || value.type == .none
                    || value.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            KeychainTokenStore.removeProxyPassword()
            effectivePassword = nil
        } else {
            effectivePassword = KeychainTokenStore.readProxyPassword()
        }
        ProxySessionProvider.shared.update(proxy: value, password: effectivePassword)
        applyImagePipelineConfiguration(password: effectivePassword)
    }

    func applyImageCacheLimit() {
        if let dataCache = ImagePipeline.shared.configuration.dataCache as? DataCache {
            dataCache.sizeLimit = imageCacheLimit.bytes
        }
    }

    func applyImagePipelineConfiguration(password: String? = nil) {
        let oldLoader = ImagePipeline.shared.configuration.dataLoader as? DataLoader
        let sessionConfig = proxy.makeURLSessionConfiguration(password: password ?? KeychainTokenStore.readProxyPassword())
        let dataLoader = DataLoader(configuration: sessionConfig)
        var config = ImagePipeline.Configuration.withDataCache(
            name: "app.anixra.ios.nuke",
            sizeLimit: imageCacheLimit.bytes
        )
        config.dataLoader = dataLoader
        ImagePipeline.shared = ImagePipeline(configuration: config)
        if let oldLoader, oldLoader.session !== URLSession.shared {
            oldLoader.session.invalidateAndCancel()
        }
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
