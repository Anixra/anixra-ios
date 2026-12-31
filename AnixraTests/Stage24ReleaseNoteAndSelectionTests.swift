import Foundation
import Testing
@testable import Anixra

@Suite("Stage 24 — Release Note, Quality Badges & Update Matching")
struct Stage24ReleaseNoteAndSelectionTests {
    @Test("Quality badge mapping matches APK 11.3 QualityBadge.java")
    func qualityBadgeMapping() {
        #expect(Episode.qualityBadgeLabel(for: -1) == nil)
        #expect(Episode.qualityBadgeLabel(for: 0) == nil)
        #expect(Episode.qualityBadgeLabel(for: 1) == "1080p")
        #expect(Episode.qualityBadgeLabel(for: 2) == "2K")
        #expect(Episode.qualityBadgeLabel(for: 3) == "4K")
        #expect(Episode.qualityBadgeLabel(for: 4) == nil)

        let dubber = Dubber(id: 365, name: "AniLiberty", quality: 1)
        let source = VideoSource(id: 413, type: dubber, name: "Liberty", episodesCount: 12, quality: 2)
        let episode = Episode(
            releaseId: 20815,
            sourceId: 413,
            position: 1,
            name: "1 серия",
            url: "https://example.com/1",
            iframe: false,
            addedDate: 0,
            quality: 3
        )
        #expect(dubber.qualityBadge == "1080p")
        #expect(source.qualityBadge == "2K")
        #expect(episode.qualityBadge == "4K")
    }

    @Test("AnimeRelease decodes note and optional light/dark note colors")
    func releaseNoteColorDecoding() throws {
        let withColors = """
        {
          "id": 20815,
          "title_ru": "Тест релиза",
          "title_original": "Test Release",
          "image": "https://example.com/poster.jpg",
          "note": "13 серия выйдет 9-го января",
          "note_background_color_light": "#FFF3CD",
          "note_text_color_light": "#664D03",
          "note_background_color_dark": "#FF332701",
          "note_text_color_dark": "#FFDA6A"
        }
        """
        let decoded = try JSONDecoder().decode(AnimeRelease.self, from: Data(withColors.utf8))
        #expect(decoded.note == "13 серия выйдет 9-го января")
        #expect(decoded.noteBackgroundColorLight == "#FFF3CD")
        #expect(decoded.noteTextColorLight == "#664D03")
        #expect(decoded.noteBackgroundColorDark == "#FF332701")
        #expect(decoded.noteTextColorDark == "#FFDA6A")

        let reencoded = try JSONEncoder().encode(decoded)
        let roundTrip = try JSONDecoder().decode(AnimeRelease.self, from: reencoded)
        #expect(roundTrip.noteBackgroundColorLight == "#FFF3CD")
        #expect(roundTrip.noteTextColorDark == "#FFDA6A")

        let withoutColors = """
        {
          "id": 20816,
          "title_ru": "Без цветов",
          "note": null,
          "note_background_color_light": null
        }
        """
        let plain = try JSONDecoder().decode(AnimeRelease.self, from: Data(withoutColors.utf8))
        #expect(plain.note == nil)
        #expect(plain.noteBackgroundColorLight == nil)
        #expect(plain.noteTextColorLight == nil)
        #expect(plain.noteBackgroundColorDark == nil)
        #expect(plain.noteTextColorDark == nil)
    }

    @Test("AppearancePreferences.color(fromHex:) handles 6-digit, 8-digit, and invalid strings")
    func hexColorParsing() {
        #expect(AppearancePreferences.color(fromHex: "#FFF3CD") != nil)
        #expect(AppearancePreferences.color(fromHex: "FFF3CD") != nil)
        #expect(AppearancePreferences.color(fromHex: "#FF332701") != nil)
        #expect(AppearancePreferences.color(fromHex: "#12345") == nil)
        #expect(AppearancePreferences.color(fromHex: "not-a-color") == nil)
        #expect(AppearancePreferences.color(fromHex: "") == nil)
    }

    @Test("EpisodeUpdate matches dubber and source only when recent and IDs match")
    func episodeUpdateMatching() {
        let now = Date(timeIntervalSince1970: 1_798_700_000)
        let recentDate = Int(now.timeIntervalSince1970) - 2 * 86_400
        let staleDate = Int(now.timeIntervalSince1970) - 20 * 86_400

        let matchingDubber = Dubber(id: 365, name: "AniLiberty")
        let otherDubber = Dubber(id: 999, name: "Other")
        let matchingSource = VideoSource(id: 412, type: matchingDubber, name: "Kodik")
        let otherSource = VideoSource(id: 413, type: matchingDubber, name: "Liberty")

        let recent = EpisodeUpdate(
            date: recentDate,
            episodeName: "12 серия",
            sourceId: 412,
            sourceName: "Kodik",
            typeId: 365,
            typeName: "AniLiberty"
        )
        #expect(recent.matchesDubber(matchingDubber, now: now))
        #expect(!recent.matchesDubber(otherDubber, now: now))
        #expect(recent.matchesSource(matchingSource, now: now))
        #expect(!recent.matchesSource(otherSource, now: now))

        let stale = EpisodeUpdate(
            date: staleDate,
            episodeName: "12 серия",
            sourceId: 412,
            sourceName: "Kodik",
            typeId: 365,
            typeName: "AniLiberty"
        )
        #expect(!stale.matchesDubber(matchingDubber, now: now))
        #expect(!stale.matchesSource(matchingSource, now: now))

        let zeroDate = EpisodeUpdate(date: 0, sourceId: 412, typeId: 365)
        #expect(!zeroDate.matchesDubber(matchingDubber, now: now))
        #expect(!zeroDate.matchesSource(matchingSource, now: now))
    }
}
