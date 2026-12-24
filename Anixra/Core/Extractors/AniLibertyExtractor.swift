import Foundation

struct AniLibertyExtractor: VideoStreamExtractor {
    private let customSession: URLSession?
    private var session: URLSession { customSession ?? ProxySessionProvider.shared.session }

    init(session: URLSession? = nil) {
        self.customSession = session
    }

    func extract(from url: URL) async throws -> [VideoStream] {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let id = components.queryItems?.first(where: { $0.name == "id" })?.value,
              let episode = components.queryItems?.first(where: { $0.name == "ep" })?.value,
              Int(id) != nil, let episodeNumber = Int(episode),
              let endpoint = URL(string: "https://anilibria.top/api/v1/anime/releases/\(id)") else {
            return try await extractHTMLFallback(from: url, episode: Self.episodeNumberFromURL(url) ?? 1)
        }
        var request = URLRequest(url: endpoint, timeoutInterval: 20)
        request.setValue(KodikExtractor.browserUserAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                return try Self.parse(data: data, episode: episodeNumber, originalURL: url)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Fall back to direct page scraping like Android's AniLibriaParser.
        }
        return try await extractHTMLFallback(from: url, episode: episodeNumber)
    }

    private func extractHTMLFallback(from url: URL, episode: Int) async throws -> [VideoStream] {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(KodikExtractor.browserUserAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ExtractorError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw ExtractorError.httpStatus(http.statusCode) }
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) else {
            throw ExtractorError.invalidResponse
        }
        return try Self.parseHTMLFallback(html, episode: episode, originalURL: url)
    }

    private static func episodeNumberFromURL(_ url: URL) -> Int? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        return components.queryItems?.first(where: { $0.name == "ep" })?.value.flatMap(Int.init)
    }

    static func parseHTMLFallback(_ html: String, episode: Int, originalURL: URL) throws -> [VideoStream] {
        let pattern = "\"s\(episode)\".*?\"file\":\"(.*?)\""
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: html) else {
            throw ExtractorError.noStreams
        }
        let rawList = String(html[range])
            .replacingOccurrences(of: "\\/", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawList.isEmpty else { throw ExtractorError.noStreams }

        let headers = [
            "User-Agent": KodikExtractor.browserUserAgent,
            "Referer": originalURL.absoluteString,
        ]
        var streams: [VideoStream] = []
        if let qRegex = try? NSRegularExpression(pattern: #"\[([0-9]+p)\]([^,]+)"#) {
            let matches = qRegex.matches(in: rawList, range: NSRange(rawList.startIndex..., in: rawList))
            for m in matches where m.numberOfRanges > 2 {
                guard let qr = Range(m.range(at: 1), in: rawList),
                      let ur = Range(m.range(at: 2), in: rawList) else { continue }
                let quality = String(rawList[qr])
                let rawURL = String(rawList[ur]).trimmingCharacters(in: .whitespacesAndNewlines)
                if let streamURL = URL(string: rawURL) {
                    let kind: VideoStreamKind = rawURL.lowercased().contains(".m3u8") ? .hls : .mp4
                    streams.append(VideoStream(quality: quality, url: streamURL, headers: headers, kind: kind, opening: nil, ending: nil))
                }
            }
        }
        if streams.isEmpty, let directURL = URL(string: rawList) {
            let kind: VideoStreamKind = rawList.lowercased().contains(".m3u8") ? .hls : .mp4
            return [VideoStream(quality: "Default", url: directURL, headers: headers, kind: kind, opening: nil, ending: nil)]
        }
        guard !streams.isEmpty else { throw ExtractorError.noStreams }
        return streams.sorted { $0.height > $1.height }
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
