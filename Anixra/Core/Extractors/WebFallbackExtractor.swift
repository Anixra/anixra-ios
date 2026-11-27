import Foundation

struct WebFallbackExtractor: VideoStreamExtractor {
    func extract(from url: URL) async throws -> [VideoStream] {
        guard let scheme = url.scheme, ["http", "https"].contains(scheme) else {
            throw ExtractorError.invalidLink
        }
        let path = url.path.lowercased()
        let kind: VideoStreamKind = path.hasSuffix(".m3u8") ? .hls : path.hasSuffix(".mp4") ? .mp4 : .web
        return [VideoStream(
            quality: "Default",
            url: url,
            headers: [
                "User-Agent": KodikExtractor.browserUserAgent,
                "Referer": url.absoluteString,
            ],
            kind: kind,
            opening: nil,
            ending: nil
        )]
    }
}
