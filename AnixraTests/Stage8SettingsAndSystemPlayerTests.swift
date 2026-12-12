import Foundation
import Testing
@testable import Anixra

@Suite("Stage 8 Block 1: Settings, System Player, Power Saving & Proxy")
struct Stage8SettingsAndSystemPlayerTests {

    @Test("WatchedTimeFormat formats days+hours and hours-only cleanly")
    func watchedTimeFormats() {
        #expect(WatchedTimeFormat.daysAndHours.format(minutes: 0) == "0 ч")
        #expect(WatchedTimeFormat.daysAndHours.format(minutes: 180) == "3 ч")
        #expect(WatchedTimeFormat.daysAndHours.format(minutes: 24 * 60) == "1 д")
        #expect(WatchedTimeFormat.daysAndHours.format(minutes: 50 * 60) == "2 д 2 ч")
        #expect(WatchedTimeFormat.hoursOnly.format(minutes: 50 * 60) == "50 ч")
    }

    @Test("NetworkProxySettings validates host/port and builds URLSessionConfiguration")
    func proxyConfigurationBuilder() {
        let disabled = NetworkProxySettings(type: .none, host: "127.0.0.1", port: 8080, username: "")
        #expect(!disabled.isEnabled)
        #expect(disabled.makeURLSessionConfiguration(password: nil).proxyConfigurations.isEmpty)

        let invalidPort = NetworkProxySettings(type: .http, host: "127.0.0.1", port: 0, username: "")
        #expect(!invalidPort.isEnabled)

        let httpProxy = NetworkProxySettings(type: .http, host: "proxy.example.com", port: 8080, username: "user")
        #expect(httpProxy.isEnabled)
        #expect(httpProxy.makeURLSessionConfiguration(password: "secret").proxyConfigurations.count == 1)

        let socksProxy = NetworkProxySettings(type: .socks5, host: "127.0.0.1", port: 1080, username: "")
        #expect(socksProxy.isEnabled)
        #expect(socksProxy.makeURLSessionConfiguration(password: nil).proxyConfigurations.count == 1)
    }

    @Test("AppUpdateChecker compares semantic versions accurately")
    func updateVersionComparison() {
        #expect(AppUpdateChecker.isNewer(latest: "2.3.0", current: "2.2.9") == true)
        #expect(AppUpdateChecker.isNewer(latest: "1.0.1", current: "1.0.0") == true)
        #expect(AppUpdateChecker.isNewer(latest: "1.0.0", current: "1.0.0") == false)
        #expect(AppUpdateChecker.isNewer(latest: "1.0.0", current: "1.2.0") == false)
        #expect(AppUpdateChecker.isNewer(latest: "2.0", current: "1.9.9") == true)
    }

    @Test("PlaybackPreferences persists playerEngine, onlyLandscape, rememberVoiceover and resets selections")
    @MainActor
    func playbackPreferencesExtensions() {
        let suite = "anixra.test.stage8.playback.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = PlaybackPreferences(defaults: defaults)
        #expect(prefs.playerEngine == .anixra)
        #expect(prefs.onlyLandscape == false)
        #expect(prefs.rememberVoiceoverAndSource == true)
        #expect(prefs.downloadQuality == nil)

        prefs.setPlayerEngine(.system)
        prefs.setOnlyLandscape(true)
        prefs.setDownloadQuality("720p")
        prefs.setPreferredDubber(12, for: 500)
        prefs.setPreferredSource(3, for: 500)
        #expect(prefs.resolvedPreferredDubberID(for: 500, hasWatched: true) == 12)

        prefs.setRememberVoiceoverAndSource(false)
        #expect(prefs.resolvedPreferredDubberID(for: 500, hasWatched: true) == nil)
        #expect(prefs.resolvedPreferredSourceID(for: 500, hasWatched: true) == nil)

        prefs.setRememberVoiceoverAndSource(true)
        prefs.resetRememberedSelections()
        #expect(prefs.preferredDubberID(for: 500) == nil)
        #expect(prefs.preferredSourceID(for: 500) == nil)

        let reloaded = PlaybackPreferences(defaults: defaults)
        #expect(reloaded.playerEngine == .system)
        #expect(reloaded.onlyLandscape == true)
        #expect(reloaded.downloadQuality == "720p")
    }

    @Test("AppSettingsStore persists haptics, powerSaving, displayStyle and cache limit")
    @MainActor
    func settingsStorePersistence() {
        let suite = "anixra.test.stage8.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = AppSettingsStore(defaults: defaults)
        #expect(store.hapticsEnabled == true)
        #expect(store.powerSavingMode == .automatic)
        #expect(store.releaseDisplayStyle == .cards)

        store.setHapticsEnabled(false)
        #expect(AnixraHaptics.isEnabled == false)
        store.setHapticsEnabled(true)
        #expect(AnixraHaptics.isEnabled == true)

        store.setPowerSavingMode(.enabled)
        #expect(store.isPowerSavingActive == true)
        store.setPowerSavingMode(.disabled)
        #expect(store.isPowerSavingActive == false)

        store.setReleaseDisplayStyle(.list)
        store.setBookmarksDefaultTab(.history)
        store.setShowContinueWatchingOnHome(false)
        store.setWatchedTimeFormat(.hoursOnly)
        store.setImageCacheLimit(.gb1)

        let reloaded = AppSettingsStore(defaults: defaults)
        #expect(reloaded.releaseDisplayStyle == .list)
        #expect(reloaded.bookmarksDefaultTab == .history)
        #expect(reloaded.showContinueWatchingOnHome == false)
        #expect(reloaded.watchedTimeFormat == .hoursOnly)
        #expect(reloaded.imageCacheLimit == .gb1)
    }

    @Test("BookmarkExportFormat builds valid CSV and grouped TXT")
    func bookmarkExportFormats() throws {
        let json = #"{"id": 101, "title_ru": "Атака, \"титанов\"", "title_original": "Shingeki", "year": "2013", "grade": 4.9}"#
        let release = try JSONDecoder().decode(AnimeRelease.self, from: Data(json.utf8))
        let record = BookmarkRecord(release: release, status: .watching, updatedAt: Date())

        let csv = BookmarkExportFormat.buildCSV([record])
        #expect(csv.contains("id,title,original_title,status,year,grade"))
        #expect(csv.contains("\"Атака, \"\"титанов\"\"\""))
        #expect(csv.contains("Смотрю"))

        let txt = BookmarkExportFormat.buildTXT([record])
        #expect(txt.contains("=== Смотрю (1) ==="))
        #expect(txt.contains("https://anixart.tv/release/101"))
    }

    @Test("AppIconOption exposes all 13 Никсея variants with unique assets and canonical Russian names")
    func appIconCatalogIntegrity() {
        #expect(AppIconOption.allCases.count == 13)
        #expect(AppIconOption.nixea.title == "Никсея")
        #expect(AppIconOption.nixea.alternateIconName == nil)
        #expect(AppIconOption.from(alternateIconName: nil) == .nixea)
        #expect(AppIconOption.from(alternateIconName: "AppIconCrystalia") == .crystalia)
        #expect(AppIconOption.crystalia.title == "Кристалия")
        #expect(AppIconOption.pumpkelia.title == "Пампкелия")
        #expect(AppIconOption.sakura2.title == "Сакура 2")
        #expect(AppIconOption.rose2.title == "Розэ 2")
        #expect(AppIconOption.migrated(from: "supernova") == .nova)
        #expect(AppIconOption.migrated(from: "eclipse") == .noir)
        #expect(AppIconOption.migrated(from: "roseQuartz") == .rose)
        #expect(AppIconOption.migrated(from: "solarAmber") == .solaria)

        let altNames = AppIconOption.allCases.compactMap(\.alternateIconName)
        #expect(altNames.count == 12)
        #expect(Set(altNames).count == 12)

        let previewNames = Set(AppIconOption.allCases.map(\.previewAssetName))
        #expect(previewNames.count == 13)
    }

    @Test("AccentColorPreset matches the 11 Никсея palette & thematic icons and migrates legacy presets")
    func accentPaletteMatchesIcons() {
        #expect(AccentColorPreset.allCases.count == 11)
        #expect(AccentColorPreset.nixea.title == "Никсея")
        #expect(AccentColorPreset.aurora.title == "Аврора")
        #expect(AccentColorPreset.solaria.title == "Солария")
        #expect(AccentColorPreset.crystalia.title == "Кристалия")
        #expect(AccentColorPreset.pumpkelia.title == "Пампкелия")
        #expect(AccentColorPreset.migrated(from: "indigo") == .nixea)
        #expect(AccentColorPreset.migrated(from: "emerald") == .aurora)
        #expect(AccentColorPreset.migrated(from: "blue") == .oceanis)
        #expect(AccentColorPreset.migrated(from: "pink") == .sakura)
        #expect(AccentColorPreset.migrated(from: "orange") == .solaria)
        #expect(AccentColorPreset.migrated(from: "supernova") == .nova)
        #expect(AccentColorPreset.migrated(from: "eclipse") == .noir)
        #expect(AccentColorPreset.migrated(from: "roseQuartz") == .rose)
        #expect(AccentColorPreset.migrated(from: "solarAmber") == .solaria)
    }

    @Test("AppSettingsStore preserves persisted app icon when system returns nil after update")
    @MainActor
    func appIconPersistsAcrossUpdateWhenSystemReturnsNil() {
        let suiteName = "anixra.test.appIcon.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // First launch with alternate icon reported by system -> persists to defaults
        let initial = AppSettingsStore(defaults: defaults, systemAlternateIconName: "AppIconAurora")
        #expect(initial.appIcon == .aurora)

        // Relaunch after update when UIApplication.alternateIconName returns nil early
        let relaunched = AppSettingsStore(defaults: defaults, systemAlternateIconName: nil)
        #expect(relaunched.appIcon == .aurora)

        // Syncing from system with a non-nil icon updates and persists it
        relaunched.syncAppIconFromSystem(systemAlternateIconName: "AppIconSakura")
        #expect(relaunched.appIcon == .sakura)

        // Syncing with nil does not clobber the persisted selection
        relaunched.syncAppIconFromSystem(systemAlternateIconName: nil)
        #expect(relaunched.appIcon == .sakura)
    }

    @Test("FestiveDecorMode automatic window spans Dec 1 to Jan 15 and persists toggles")
    @MainActor
    func festiveDecorModeSeasonalWindowAndPersistence() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let dec8 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8))!
        let jan10 = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10))!
        let feb1 = calendar.date(from: DateComponents(year: 2027, month: 2, day: 1))!

        #expect(FestiveDecorMode.automatic.isActive(on: dec8, calendar: calendar) == true)
        #expect(FestiveDecorMode.automatic.isActive(on: jan10, calendar: calendar) == true)
        #expect(FestiveDecorMode.automatic.isActive(on: feb1, calendar: calendar) == false)
        #expect(FestiveDecorMode.enabled.isActive(on: feb1, calendar: calendar) == true)
        #expect(FestiveDecorMode.disabled.isActive(on: dec8, calendar: calendar) == false)

        let suiteName = "anixra.test.festive.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppSettingsStore(defaults: defaults, systemAlternateIconName: nil)
        #expect(store.festiveDecorMode == .automatic)
        store.setFestiveDecorMode(.enabled)
        store.setFestiveSnowfallEnabled(false)
        #expect(store.isFestiveDecorActive == true)
        store.setFestiveGarlandEnabled(false)
        store.setFestiveFrostEnabled(false)
        #expect(store.isFestiveDecorActive == false)
    }

    @Test("ErrorTracking scrubs tokens, signatures, and proxy credentials from URLs and logs")
    func errorTrackingScrubsSecrets() {
        let rawURL = "https://user:secretpass@api-s.anixsekai.com/profile/123?token=abc123xyz&sign=deadbeef&page=0"
        let scrubbedURL = ErrorTracking.scrubSensitiveURL(rawURL)
        #expect(!scrubbedURL.contains("abc123xyz"))
        #expect(!scrubbedURL.contains("deadbeef"))
        #expect(!scrubbedURL.contains("secretpass"))
        #expect(scrubbedURL.contains("token=REDACTED"))
        #expect(scrubbedURL.contains("sign=REDACTED"))
        #expect(scrubbedURL.contains("page=0"))

        let rawText = "Request failed for ?token=mySecretToken99&access_token=tok2"
        let scrubbedText = ErrorTracking.scrubSensitiveText(rawText)
        #expect(!scrubbedText.contains("mySecretToken99"))
        #expect(!scrubbedText.contains("tok2"))
        #expect(scrubbedText.contains("token=REDACTED"))
        #expect(scrubbedText.contains("access_token=REDACTED"))
    }

    @Test("ErrorTracking resolves injected DSN and ignores empty or unexpanded placeholders")
    func errorTrackingDSNResolution() {
        #expect(ErrorTracking.resolvedDSN(from: nil) == nil)
        #expect(ErrorTracking.resolvedDSN(from: "   ") == nil)
        #expect(ErrorTracking.resolvedDSN(from: "$(ANIXRA_SENTRY_DSN)") == nil)
        #expect(
            ErrorTracking.resolvedDSN(from: "https://key@example.betterstackdata.com/123")
                == "https://key@example.betterstackdata.com/123"
        )
    }

    @Test("AppSettingsStore defaults minimizeTabBarOnScroll to false and persists changes")
    @MainActor
    func minimizeTabBarOnScrollPersistence() {
        let suiteName = "anixra.test.tabbarMinimize.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppSettingsStore(defaults: defaults, systemAlternateIconName: nil)
        #expect(store.minimizeTabBarOnScroll == false)

        store.setMinimizeTabBarOnScroll(true)
        #expect(store.minimizeTabBarOnScroll == true)

        let reloaded = AppSettingsStore(defaults: defaults, systemAlternateIconName: nil)
        #expect(reloaded.minimizeTabBarOnScroll == true)
    }

    @Test("MirrorPingStatus classifies latency tiers and formats labels cleanly")
    func mirrorPingLatencyFormatting() {
        #expect(MirrorPingStatus.tier(forMilliseconds: 85) == .fast)
        #expect(MirrorPingStatus.tier(forMilliseconds: 420) == .moderate)
        #expect(MirrorPingStatus.tier(forMilliseconds: 950) == .slow)
        #expect(MirrorPingStatus.reachable(120).formattedLabel == "120 мс")
        #expect(MirrorPingStatus.unreachable.formattedLabel == "Недоступно")
        #expect(MirrorPingStatus.checking.formattedLabel == "…")
    }

    @Test("AppIconChangeError descriptions and alternate icon Info.plist check work as expected")
    func appIconDiagnosticsAndPlistDeclaration() {
        let unsupported = AppIconChangeError.alternateIconsUnsupported.localizedDescription
        #expect(unsupported.contains("CFBundleAlternateIcons"))
        #expect(unsupported.contains("supportsAlternateIcons"))

        let notApplied = AppIconChangeError.systemDidNotApply.localizedDescription
        #expect(!notApplied.isEmpty)

        let validPlist: [String: Any] = [
            "CFBundleIcons": [
                "CFBundleAlternateIcons": [
                    "AppIconAurora": ["CFBundleIconName": "AppIconAurora"]
                ]
            ]
        ]
        #expect(AppSettingsStore.hasDeclaredAlternateIcons(in: validPlist) == true)

        let strippedPlist: [String: Any] = [
            "CFBundleIcons": [
                "CFBundlePrimaryIcon": ["CFBundleIconName": "AppIcon"]
            ]
        ]
        #expect(AppSettingsStore.hasDeclaredAlternateIcons(in: strippedPlist) == false)
        #expect(AppSettingsStore.hasDeclaredAlternateIcons(in: nil) == false)

        if Bundle.main.bundlePath.hasSuffix("Anixra.app") {
            #expect(AppSettingsStore.hasDeclaredAlternateIcons(in: Bundle.main.infoDictionary) == true)
            for alt in AppIconOption.allCases.compactMap(\.alternateIconName) {
                let path = Bundle.main.bundleURL.appendingPathComponent("\(alt)60x60@2x.png").path
                #expect(FileManager.default.fileExists(atPath: path))
            }
        }
    }
}
