import Foundation
import Testing
@testable import Anixra

@Suite("Stage 16: Anixart v11.1 Parity (26122006, Bulletins, Achievement Deep Links & Player Guard)")
struct Stage16V111BulletinsAndPlayerTests {
    @Test("API identity targets Anixart v11.1 release build 26122006")
    func apiIdentity() {
        #expect(AnixartAPIClient.versionCode == 26122006)
        #expect(AnixartAPIClient.userAgent.contains("AnixartApp/11.1-26122006"))
    }

    @Test("BulletinResponse decodes full v11.1 bulletin payload and skips malformed items")
    func bulletinDecoding() throws {
        let json = """
        {
          "code": 0,
          "refresh_seconds": 120,
          "bulletins": [
            {
              "id": 0,
              "title": "Invalid zero id"
            },
            {
              "id": 2026,
              "title": "Твои итоги 2026",
              "text": "Пора вспомнить лучшие моменты в Аниксарте!",
              "icon": { "url": "https://example.com/icon.png", "tint": false, "badge": true },
              "accent_dark": "#FFD580",
              "title_color_dark": "#FFFFFF",
              "text_color_dark": "#E0E0E0",
              "surface": "solid",
              "theme_dark": {
                "theme_enabled": true,
                "theme_gradient_start_color": "#1A0E14",
                "theme_gradient_end_color": "#38121E",
                "theme_gradient_angle": "135",
                "theme_background_url": "https://example.com/bg.jpg",
                "theme_background_alpha": 0.9
              },
              "stroke_dark": {
                "width": 1.5,
                "color": "#FF6E7F",
                "color_end": "#FFD580",
                "style": "solid"
              },
              "buttons": [
                {
                  "text": "Смотреть",
                  "style": "filled",
                  "action": { "type": 5, "value": "https://anixart-app.com/recap2026" },
                  "color_dark": "#FFE69C",
                  "text_color_dark": "#1A1A1A"
                }
              ],
              "dismissible": true,
              "dismiss_hours": 24,
              "ends_at": 1900000000
            }
          ]
        }
        """
        let response = try JSONDecoder().decode(BulletinResponse.self, from: Data(json.utf8))
        #expect(response.code == 0)
        #expect(response.refreshSeconds == 120)
        #expect(response.bulletins.count == 1)

        let item = response.bulletins[0]
        #expect(item.id == 2026)
        #expect(item.title == "Твои итоги 2026")
        #expect(item.icon?.tint == false)
        #expect(item.icon?.badge == false)
        #expect(item.buttons.count == 1)
        #expect(item.buttons[0].action.type == 5)
        #expect(item.buttons[0].text == "Смотреть")
        #expect(item.dismissHours == 24)
        #expect(item.endsAt == 1900000000)
        #expect(item.themeDark?.gradientStartColor == "#1A0E14")
        #expect(item.strokeDark?.width == 1.5)
    }

    @Test("BulletinStore persists timed dismissals and hides expired bulletins")
    @MainActor
    func bulletinStoreDismissAndExpiry() {
        let suite = "app.anixra.tests.stage16.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let expired = BulletinItem(id: 1, title: "Old", endsAt: Int(now.timeIntervalSince1970) - 10)
        let temporary = BulletinItem(id: 2, title: "Recap", dismissHours: 2)
        let permanent = BulletinItem(id: 3, title: "News", dismissHours: nil)

        let store = BulletinStore(api: nil, defaults: defaults)
        store.replaceItems([expired, temporary, permanent])

        #expect(store.activeBulletin(now: now)?.id == 2)

        store.dismiss(temporary, now: now)
        #expect(store.activeBulletin(now: now)?.id == 3)
        // Still dismissed after 1 hour
        #expect(store.activeBulletin(now: now.addingTimeInterval(3600))?.id == 3)
        // Reappears after 2+ hours
        #expect(store.activeBulletin(now: now.addingTimeInterval(7201))?.id == 2)

        // Permanent dismissal survives reload
        store.dismiss(permanent, now: now)
        let reloaded = BulletinStore(api: nil, defaults: defaults)
        reloaded.replaceItems([permanent])
        #expect(reloaded.activeBulletin(now: now.addingTimeInterval(86400 * 365)) == nil)
    }

    @Test("AnixartLinkRouter resolves achievement, profile, and badges deep links")
    func achievementDeepLinks() {
        #expect(AnixartLinkRouter.resolve(URL(string: "anixart://achievement?code=NEWYEAR2026")!) == .achievementClaim("NEWYEAR2026"))
        #expect(AnixartLinkRouter.resolve(URL(string: "anixra://achievement?code=TEST")!) == .achievementClaim("TEST"))
        #expect(AnixartLinkRouter.resolve(URL(string: "https://anixart.tv/achievement?code=WIN")!) == .achievementClaim("WIN"))
        #expect(AnixartLinkRouter.resolve(URL(string: "anixart://achievement")!) == .achievementClaim(""))
        #expect(AnixartLinkRouter.resolve(URL(string: "anixart://profile")!) == .route(.profile(nil)))
        #expect(AnixartLinkRouter.resolve(URL(string: "anixart://profile?id=4954580")!) == .route(.profile(4954580)))
        #expect(AnixartLinkRouter.resolve(URL(string: "anixart://badges")!) == .route(.profile(nil)))
        #expect(AnixartLinkRouter.resolve(URL(string: "intent://profile?id=4954580#Intent;scheme=anixart;package=com.swiftsoft.anixartd;end")!) == .route(.profile(4954580)))
        #expect(AnixartLinkRouter.resolve(URL(string: "intent://profile#Intent;scheme=anixart;package=com.swiftsoft.anixartd;end")!) == .route(.profile(nil)))
        #expect(AnixartLinkRouter.resolve(URL(string: "intent://achievement?code=NY2026#Intent;scheme=anixart;package=com.swiftsoft.anixartd;end")!) == .achievementClaim("NY2026"))
        #expect(AnixartLinkRouter.resolve(URL(string: "intent://release/20927#Intent;scheme=anixart;end")!) == .route(.release(20927)))
    }

    @Test("ProfileBadge localizes rarity and decodes APK v11.1 award trigger fields")
    func badgeRarityAndAwardDecoding() throws {
        let uncommon = ProfileBadge(id: 1, name: "Recap 2026", rarity: "uncommon")
        #expect(uncommon.localizedRarityTitle == "Необычный")
        #expect(uncommon.rarityColorHex == "#27734B")

        let legendary = ProfileBadge(id: 2, name: "Gold", rarity: "LEGENDARY")
        #expect(legendary.localizedRarityTitle == "Легендарный")
        #expect(legendary.rarityColorHex == "#8B621D")

        let unknown = ProfileBadge(id: 3, name: "Mystery", rarity: "mythic")
        #expect(unknown.localizedRarityTitle == "Редкость уточняется")

        let claimAward = try JSONDecoder().decode(
            ProfileBadgeAward.self,
            from: Data(#"{"trigger":"CLAIM_CODE"}"#.utf8)
        )
        #expect(claimAward.displayTitle == "Получен по коду или ссылке")
        #expect(claimAward.hasVisibleContent == true)

        let manualAward = try JSONDecoder().decode(
            ProfileBadgeAward.self,
            from: Data(#"{"trigger":"MANUAL"}"#.utf8)
        )
        #expect(manualAward.displayTitle == "Выдан командой Anixart")

        let epAward = try JSONDecoder().decode(
            ProfileBadgeAward.self,
            from: Data(#"{"trigger":"EPISODE_WATCHED","release_id":10,"release_title":"Frieren","episode_name":"1 серия"}"#.utf8)
        )
        #expect(epAward.displayTitle == "Просмотр серии")
        #expect(epAward.displaySubtitle == "Просмотр: Frieren — 1 серия")
        #expect(epAward.releaseId == 10)
    }

    @Test("PlayerViewModel does not persist progress while preparing or switching")
    @MainActor
    func playerProgressGuard() {
        let suite = "app.anixra.tests.stage16.player.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let library = LocalLibraryStore(defaults: defaults)
        let prefs = PlaybackPreferences(defaults: defaults)
        let release = AnimeRelease(
            id: 500,
            titleRu: "Тест",
            titleOriginal: "Test"
        )
        let vm = PlayerViewModel(
            release: release,
            resolver: UnusedResolver(),
            library: library,
            preferences: prefs
        )
        // Phase is .idle (not .ready / .ended) — saveProgressNow must be a safe no-op.
        vm.saveProgressNow()
        #expect(library.history.isEmpty)
    }
}

private struct UnusedResolver: PlaybackResolving {
    func dubbers(releaseId: Int) async throws -> [Dubber] { [] }
    func sources(releaseId: Int, typeId: Int) async throws -> [VideoSource] { [] }
    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] { [] }
    func streams(releaseId: Int, source: VideoSource, episode: Episode) async throws -> PlaybackStreamSet {
        PlaybackStreamSet(direct: [], webURL: nil, providerName: nil, isIframe: false)
    }
}
