import Foundation
import Testing
@testable import Anixra

@Suite("Stage 20: Anixart 11.3 Parity (26122809, Segments, Storyboard & Smart Rewind)")
struct Stage20Anixart113PlayerTests {
    @Test("Episode decodes v11.3 segments dictionary and tolerates missing segments")
    func episodeDecodesSegments() throws {
        let json = """
        {
          "release_id": 100,
          "source_id": 113,
          "position": 1,
          "name": "Серия 1",
          "url": "https://kodik.cc/seria/1",
          "segments": {
            "opening": {
              "start": 72,
              "end": 162,
              "title": "Пропустить опенинг",
              "is_skippable": true,
              "color": "#EF4444",
              "auto_skip": "setting"
            },
            "ending_1": {
              "start": 1300,
              "end": 1390,
              "is_skippable": true,
              "auto_skip": "always"
            }
          }
        }
        """
        let episode = try JSONDecoder().decode(Episode.self, from: Data(json.utf8))
        #expect(episode.segments?.count == 2)
        #expect(episode.segments?["opening"]?.start == 72)
        #expect(episode.segments?["opening"]?.end == 162)
        #expect(episode.segments?["opening"]?.color == "#EF4444")
        #expect(episode.segments?["opening"]?.autoSkip == "setting")
        #expect(episode.segments?["ending_1"]?.autoSkip == "always")

        let legacyJSON = #"{"release_id":100,"source_id":113,"position":2,"name":"2"}"#
        let legacy = try JSONDecoder().decode(Episode.self, from: Data(legacyJSON.utf8))
        #expect(legacy.segments == nil)
    }

    @Test("EpisodeStoryboard validates metadata, zero-pads sheet URLs, and computes frame crop rects")
    func storyboardMathAndURLPadding() throws {
        let json = """
        {
          "code": 0,
          "storyboard": {
            "url": "https://cdn.example.com/sprites/{index}.jpg",
            "first_index": 1,
            "index_digits": 3,
            "interval_ms": 5000,
            "columns": 5,
            "rows": 4
          }
        }
        """
        let response = try JSONDecoder().decode(EpisodeStoryboardResponse.self, from: Data(json.utf8))
        let board = try #require(response.storyboard)
        #expect(board.hasFrames)
        #expect(board.framesPerSheet == 20)
        #expect(board.frameAt(positionMs: 12_000, durationMs: 1_200_000) == 2)
        #expect(board.frameAt(positionMs: 2_000_000, durationMs: 100_000) == 19)
        #expect(board.sheetURL(number: 0)?.absoluteString == "https://cdn.example.com/sprites/001.jpg")
        #expect(board.sheetURL(number: 11)?.absoluteString == "https://cdn.example.com/sprites/012.jpg")

        let crop = board.cropRect(forFrame: 6, sheetSize: CGSize(width: 500, height: 200))
        #expect(crop.origin.x == 101)
        #expect(crop.origin.y == 51)
        #expect(crop.size.width == 98)
        #expect(crop.size.height == 48)
    }

    @Test("PlayerSegmentPolicy resolves auto-skip modes, normalizes suffixes, and falls back to stream ranges")
    func segmentPolicyResolution() {
        let epSegments: [String: EpisodeSegment] = [
            "opening_1": EpisodeSegment(start: 60, end: 150, isSkippable: true, autoSkip: nil),
            "recap": EpisodeSegment(start: 10, end: 50, isSkippable: true, autoSkip: "always"),
            "post_credit": EpisodeSegment(start: 1380, end: 1450, isSkippable: true, autoSkip: "never"),
        ]
        let resolved = PlayerSegmentPolicy.resolveSegments(
            episodeSegments: epSegments,
            streamOpening: nil,
            streamEnding: nil,
            duration: 1420
        )
        #expect(resolved.map(\.id) == ["recap", "opening_1", "post_credit"])
        #expect(resolved[0].autoSkip == .always)
        #expect(resolved[1].autoSkip == .bySetting)
        #expect(resolved[1].title == "Пропустить опенинг")
        #expect(resolved[2].autoSkip == .never)
        #expect(resolved[2].end == 1419)

        let active = PlayerSegmentPolicy.activeSkippableSegment(in: resolved, at: 90)
        #expect(active?.id == "opening_1")
        #expect(PlayerSegmentPolicy.activeSkippableSegment(in: resolved, at: 200) == nil)

        let fallback = PlayerSegmentPolicy.resolveSegments(
            episodeSegments: nil,
            streamOpening: StreamTimeRange(start: 80, stop: 165),
            streamEnding: nil,
            duration: 1400
        )
        #expect(fallback.count == 1)
        #expect(fallback[0].id == "opening")
    }

    @Test("PlayerSegmentPolicy autoRewindSeconds matches Anixart 11.3 heuristics and custom clamping")
    func autoRewindHeuristicAndClamping() {
        #expect(PlayerSegmentPolicy.autoRewindSeconds(currentTime: 10, duration: 1400, country: "Япония", customSeconds: 15) == 30)
        #expect(PlayerSegmentPolicy.autoRewindSeconds(currentTime: 10, duration: 1400, country: "Япония", customSeconds: 240) == 180)
        #expect(PlayerSegmentPolicy.autoRewindSeconds(currentTime: 10, duration: 1400, country: "Япония", customSeconds: 120) == 120)

        // Short episode (< 18 min): 55s inside opening zone
        #expect(PlayerSegmentPolicy.autoRewindSeconds(currentTime: 30, duration: 900, country: "Япония", customSeconds: nil) == 55)
        // Chinese donghua (< 40 min): 95s
        #expect(PlayerSegmentPolicy.autoRewindSeconds(currentTime: 30, duration: 1200, country: "Китай", customSeconds: nil) == 95)
        // Long episode/movie (>= 40 min) in ending zone: 150s
        #expect(PlayerSegmentPolicy.autoRewindSeconds(currentTime: 2500, duration: 2600, country: "Япония", customSeconds: nil) == 150)
        // Standard anime: 85s
        #expect(PlayerSegmentPolicy.autoRewindSeconds(currentTime: 60, duration: 1440, country: "Япония", customSeconds: nil) == 85)
    }

    @Test("PlaybackPreferences persists v11.3 auto rewind, auto-skip, and 30...180s custom duration")
    @MainActor
    func playbackPreferencesPersistence() {
        let suite = "test.playback.stage20.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = PlaybackPreferences(defaults: defaults)
        #expect(prefs.openingSkipAutoMode == true)
        #expect(prefs.autoSkipMarkedSegments == false)
        #expect(prefs.customOpeningSkipSeconds == nil)

        prefs.setOpeningSkipAutoMode(false)
        prefs.setOpeningSkipSeconds(10)
        #expect(prefs.openingSkipSeconds == 30)
        prefs.setOpeningSkipSeconds(135)
        prefs.setAutoSkipMarkedSegments(true)
        #expect(prefs.customOpeningSkipSeconds == 135)

        let reloaded = PlaybackPreferences(defaults: defaults)
        #expect(reloaded.openingSkipAutoMode == false)
        #expect(reloaded.openingSkipSeconds == 135)
        #expect(reloaded.autoSkipMarkedSegments == true)
    }

    @Test("AnixartAPIClient identity matches Anixart 11.3 (26122809)")
    func apiIdentityMatchesV113() {
        #expect(AnixartAPIClient.versionCode == 26122809)
        #expect(AnixartAPIClient.userAgent.contains("11.3-26122809"))
    }
}
