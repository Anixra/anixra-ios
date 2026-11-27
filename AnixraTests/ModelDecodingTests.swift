import Foundation
import Testing
@testable import Anixra

private func fixtureData(_ name: String) throws -> Data {
    // Read fixtures from source tree via #filePath so tests work regardless of bundle resource layout.
    let testFile = URL(fileURLWithPath: #filePath)
    let fixturesDir = testFile.deletingLastPathComponent().appendingPathComponent("Fixtures")
    let url = fixturesDir.appendingPathComponent("\(name).json")
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw NSError(domain: "AnixraTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing fixture \(name) at \(url.path)"])
    }
    return try Data(contentsOf: url)
}

@Suite("Anixart JSON models")
struct ModelDecodingTests {
    @Test("Filter response decodes real release fields")
    func decodeFilter() throws {
        let page = try JSONDecoder().decode(Page<AnimeRelease>.self, from: fixtureData("filter"))
        #expect(page.code == 0)
        #expect(page.content.count == 2)
        #expect(page.content[0].id == 19955)
        #expect(page.content[0].titleOriginal == "Wataridori to Katatsumuri")
        #expect(page.content[0].isPlayDisabled)
        #expect(page.content[0].screenshotImages.isEmpty)
    }

    @Test("Extended release accepts nullable and absent fields")
    func decodeRelease() throws {
        let response = try JSONDecoder().decode(ReleaseResponse.self, from: fixtureData("release"))
        let release = try #require(response.release)
        #expect(release.id == 20927)
        #expect(release.titleOriginal == "Lingjing Xingzhe")
        #expect(release.episodesReleased == 14)
        #expect(release.episodesTotal == 24)
        #expect(release.category?.id == 1)
        #expect(release.relatedReleases.isEmpty)
        #expect(release.grade > 4)
        // The extended payload can carry bare screenshot ids instead of URLs.
        #expect(release.screenshotImages.isEmpty)
        #expect(release.screenshots.isEmpty)
    }

    @Test("Voice, source and episode chain decodes")
    func decodeEpisodes() throws {
        let types = try JSONDecoder().decode(DubberListResponse.self, from: fixtureData("episode_types"))
        #expect(types.types.first?.name == "FumoDub")
        #expect(types.types[1].workers == nil)

        let sources = try JSONDecoder().decode(SourcesResponse.self, from: fixtureData("episode_sources"))
        #expect(sources.sources[0].name == "Kodik")
        #expect(sources.sources[0].type.id == 93)

        let episodes = try JSONDecoder().decode(EpisodesResponse.self, from: fixtureData("episodes"))
        #expect(episodes.episodes[0].releaseId == 20927)
        #expect(episodes.episodes[0].sourceId == 113)
        #expect(episodes.episodes[0].position == 1)
        #expect(episodes.episodes[0].url.contains("kodikplayer.com"))
    }

    @Test("Config, search and schedule decode live shapes")
    func decodeAuxiliaryResponses() throws {
        let config = try JSONDecoder().decode(ConfigUrls.self, from: fixtureData("config_urls"))
        #expect(config.apiUrls.count == 2)
        #expect(config.apiUrls[0].contains("api-s.anixsekai.com"))

        let search = try JSONDecoder().decode(SearchResponse.self, from: fixtureData("search"))
        #expect(!search.releases.isEmpty)
        #expect(search.related != nil)

        let schedule = try JSONDecoder().decode(ScheduleResponse.self, from: fixtureData("schedule"))
        #expect(schedule.releases(for: 2).count == 1)
        #expect(schedule.releases(for: 1).count == 1)
    }
}

@Suite("Video stream extractors")
struct ExtractorTests {
    private let original = URL(string: "https://kodikplayer.com/seria/1662156/hash/720p?d=2026112602&s=abc")!

    @Test("Kodik resolver URL matches APK contract")
    func kodikResolverURL() throws {
        let url = try #require(KodikExtractor.resolverURL(for: original))
        #expect(url.host == "kodikres.com")
        #expect(url.path == "/api/video-links")
        #expect(url.query?.contains("link=//kodikplayer.com/seria/1662156/hash/720p") == true)
        #expect(url.query?.contains("d=2026112602&s=abc") == true)
    }

    @Test("Kodik parses live Src shape and normalizes protocol")
    func kodikParsing() throws {
        let streams = try KodikExtractor.parse(data: fixtureData("kodik_response"), originalURL: original)
        #expect(streams.count == 2)
        #expect(streams.map(\.quality) == ["720p", "360p"])
        #expect(streams[0].url.scheme == "https")
        #expect(streams[0].url.absoluteString.contains(":hls:manifest.m3u8"))
        #expect(streams[0].headers["Referer"] == original.absoluteString)
    }

    @Test("Kodik decodes legacy ROT18 + Base64 links")
    func kodikLegacyDecode() throws {
        let plain = "https://cdn.example.test/video.m3u8"
        let base64 = Data(plain.utf8).base64EncodedString()
        let rotated = base64.map { character -> Character in
            guard character.isASCII, character.isLetter, let scalar = character.unicodeScalars.first else { return character }
            let offset: UInt32 = scalar.value <= 90 ? 65 : 97
            return Character(UnicodeScalar((scalar.value - offset + 8) % 26 + offset)!)
        }
        let decoded = try KodikExtractor.decodeSource(String(rotated), relativeTo: original)
        #expect(decoded.absoluteString == plain)
    }

    @Test("AniLiberty returns direct HLS and opening timestamps")
    func anilibertyParsing() throws {
        let source = URL(string: "https://anilibria.top/?id=123&ep=1")!
        let streams = try AniLibertyExtractor.parse(data: fixtureData("aniliberty_response"), episode: 1, originalURL: source)
        #expect(streams.map(\.quality) == ["720p", "480p"])
        #expect(streams[0].kind == .hls)
        #expect(streams[0].opening?.start == 10)
        #expect(streams[0].opening?.stop == 100)
        #expect(streams[0].headers["Referer"] == source.absoluteString)
    }

    @Test("Unsupported iframe remains a browser fallback")
    func webFallback() async throws {
        let url = URL(string: "https://video.sibnet.ru/shell.php?videoid=123")!
        let streams = try await WebFallbackExtractor().extract(from: url)
        #expect(streams.count == 1)
        #expect(streams[0].kind == .web)
    }
}
