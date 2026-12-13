import Foundation
import Testing
@testable import Anixra

@Suite("Stage 7 Module 3 — Release Redesign, Comments Preview & External Sources")
@MainActor
struct Stage7Module3ReleaseCommentsExternalTests {
    @Test("AnimeRelease decodes age_rating, my_vote, mixed-case episode_last_update, and flags")
    func releaseContractDecoding() throws {
        let raw = Data("""
        {
          "id": 20817,
          "title_ru": "Во всеоружии: Сила артефактов",
          "title_original": "Wu Shang Shen Di 3",
          "image": "https://s.anixmirai.com/posters/test.jpg",
          "country": "Китай",
          "season": 1,
          "year": "2022",
          "age_rating": 4,
          "my_vote": 5,
          "related_count": 7,
          "collection_count": 28,
          "is_play_disabled": true,
          "is_third_party_platforms_disabled": false,
          "can_torlook_search": true,
          "restriction_note": "Доступно на официальных площадках",
          "episode_last_update": {
            "last_episode_update_date": 1796476607,
            "last_episode_update_name": "10 серия",
            "last_episode_source_update_id": 415,
            "last_episode_source_update_name": "Kodik",
            "last_episode_type_update_id": 367,
            "lastEpisodeTypeUpdateName": "New Horizons Studio"
          }
        }
        """.utf8)

        let release = try JSONDecoder().decode(AnimeRelease.self, from: raw)
        #expect(release.ageRating == 4)
        #expect(release.ageRatingLabel == "16+")
        #expect(release.yourVote == 5)
        #expect(release.relatedCount == 7)
        #expect(release.collectionCount == 28)
        #expect(release.isPlayDisabled == true)
        #expect(release.isThirdPartyPlatformsDisabled == false)
        #expect(release.canTorlookSearch == true)
        #expect(release.restrictionNote == "Доступно на официальных площадках")
        #expect(release.seasonAndYearLabel == "Зима 2022")
        #expect(release.countryWithFlag == "🇨🇳 Китай")
        #expect(release.episodeLastUpdate?.typeName == "New Horizons Studio")
        #expect(release.episodeLastUpdate?.summaryLine == "10 серия · New Horizons Studio (Kodik)")
    }

    @Test("ReleaseDetailViewModel computes comment vote deltas and Russian compact counts")
    func scoreDeltaAndCompactCounts() {
        #expect(ReleaseDetailViewModel.scoreDelta(from: 0, to: 2) == 1)
        #expect(ReleaseDetailViewModel.scoreDelta(from: 2, to: 0) == -1)
        #expect(ReleaseDetailViewModel.scoreDelta(from: 0, to: 1) == -1)
        #expect(ReleaseDetailViewModel.scoreDelta(from: 1, to: 2) == 2)
        #expect(ReleaseDetailViewModel.scoreDelta(from: 2, to: 1) == -2)

        #expect(ReleaseDetailViewModel.compactCount(850) == "850")
        #expect(ReleaseDetailViewModel.compactCount(2225) == "2,2 тыс.")
        #expect(ReleaseDetailViewModel.compactCount(10400) == "10 тыс.")
    }

    @Test("ReleaseStreamingPlatformsSheet builds external search URLs for Kinopoisk, VK Video, Rutube, Shikimori")
    func externalSearchServicesURLs() {
        let release = AnimeRelease(id: 20927, titleRu: "Атака титанов")
        let services = ReleaseStreamingPlatformsSheet.externalSearchServices(for: release)
        #expect(services.map(\.id) == ["kinopoisk", "vkvideo", "rutube", "shikimori"])
        #expect(services.allSatisfy { $0.url.scheme == "https" })
    }

    @Test("SourcesResponse decodes Jackson @id integer back-references on multi-source dubbers like AniLiberty")
    func sourcesResponseJacksonBackReference() throws {
        let raw = Data("""
        {
          "code": 0,
          "sources": [
            {
              "@id": 1,
              "id": 412,
              "type": {
                "@id": 2,
                "id": 365,
                "name": "AniLiberty",
                "is_sub": false,
                "episodes_count": 12,
                "view_count": 0,
                "pinned": false,
                "quality": 0
              },
              "name": "Kodik",
              "episodes_count": 12,
              "quality": 0
            },
            {
              "@id": 3,
              "id": 413,
              "type": 2,
              "name": "Liberty",
              "episodes_count": 10,
              "quality": 0
            }
          ]
        }
        """.utf8)
        let decoded = try JSONDecoder().decode(SourcesResponse.self, from: raw)
        #expect(decoded.sources.count == 2)
        #expect(decoded.sources[0].name == "Kodik")
        #expect(decoded.sources[1].name == "Liberty")
        #expect(decoded.sources[1].type.id == 365)
        #expect(decoded.sources[1].type.name == "AniLiberty")

        // Default selection picks Kodik first when no preferred source is set
        let reversed = [decoded.sources[1], decoded.sources[0]]
        #expect(PlaybackSelectionPolicy.source(in: reversed, preferredID: nil)?.name == "Kodik")
        #expect(PlaybackSelectionPolicy.source(in: reversed, preferredID: 413)?.name == "Liberty")
    }

    @Test("AllVideoExtractor (CVH) and VKVideoExtractor parse multi-quality direct streams")
    func allVideoAndVKExtractors() throws {
        let cvhHTML = """
        <script>new Playerjs({file:"[720p]https://cdn.test/720.mp4,[1080p]https://cdn.test/1080.mp4"});</script>
        """
        let cvhURL = try #require(URL(string: "https://secvideo1.online/embed/123"))
        let cvhStreams = try AllVideoExtractor.parse(html: cvhHTML, originalURL: cvhURL)
        #expect(cvhStreams.map(\.quality) == ["1080p", "720p"])

        let vkHTML = """
        {"url720":"https:\\/\\/vkvd.test\\/v720.mp4","url1080":"https:\\/\\/vkvd.test\\/v1080.mp4"}
        """
        let vkURL = try #require(URL(string: "https://vkvideo.ru/video_ext.php?oid=-1&id=2"))
        let vkStreams = try VKVideoExtractor.parse(html: vkHTML, originalURL: vkURL)
        #expect(vkStreams.map(\.quality) == ["1080p", "720p"])
        #expect(vkStreams.first?.url.absoluteString == "https://vkvd.test/v1080.mp4")
    }

    @Test("Auto-selection sorts dubbers & sources by episode count, keeping subtitles lowest and separated")
    func smartAutoSelectionAndSubtitlePartitioning() throws {
        let dubbersJSON = Data("""
        [
          {"id": 1, "name": "Субтитры", "is_sub": false, "episodes_count": 24, "view_count": 5000},
          {"id": 2, "name": "AniDUB", "is_sub": false, "episodes_count": 8, "view_count": 900},
          {"id": 3, "name": "AniLiberty", "is_sub": false, "episodes_count": 12, "view_count": 400},
          {"id": 4, "name": "Crunchyroll (Sub)", "is_sub": true, "episodes_count": 24, "view_count": 1000},
          {"id": 5, "name": "Dream Cast", "is_sub": false, "episodes_count": 12, "view_count": 1500}
        ]
        """.utf8)
        let dubbers = try JSONDecoder().decode([Dubber].self, from: dubbersJSON)

        // Subtitles rank lowest even with 24 episodes; among 12-episode voiceovers, higher views wins.
        let orderedDubbers = PlaybackSelectionPolicy.orderedDubbers(dubbers, preferredID: nil)
        #expect(orderedDubbers.map(\.id) == [5, 3, 2, 1, 4])

        // Partition splits voiceovers and subtitles cleanly while preserving episode-count order.
        let groups = PlaybackSelectionPolicy.partitionedDubbers(dubbers)
        #expect(groups.voiceovers.map(\.id) == [5, 3, 2])
        #expect(groups.subtitles.map(\.id) == [1, 4])

        // Explicit preferred ID overrides auto-sort (e.g. watched title).
        #expect(PlaybackSelectionPolicy.dubber(in: dubbers, preferredID: 2)?.id == 2)

        // Sources sort by episode count first, breaking ties with Kodik -> Liberty -> Sibnet -> VK.
        let sourcesJSON = Data("""
        {
          "code": 0,
          "sources": [
            {"id": 10, "type": {"id": 3, "name": "AniLiberty"}, "name": "Kodik", "episodes_count": 8},
            {"id": 11, "type": {"id": 3, "name": "AniLiberty"}, "name": "Liberty", "episodes_count": 12},
            {"id": 12, "type": {"id": 3, "name": "AniLiberty"}, "name": "Sibnet", "episodes_count": 12}
          ]
        }
        """.utf8)
        let sources = try JSONDecoder().decode(SourcesResponse.self, from: sourcesJSON).sources
        let orderedSources = PlaybackSelectionPolicy.orderedSources(sources, preferredID: nil)
        #expect(orderedSources.map(\.name) == ["Liberty", "Sibnet", "Kodik"])

        // When episode counts tie, Kodik still wins.
        let tiedJSON = Data("""
        {
          "code": 0,
          "sources": [
            {"id": 20, "type": {"id": 3, "name": "AniLiberty"}, "name": "Liberty", "episodes_count": 12},
            {"id": 21, "type": {"id": 3, "name": "AniLiberty"}, "name": "Kodik", "episodes_count": 12}
          ]
        }
        """.utf8)
        let tied = try JSONDecoder().decode(SourcesResponse.self, from: tiedJSON).sources
        #expect(PlaybackSelectionPolicy.source(in: tied, preferredID: nil)?.name == "Kodik")
    }

    @Test("Per-release playback preferences only override unwatched auto-selection when explicitly saved")
    func perReleasePreferencesIsolation() {
        let suiteName = "anixra.stage7.prefs.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let prefs = PlaybackPreferences(defaults: defaults)
        prefs.setPreferredDubber(365, for: 1001)
        prefs.setPreferredSource(412, for: 1001)

        // Watched/saved release remembers its dubber & source.
        #expect(prefs.resolvedPreferredDubberID(for: 1001, hasWatched: false) == 365)
        #expect(prefs.resolvedPreferredSourceID(for: 1001, hasWatched: false) == 412)

        // Brand-new unwatched release gets nil so episode-count auto-selection runs.
        #expect(prefs.resolvedPreferredDubberID(for: 2002, hasWatched: false) == nil)
        #expect(prefs.resolvedPreferredSourceID(for: 2002, hasWatched: false) == nil)

        // Legacy watched release without per-release entry falls back to global preference.
        #expect(prefs.resolvedPreferredDubberID(for: 3003, hasWatched: true) == 365)
    }

    @Test("AppRouter activates the Liquid Glass dock accessory only when randomRelease is on top")
    func randomReleaseDockState() {
        let router = AppRouter()
        #expect(!router.isShowingRandomRelease)
        #expect(AppRoute.randomRelease(42).keepsTabBarVisible)
        #expect(!AppRoute.comments(42).keepsTabBarVisible)

        router.push(.randomRelease(42), on: .discover)
        #expect(router.tab == .discover)
        #expect(router.isShowingRandomRelease)

        // Pushing a normal release on top hides the dock accessory.
        router.push(.release(99), on: .discover)
        #expect(!router.isShowingRandomRelease)

        // Switching tabs away from randomRelease hides the dock accessory.
        router.paths[.discover] = [.randomRelease(42)]
        #expect(router.isShowingRandomRelease)
        router.tab = .home
        #expect(!router.isShowingRandomRelease)
    }
}
