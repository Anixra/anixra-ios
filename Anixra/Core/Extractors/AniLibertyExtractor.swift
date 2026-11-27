import Foundation

struct AniLibertyExtractor: VideoStreamExtractor {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func extract(from url: URL) async throws -> [VideoStream] {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let id = components.queryItems?.first(where: { $0.name == "id" })?.value,
              let episode = components.queryItems?.first(where: { $0.name == "ep" })?.value,
              Int(id) != nil, Int(episode) != nil,
              let endpoint = URL(string: "https://anilibria.top/api/v1/anime/releases/\(id)") else {
            throw ExtractorError.invalidLink
        }
        var request = URLRequest(url: endpoint, timeoutInterval: 20)
        request.setValue(KodikExtractor.browserUserAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ExtractorError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw ExtractorError.httpStatus(http.statusCode) }
        return try Self.parse(data: data, episode: Int(episode)!, originalURL: url)
    }

    static func parse(data: Data, episode: Int, originalURL: URL) throws -> [VideoStream] {
        let release: AniLibertyRelease
        do {
            release = try JSONDecoder().decode(AniLibertyRelease.self, from: data)
        } catch {
            throw ExtractorError.invalidResponse
        }
        guard let target = release.episodes.first(where: { $0.ordinal == episode }) else {
            throw ExtractorError.noStreams
        }
        let headers = [
            "User-Agent": KodikExtractor.browserUserAgent,
            "Referer": originalURL.absoluteString,
        ]
        let candidates = [("1080p", target.hls1080), ("720p", target.hls720), ("480p", target.hls480)]
        let streams = candidates.compactMap { quality, value -> VideoStream? in
            guard let value, !value.isEmpty, let url = URL(string: value) else { return nil }
            return VideoStream(
                quality: quality,
                url: url,
                headers: headers,
                kind: .hls,
                opening: target.opening,
                ending: target.ending
            )
        }
        guard !streams.isEmpty else { throw ExtractorError.noStreams }
        return streams
    }
}

private struct AniLibertyRelease: Decodable {
    var episodes: [AniLibertyEpisode]
}

private struct AniLibertyEpisode: Decodable {
    var ordinal: Int
    var opening: StreamTimeRange?
    var ending: StreamTimeRange?
    var hls480: String?
    var hls720: String?
    var hls1080: String?

    enum CodingKeys: String, CodingKey {
        case ordinal, opening, ending
        case hls480 = "hls_480"
        case hls720 = "hls_720"
        case hls1080 = "hls_1080"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? c.decode(Int.self, forKey: .ordinal) {
            ordinal = value
        } else {
            ordinal = Int(try c.decode(Double.self, forKey: .ordinal))
        }
        opening = try? c.decodeIfPresent(StreamTimeRange.self, forKey: .opening)
        ending = try? c.decodeIfPresent(StreamTimeRange.self, forKey: .ending)
        hls480 = try? c.decodeIfPresent(String.self, forKey: .hls480)
        hls720 = try? c.decodeIfPresent(String.self, forKey: .hls720)
        hls1080 = try? c.decodeIfPresent(String.self, forKey: .hls1080)
    }
}
